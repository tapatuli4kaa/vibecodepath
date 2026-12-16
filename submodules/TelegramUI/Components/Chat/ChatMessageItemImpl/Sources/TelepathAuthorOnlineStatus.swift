import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext

/// Telepath: Settings ▸ Chats & Channels ▸ Online Indicator on Avatars: whether a message author is
/// online right now.
///
/// Every avatar of one author on screen shares one presence subscription. It opens when the first of
/// them enters the window and closes when the last one leaves, so scrolling a long group chat keeps
/// only the authors in view subscribed, never one subscription per message. Only an explicit
/// `.present(until:)` that has not passed yet counts as online: a user who hides their last seen
/// time is reported as `recently` and never shows a dot. The answer is re-evaluated when `until`
/// passes, because nothing else arrives when a user's online period simply runs out.
///
/// Main queue only.
final class TelepathAuthorOnlineStatus {
    static let shared = TelepathAuthorOnlineStatus()

    private struct Key: Hashable {
        // The account's own user id: the presence answer belongs to the account that asked.
        let accountPeerId: EnginePeer.Id
        let peerId: EnginePeer.Id
    }

    private final class Entry {
        let subscribers = Bag<(Bool) -> Void>()
        var disposable: Disposable?
        var expiryTimer: SwiftSignalKit.Timer?
        var presence: EnginePeer.Presence?
        var isOnline: Bool?
    }

    private var entries: [Key: Entry] = [:]
    // The last answer per author, kept after the subscription closes, so an avatar that scrolls back
    // into view draws its dot at once rather than a moment after the new subscription delivers. Only a
    // starting value: the live subscription corrects it right away.
    private var lastKnown: [Key: Bool] = [:]
    private let lastKnownLimit = 512

    private init() {
    }

    func isOnline(context: AccountContext, peerId: EnginePeer.Id) -> Signal<Bool, NoError> {
        let key = Key(accountPeerId: context.account.peerId, peerId: peerId)
        let engine = context.engine
        return (Signal<Bool, NoError> { [weak self] subscriber in
            guard let self else {
                subscriber.putCompletion()
                return EmptyDisposable
            }
            let entry: Entry
            if let current = self.entries[key] {
                entry = current
            } else {
                entry = Entry()
                entry.isOnline = self.lastKnown[key]
                self.entries[key] = entry
                entry.disposable = (engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Presence(id: peerId))
                |> deliverOnMainQueue).startStrict(next: { [weak self, weak entry] presence in
                    guard let self, let entry else {
                        return
                    }
                    entry.presence = presence
                    self.evaluate(key: key, entry: entry)
                })
            }
            let index = entry.subscribers.add({ value in
                subscriber.putNext(value)
            })
            if let isOnline = entry.isOnline {
                subscriber.putNext(isOnline)
            }
            return ActionDisposable { [weak self, weak entry] in
                Queue.mainQueue().async {
                    guard let self, let entry else {
                        return
                    }
                    entry.subscribers.remove(index)
                    if entry.subscribers.isEmpty, self.entries[key] === entry {
                        entry.disposable?.dispose()
                        entry.expiryTimer?.invalidate()
                        self.entries.removeValue(forKey: key)
                    }
                }
            }
        }) |> runOn(Queue.mainQueue())
    }

    private func evaluate(key: Key, entry: Entry) {
        entry.expiryTimer?.invalidate()
        entry.expiryTimer = nil

        let timestamp = Int32(CFAbsoluteTimeGetCurrent() + kCFAbsoluteTimeIntervalSince1970)
        var isOnline = false
        if let presence = entry.presence, case let .present(until) = presence.status, until > timestamp {
            isOnline = true
            let expiryTimer = SwiftSignalKit.Timer(timeout: Double(until - timestamp) + 0.5, repeat: false, completion: { [weak self, weak entry] in
                guard let self, let entry, self.entries[key] === entry else {
                    return
                }
                self.evaluate(key: key, entry: entry)
            }, queue: Queue.mainQueue())
            entry.expiryTimer = expiryTimer
            expiryTimer.start()
        }

        if self.lastKnown.count >= self.lastKnownLimit && self.lastKnown[key] == nil {
            self.lastKnown.removeAll()
        }
        self.lastKnown[key] = isOnline

        if entry.isOnline != isOnline {
            entry.isOnline = isOnline
            for subscriber in entry.subscribers.copyItems() {
                subscriber(isOnline)
            }
        }
    }
}
