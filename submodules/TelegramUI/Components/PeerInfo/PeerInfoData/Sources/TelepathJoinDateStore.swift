import Foundation
import SwiftSignalKit
import TelegramCore
import Display
import AccountContext
import TelegramPresentationData
import TelegramStringFormatting
import LocalizedPeerData

// Telepath: when somebody joined a channel or group, for the join-date profile rows.
// It lives here, in PeerInfoData, so that both the classic profile (PeerInfoScreen)
// and Profile v2 (ProfileScreen) can use it.
//
// Two callers share it. A channel or group profile asks about this account's own membership; a member's profile
// opened from inside a group or channel asks about that member's. A join date lives on the membership, not on the
// peer, so a channel takes a `channels.getParticipant`; a legacy group has it in its cached participant list.
//
// The answer never changes while the membership lasts, so it is kept between launches: a date once known shows at once,
// and each (account, peer, participant) triple is asked about once per launch, to notice a membership begun anew. The
// account is part of the key: two accounts in the same channel joined it on different days.
public final class TelepathJoinDateStore {
    public static let shared = TelepathJoinDateStore()

    public struct Key: Hashable {
        public let accountPeerId: EnginePeer.Id
        public let peerId: EnginePeer.Id
        public let participantId: EnginePeer.Id
    }

    private let lock = NSLock()
    private var cache: [Key: Int32] = [:]
    private var pending: Set<Key> = []
    /// asked about in this launch and answered with a date.
    private var confirmed: Set<Key> = []
    /// asked about in this launch and known to have no date (the owner, not a member), or the request failed.
    private var withoutDate: Set<Key> = []

    private static let storageKey = "telepathJoinDates"
    /// dates kept between launches; past it the store starts over, since they only save a request.
    private static let storedLimit = 1000

    private let updatedPipe = ValuePipe<Key>()
    public var updated: Signal<Key, NoError> {
        return self.updatedPipe.signal()
    }

    private init() {
        let stored = UserDefaults.standard.dictionary(forKey: TelepathJoinDateStore.storageKey) ?? [:]
        for (string, value) in stored {
            let ids = string.split(separator: ":").compactMap { Int64($0) }
            guard ids.count == 3, let date = value as? Int else {
                continue
            }
            self.cache[Key(accountPeerId: EnginePeer.Id(ids[0]), peerId: EnginePeer.Id(ids[1]), participantId: EnginePeer.Id(ids[2]))] = Int32(clamping: date)
        }
    }

    /// under the lock.
    private func store() {
        if self.cache.count > TelepathJoinDateStore.storedLimit {
            self.cache = self.cache.filter { self.confirmed.contains($0.key) }
        }
        var stored: [String: Int] = [:]
        for (key, date) in self.cache {
            stored["\(key.accountPeerId.toInt64()):\(key.peerId.toInt64()):\(key.participantId.toInt64())"] = Int(date)
        }
        UserDefaults.standard.set(stored, forKey: TelepathJoinDateStore.storageKey)
    }

    /// Whether a date is being asked for, so a profile can show its row at once with a stand-in for the date.
    public func isLoading(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id, participantId: EnginePeer.Id) -> Bool {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        let key = Key(accountPeerId: accountPeerId, peerId: peerId, participantId: participantId)
        return self.pending.contains(key) && !self.withoutDate.contains(key)
    }

    /// A member of a list whose profile opens: the list has the date already (nil: the owner, who has none).
    public func note(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id, participantId: EnginePeer.Id, date: Int32?) {
        let key = Key(accountPeerId: accountPeerId, peerId: peerId, participantId: participantId)
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        if let date, date > 0 {
            self.confirmed.insert(key)
            self.withoutDate.remove(key)
            if self.cache[key] != date {
                self.cache[key] = date
                self.store()
            }
        } else {
            self.withoutDate.insert(key)
        }
    }

    public func cachedDate(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id, participantId: EnginePeer.Id) -> Int32? {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.cache[Key(accountPeerId: accountPeerId, peerId: peerId, participantId: participantId)]
    }

    public func request(context: AccountContext, peerId: EnginePeer.Id, participantId: EnginePeer.Id) {
        let key = Key(accountPeerId: context.account.peerId, peerId: peerId, participantId: participantId)

        self.lock.lock()
        if self.confirmed.contains(key) || self.pending.contains(key) {
            self.lock.unlock()
            return
        }
        self.pending.insert(key)
        self.lock.unlock()

        let _ = (self.fetch(context: context, peerId: peerId, participantId: participantId)
        |> take(1)
        |> deliverOnMainQueue).startStandalone(next: { [weak self] date in
            guard let self else {
                return
            }
            // A nil date means the owner, not a member, or a failed request: opening the profile again asks once more. A
            // date known from before stays.
            self.lock.lock()
            self.pending.remove(key)
            if let date, date > 0 {
                self.confirmed.insert(key)
                self.withoutDate.remove(key)
                if self.cache[key] != date {
                    self.cache[key] = date
                    self.store()
                }
            } else {
                self.withoutDate.insert(key)
            }
            self.lock.unlock()
            self.updatedPipe.putNext(key)
        })
    }

    private func fetch(context: AccountContext, peerId: EnginePeer.Id, participantId: EnginePeer.Id) -> Signal<Int32?, NoError> {
        // A legacy group carries its whole participant list in the cached data, join dates included.
        if peerId.namespace == Namespaces.Peer.CloudGroup {
            return context.engine.data.get(
                TelegramEngine.EngineData.Item.Peer.Peer(id: peerId),
                TelegramEngine.EngineData.Item.Peer.CachedData(id: peerId)
            )
            |> map { peer, cachedData -> Int32? in
                guard let peer, case .legacyGroup = peer else {
                    return nil
                }
                guard let groupData = cachedData as? CachedGroupData, let participants = groupData.participants else {
                    return nil
                }
                for participant in participants.participants where participant.peerId == participantId {
                    switch participant {
                    case let .member(_, _, invitedAt, _):
                        return invitedAt
                    case let .admin(_, _, invitedAt, _):
                        return invitedAt
                    case .creator:
                        // telepath: never a date for the owner. the group's creation date that once stood in is, for a
                        // member who looks, that member's own join date.
                        return nil
                    }
                }
                return nil
            }
        }

        return context.engine.peers.fetchChannelParticipant(peerId: peerId, participantId: participantId)
        |> mapToSignal { participant -> Signal<Int32?, NoError> in
            guard let participant else {
                return .single(nil)
            }
            switch participant {
            case let .member(_, invitedAt, _, _, _, _):
                return .single(invitedAt)
            case .creator:
                // telepath: never a date for the owner. the server sends none, and the channel's `creationDate` that once
                // stood in is, for a member who looks, that member's own join date.
                return .single(nil)
            }
        }
    }
}

// Telepath: the date this account joined the channel or group a profile shows, or nil when there is none to show
// (not a member, the owner, a user's profile, or a channel's date not fetched yet). a channel's comes from the store; a
// legacy group carries its participant list in the cached data, join dates included. the owner has none.
public func telepathOwnJoinedTimestamp(data: PeerInfoScreenData, accountPeerId: EnginePeer.Id) -> Int32? {
    switch data.peer {
    case let .channel(channel):
        guard channel.participationStatus == .member, !channel.flags.contains(.isCreator) else {
            return nil
        }
        // for a member who is not the owner the server puts their own join date here, so nothing has to be asked for.
        if channel.creationDate > 0 {
            return channel.creationDate
        }
        return TelepathJoinDateStore.shared.cachedDate(accountPeerId: accountPeerId, peerId: channel.id, participantId: accountPeerId)
    case let .legacyGroup(group):
        guard case .Member = group.membership, let cachedData = data.cachedData as? CachedGroupData, let participants = cachedData.participants else {
            return nil
        }
        for participant in participants.participants where participant.peerId == accountPeerId {
            switch participant {
            case let .member(_, _, invitedAt, _):
                return invitedAt
            case let .admin(_, _, invitedAt, _):
                return invitedAt
            case .creator:
                // telepath: never a date for the owner.
                return nil
            }
        }
        return nil
    default:
        return nil
    }
}

/// Telepath: the "joined «chat»" row of a member's profile. `timestamp` is nil while the date is being asked for.
public struct TelepathMemberJoined {
    public let title: String
    public let isChannel: Bool
    public let timestamp: Int32?

    /// nil when there is no date to show and none is coming.
    public init?(accountPeerId: EnginePeer.Id, sourcePeer: EnginePeer, participantId: EnginePeer.Id) {
        let timestamp = TelepathJoinDateStore.shared.cachedDate(accountPeerId: accountPeerId, peerId: sourcePeer.id, participantId: participantId)
        if timestamp == nil && !TelepathJoinDateStore.shared.isLoading(accountPeerId: accountPeerId, peerId: sourcePeer.id, participantId: participantId) {
            return nil
        }
        self.title = sourcePeer.compactDisplayTitle
        self.isChannel = telepathIsBroadcastChannel(sourcePeer)
        self.timestamp = timestamp
    }

    public func dateString(dateTimeFormat: PresentationDateTimeFormat) -> String {
        guard let timestamp = self.timestamp else {
            return "…"
        }
        return telepathJoinDateString(timestamp: timestamp, dateTimeFormat: dateTimeFormat)
    }
}

/// Telepath: one subscribes to a channel and joins a group.
public func telepathIsBroadcastChannel(_ peer: EnginePeer?) -> Bool {
    if case let .channel(channel) = peer, case .broadcast = channel.info {
        return true
    }
    return false
}

// Telepath: a join date in the profile, all in numbers and with seconds, on the device's 12- or 24-hour clock
// ("05.03.2021 14:22:07", "05.03.2021 2:22:07 PM").
public func telepathJoinDateString(timestamp: Int32, dateTimeFormat: PresentationDateTimeFormat) -> String {
    return telepathJoinDateFullString(dateTimeFormat: dateTimeFormat, timestamp: timestamp)
}

// Telepath: the group or channel a user's profile was opened from, for the "Joined «chat»" row: the nearest group or
// channel below the profile in the navigation stack, whether its profile (where the member list is) or the chat itself
// (an avatar tapped in the history). Nil until the profile is in a navigation stack.
public func telepathMemberJoinSourcePeerId(controller: ViewController) -> EnginePeer.Id? {
    guard let navigationController = controller.navigationController as? NavigationController else {
        return nil
    }
    let groupNamespaces = [Namespaces.Peer.CloudGroup, Namespaces.Peer.CloudChannel]
    for viewController in navigationController.viewControllers.reversed() {
        if viewController === controller {
            continue
        }
        if let infoController = viewController as? PeerInfoScreen {
            if groupNamespaces.contains(infoController.peerId.namespace) {
                return infoController.peerId
            }
        } else if let chatController = viewController as? ChatController, let chatPeerId = chatController.chatLocation.peerId, groupNamespaces.contains(chatPeerId.namespace) {
            return chatPeerId
        }
    }
    return nil
}
