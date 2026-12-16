import Foundation
import CryptoKit
import SwiftSignalKit

/// A badge shown with a person's name: a custom emoji, before the name or after it.
public struct TelepathBadge: Equatable, Codable {
    public enum Placement: String, Codable {
        /// Before the name.
        case left
        /// After the name, beside the Premium status.
        case right
    }

    public let customEmojiFileId: Int64
    public let placement: Placement
    public let title: String?
    // optional so that answers cached before it decode.
    private let desc: Bool?

    /// whether the owner chose this badge's title for their profile ("my badges").
    public var isDescription: Bool {
        return self.desc ?? false
    }

    public init(customEmojiFileId: Int64, placement: Placement, title: String?, isDescription: Bool = false) {
        self.customEmojiFileId = customEmojiFileId
        self.placement = placement
        self.title = title
        self.desc = isDescription ? true : nil
    }
}

/// telepath's badges, granted on the owner's server (tools/badges/telepath_badges.py).
///
/// the app asks about people by a hash of their id (up to 100 hashes in one request, `POST /v1/badges`; one at a time,
/// `GET /v1/badge/<key>`, from a server that predates that), so the server never hands out a list. every answer is
/// signed with the server's ed25519 key and checked here against the public key below: an answer that does not verify,
/// is about someone else or has expired is thrown away, so nobody but the server's owner can make a badge appear.
///
/// answers are kept in memory and on disk until they expire (a few days), and asked for again after six hours, or at
/// once when the server's revision changes: a short string (`GET /v1/rev`) that changes whenever anything an answer
/// depends on does (a badge granted or taken away, an owner's arrangement). it is checked every minute and whenever the
/// app becomes active, so a change reaches everyone within about a minute. an answer being asked for again is shown
/// until the new one arrives: nothing on screen disappears while a refresh is on its way.
///
/// requests are coalesced: whatever is asked for within a moment goes out as one batch, one batch at a time and at most
/// two a second, which keeps a refresh of everyone known under the server's rate limit (nginx: 2 batches a second on top
/// of 5 requests a second, `tools/badges/nginx-telepath-badges.conf`). an id whose request failed is not asked for again
/// by reading it for a while, so a server that is down is not asked over and over while badges are on screen.
public final class TelepathBadgeStore {
    public static let shared = TelepathBadgeStore()

    private static let lookupPath = "/v1/badge/"
    private static let batchPath = "/v1/badges"
    private static let revisionPath = "/v1/rev"
    private static let publicKeyBase64 = "218anCLmf2sccA8+D363vzeSw++PXQD1tbuqw7Mv3ek="
    private static let keyPrefix = "telepath-badge-v1:"
    private static let refreshInterval: Double = 6.0 * 60.0 * 60.0
    // the most lookup keys in one batch (the server answers no more).
    private static let batchLimit = 100
    // how long a request waits for others to go out with it.
    private static let flushDelay: Double = 0.05
    // between batches: under the server's 2 batches a second.
    private static let batchSpacing: Double = 0.5
    // between single lookups to a server without the batch route: under its 5 requests a second.
    private static let singleRequestSpacing: Double = 0.25
    // waits before asking again after the server said too many requests (429) or was unavailable; then it gives up.
    private static let retryDelays: [Double] = [1.0, 2.0, 4.0]
    // how long a server that answered 404 to a batch is asked one key at a time before the batch is tried again.
    private static let batchUnsupportedInterval: Double = 10.0 * 60.0
    private static let revisionInterval: Double = 60.0
    // how long an id whose request failed is not asked for again by reading it (`serverBadges`).
    private static let failureBackoff: Double = 30.0
    // a reload this soon after the last one only shows its toast.
    private static let reloadInterval: Double = 2.0
    private static let revisionDefaultsKey = "telepath.badges.revision"

    private struct Entry: Codable {
        var badges: [TelepathBadge]
        var expires: Double
        var fetched: Double
        // when the request was sent, so that an answer can be told from an edit of the account's own badges
        // saved meanwhile (`TelepathOwnBadgeArrangementStorage.arranged`); nil in answers cached before it.
        var asked: Double?
        // to be asked for again (a reload, a new revision on the server), still shown until the new answer arrives;
        // nil in answers cached before it.
        var stale: Bool?
    }

    private struct Payload: Decodable {
        struct Item: Decodable {
            let emoji: String
            let placement: String?
            let title: String?
            let desc: Bool?
        }
        let v: Int
        let key: String
        let exp: Double
        let items: [Item]
    }

    private struct Answer: Decodable {
        let payload: String
        let sig: String
    }

    private struct BatchAnswer: Decodable {
        let answers: [String: Answer]
    }

    private struct Revision: Decodable {
        let rev: String
    }

    private typealias Verified = (badges: [TelepathBadge], expires: Double)

    private let lock = NSLock()
    private var entries: [Int64: Entry] = [:]
    // ids waiting to be asked about, in order (those with nothing to show first), and the same as a set.
    private var waiting: [Int64] = []
    private var waitingSet = Set<Int64>()
    // ids whose request is on its way.
    private var inFlight = Set<Int64>()
    // ids asked for again while a request about them was on its way: its answer may predate what made them ask (a save
    // of the account's own arrangement), so another request follows it.
    private var requestAgain = Set<Int64>()
    // one request at a time; a flush is scheduled while `waiting` has ids and none is on its way.
    private var isSending = false
    private var isFlushScheduled = false
    private var batchUnsupportedUntil: Double = 0.0
    // no request is sent before this, so that one right after another stays under the rate limit.
    private var nextSendAt: Double = 0.0
    // ids whose last request failed, and when.
    private var failedAt: [Int64: Double] = [:]
    // on the work queue.
    private var revision: String?
    private var isCheckingRevision = false
    private var lastRevisionCheck: Double = 0.0
    // counts reloads, so that a revision check started before one does not refresh everyone again after it.
    private var reloadCount = 0
    private var lastReload: Double = 0.0
    // whether answers were cached on disk at launch: the first revision seen then refreshes them, since they may predate
    // changes this device has not heard of (a cache from a build before revisions).
    private let hasCachedEntries: Bool
    private let workQueue = Queue(name: "org.telepath.badges")
    private var activeObserver: NSObjectProtocol?

    // internal: this device's copy of the account's own arrangement (`TelepathBadgeArrangement.swift`) announces through it too.
    let updatedPipe = ValuePipe<Int64>()
    private let cacheUrl: URL?
    private let session: URLSession

    /// The id of a person whose badges changed.
    public var updated: Signal<Int64, NoError> {
        return self.updatedPipe.signal()
    }

    private var flagsDisposable: Disposable?
    private var shownFlags: (Bool, Bool) = (true, true)

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15.0
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        self.session = URLSession(configuration: configuration)

        self.cacheUrl = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("telepath-badges.json")
        var cached: [Int64: Entry] = [:]
        if let cacheUrl = self.cacheUrl, let data = try? Data(contentsOf: cacheUrl), let stored = try? JSONDecoder().decode([String: Entry].self, from: data) {
            let now = Date().timeIntervalSince1970
            for (key, entry) in stored {
                if let userId = Int64(key), entry.expires > now {
                    cached[userId] = entry
                }
            }
        }
        self.entries = cached
        self.hasCachedEntries = !cached.isEmpty
        self.revision = UserDefaults.standard.string(forKey: TelepathBadgeStore.revisionDefaultsKey)
        // The badge switches redraw every badge shown: `updated` names each id this store knows.
        self.shownFlags = (TelepathFlags.showBadges, TelepathFlags.badgeParticles)
        self.flagsDisposable = (TelepathFlags.updated |> deliverOnMainQueue).start(next: { [weak self] _ in
            guard let self else {
                return
            }
            let flags = (TelepathFlags.showBadges, TelepathFlags.badgeParticles)
            if flags == self.shownFlags {
                return
            }
            self.shownFlags = flags
            self.lock.lock()
            let userIds = Array(self.entries.keys)
            self.lock.unlock()
            for userId in userIds {
                self.updatedPipe.putNext(userId)
            }
        })
        // the revision is checked every minute and whenever the app comes to the front (by the notification's name, so
        // that this module needs no UIKit).
        self.activeObserver = NotificationCenter.default.addObserver(forName: Notification.Name("UIApplicationDidBecomeActiveNotification"), object: nil, queue: nil, using: { [weak self] _ in
            guard let self else {
                return
            }
            self.workQueue.async {
                self.checkRevision(minimumInterval: 10.0)
            }
        })
        self.scheduleRevisionCheck()
    }

    /// The badges known for `userId` as they are shown: as the server sent them (which applies an owner's arrangement),
    /// with this device's copy of the arrangement laid over them for the account's own id, so an edit on the "my badges"
    /// page shows at once (`TelepathOwnBadgeArrangement`). nil until they have been asked for. Asks the server when they
    /// are missing or stale.
    public func badges(userId: Int64) -> [TelepathBadge]? {
        guard let badges = self.serverBadges(userId: userId) else {
            return nil
        }
        self.lock.lock()
        let asked = self.entries[userId].map { $0.asked ?? $0.fetched }
        self.lock.unlock()
        return TelepathOwnBadgeArrangementStorage.shared.arranged(badges: badges, asked: asked, userId: userId)
    }

    /// Asks the server about `userId` again now, keeping what is shown until the answer comes (through `updated` when it
    /// differs): after the account's own arrangement was saved.
    public func reload(userId: Int64) {
        self.request(userId: userId, force: true)
    }

    /// The badges known for `userId` as the server sent them, before any arrangement; nil until they have been asked for.
    /// Asks the server when they are missing or stale; stale ones are returned until the new answer replaces them.
    public func serverBadges(userId: Int64) -> [TelepathBadge]? {
        // Turned off in the appearance settings: none, and nothing is fetched.
        if !TelepathFlags.showBadges {
            return nil
        }
        let now = Date().timeIntervalSince1970
        self.lock.lock()
        let entry = self.entries[userId]
        let isFresh = entry.flatMap { !($0.stale ?? false) && $0.expires > now && now - $0.fetched < TelepathBadgeStore.refreshInterval } ?? false
        let failedRecently = self.failedAt[userId].flatMap { now - $0 < TelepathBadgeStore.failureBackoff } ?? false
        self.lock.unlock()
        if !isFresh && !failedRecently {
            self.request(userId: userId)
        }
        if let entry, entry.expires > now {
            return entry.badges
        }
        return nil
    }

    /// asks again about everyone it knows, in batches, at once. nothing is forgotten first: the badges on screen stay
    /// until the new answers arrive, which then come out through `updated` where they differ (a revoked badge as an empty
    /// list), and the disk cache is rewritten from them. records the server's current revision alongside, so that the
    /// next check does not ask everyone again for a change these answers already carry (one made between the first batch
    /// and the revision's answer, milliseconds apart, would wait for the refresh interval). nothing while badges are off.
    public func reload() {
        self.workQueue.async {
            let now = Date().timeIntervalSince1970
            if !TelepathFlags.showBadges || now - self.lastReload < TelepathBadgeStore.reloadInterval {
                return
            }
            self.lastReload = now
            self.reloadCount += 1
            self.refreshAll()
            // a check on its way records the revision it gets, and refreshes nothing, since a reload came after it.
            if self.isCheckingRevision {
                return
            }
            self.isCheckingRevision = true
            self.lastRevisionCheck = now
            self.fetchRevision(completion: { revision in
                self.isCheckingRevision = false
                if let revision {
                    self.setRevision(revision)
                }
            })
        }
    }

    /// marks every known answer stale (still shown) and asks about all of them again; nothing while badges are off.
    private func refreshAll() {
        if !TelepathFlags.showBadges {
            return
        }
        self.lock.lock()
        let userIds = Array(self.entries.keys)
        for userId in userIds {
            self.entries[userId]?.stale = true
        }
        self.lock.unlock()
        for userId in userIds {
            self.request(userId: userId, force: true)
        }
    }

    // MARK: - revision

    private func scheduleRevisionCheck() {
        self.workQueue.after(TelepathBadgeStore.revisionInterval, {
            self.checkRevision(minimumInterval: 0.0)
            self.scheduleRevisionCheck()
        })
    }

    /// on the work queue: asks the server for its revision, unless badges are off, nothing is known yet, a check is on
    /// its way or one was made less than `minimumInterval` ago. a revision that differs from the last one seen asks again
    /// about everyone known, unless a reload did since the check began; the first one seen does only when answers were
    /// cached at launch.
    private func checkRevision(minimumInterval: Double) {
        if !TelepathFlags.showBadges || self.isCheckingRevision {
            return
        }
        let now = Date().timeIntervalSince1970
        if now - self.lastRevisionCheck < minimumInterval {
            return
        }
        self.lock.lock()
        let isEmpty = self.entries.isEmpty
        self.lock.unlock()
        if isEmpty {
            return
        }
        self.isCheckingRevision = true
        self.lastRevisionCheck = now
        let reloadCount = self.reloadCount
        self.fetchRevision(completion: { revision in
            self.isCheckingRevision = false
            guard let revision else {
                return
            }
            let previous = self.revision
            if previous == revision {
                return
            }
            self.setRevision(revision)
            if reloadCount != self.reloadCount {
                return
            }
            if previous != nil || self.hasCachedEntries {
                self.refreshAll()
            }
        })
    }

    /// the server's revision, on the work queue; nil when it did not answer with one (a server from before it, no
    /// network).
    private func fetchRevision(completion: @escaping (String?) -> Void) {
        guard var request = TelepathServerClient.request(path: TelepathBadgeStore.revisionPath, method: "GET") else {
            completion(nil)
            return
        }
        request.timeoutInterval = 8.0
        let task = self.session.dataTask(with: request, completionHandler: { data, response, _ in
            var revision: String?
            if let data, let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200, let decoded = try? JSONDecoder().decode(Revision.self, from: data), !decoded.rev.isEmpty {
                revision = decoded.rev
            }
            self.workQueue.async {
                completion(revision)
            }
        })
        task.resume()
    }

    /// on the work queue.
    private func setRevision(_ revision: String) {
        self.revision = revision
        UserDefaults.standard.set(revision, forKey: TelepathBadgeStore.revisionDefaultsKey)
    }

    // MARK: - requests

    /// asks the server about `userId` unless it is already waiting or on its way; `force` asks again after the request
    /// on its way when there is one, since its answer may be older than the reason for asking.
    private func request(userId: Int64, force: Bool = false) {
        self.lock.lock()
        if self.waitingSet.contains(userId) {
            self.lock.unlock()
            return
        }
        if self.inFlight.contains(userId) {
            if force {
                self.requestAgain.insert(userId)
            }
            self.lock.unlock()
            return
        }
        // someone with nothing to show yet goes before answers that are only being refreshed.
        let now = Date().timeIntervalSince1970
        if let entry = self.entries[userId], entry.expires > now {
            self.waiting.append(userId)
        } else {
            self.waiting.insert(userId, at: 0)
        }
        self.waitingSet.insert(userId)
        let schedule = self.scheduleFlushLocked()
        let delay = max(TelepathBadgeStore.flushDelay, self.nextSendAt - now)
        self.lock.unlock()
        if schedule {
            self.workQueue.after(delay, {
                self.flush()
            })
        }
    }

    /// with the lock held: whether the caller is to schedule a flush (none is scheduled and no request is on its way).
    private func scheduleFlushLocked() -> Bool {
        if self.isFlushScheduled || self.isSending || self.waiting.isEmpty {
            return false
        }
        self.isFlushScheduled = true
        return true
    }

    /// sends the next request: up to `batchLimit` waiting ids in one batch, or one id to a server without the batch route.
    private func flush() {
        self.lock.lock()
        self.isFlushScheduled = false
        if self.isSending || self.waiting.isEmpty {
            self.lock.unlock()
            return
        }
        let useBatch = Date().timeIntervalSince1970 >= self.batchUnsupportedUntil
        let userIds = Array(self.waiting.prefix(useBatch ? TelepathBadgeStore.batchLimit : 1))
        self.waiting.removeFirst(userIds.count)
        for userId in userIds {
            self.waitingSet.remove(userId)
            self.inFlight.insert(userId)
        }
        self.isSending = true
        self.lock.unlock()
        if useBatch {
            self.sendBatch(userIds: userIds, attempt: 0)
        } else {
            self.sendSingle(userId: userIds[0], attempt: 0)
        }
    }

    private static func shouldRetry(status: Int, attempt: Int) -> Bool {
        return (status == 429 || status == 502 || status == 503 || status == 504) && attempt < TelepathBadgeStore.retryDelays.count
    }

    private func sendBatch(userIds: [Int64], attempt: Int) {
        let keys = userIds.map { (userId: $0, key: TelepathBadgeStore.lookupKey(userId: $0)) }
        guard let body = try? JSONSerialization.data(withJSONObject: ["keys": keys.map { $0.key }], options: []), let request = TelepathServerClient.request(path: TelepathBadgeStore.batchPath, method: "POST", body: body) else {
            self.complete(userIds: userIds, answers: [:], asked: 0.0, nextAfter: TelepathBadgeStore.batchSpacing)
            return
        }
        let asked = Date().timeIntervalSince1970
        let task = self.session.dataTask(with: request, completionHandler: { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, let data {
                var answers: [Int64: Verified] = [:]
                if let batch = try? JSONDecoder().decode(BatchAnswer.self, from: data) {
                    for (userId, key) in keys {
                        if let answer = batch.answers[key], let verified = TelepathBadgeStore.verify(answer: answer, key: key) {
                            answers[userId] = verified
                        }
                    }
                }
                // an id the server left out (or whose answer does not verify) keeps what is known.
                self.complete(userIds: userIds, answers: answers, asked: asked, nextAfter: TelepathBadgeStore.batchSpacing)
            } else if status == 404 {
                // a server from before the batch route: one key at a time, paced under its rate limit, and the batch
                // again later.
                self.lock.lock()
                self.batchUnsupportedUntil = Date().timeIntervalSince1970 + TelepathBadgeStore.batchUnsupportedInterval
                self.lock.unlock()
                self.putBack(userIds: userIds)
            } else if TelepathBadgeStore.shouldRetry(status: status, attempt: attempt) {
                self.workQueue.after(TelepathBadgeStore.retryDelays[attempt], {
                    self.sendBatch(userIds: userIds, attempt: attempt + 1)
                })
            } else {
                self.complete(userIds: userIds, answers: [:], asked: asked, nextAfter: TelepathBadgeStore.batchSpacing)
            }
        })
        task.resume()
    }

    private func sendSingle(userId: Int64, attempt: Int) {
        let key = TelepathBadgeStore.lookupKey(userId: userId)
        guard let request = TelepathServerClient.request(path: TelepathBadgeStore.lookupPath + key, method: "GET") else {
            self.complete(userIds: [userId], answers: [:], asked: 0.0, nextAfter: TelepathBadgeStore.singleRequestSpacing)
            return
        }
        let asked = Date().timeIntervalSince1970
        let task = self.session.dataTask(with: request, completionHandler: { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if TelepathBadgeStore.shouldRetry(status: status, attempt: attempt) {
                self.workQueue.after(TelepathBadgeStore.retryDelays[attempt], {
                    self.sendSingle(userId: userId, attempt: attempt + 1)
                })
                return
            }
            var answers: [Int64: Verified] = [:]
            if status == 200, let data, let verified = TelepathBadgeStore.verify(data: data, key: key) {
                answers[userId] = verified
            }
            self.complete(userIds: [userId], answers: answers, asked: asked, nextAfter: TelepathBadgeStore.singleRequestSpacing)
        })
        task.resume()
    }

    /// returns ids whose request could not be sent as it was to the front of the queue, and sends the next request.
    private func putBack(userIds: [Int64]) {
        self.lock.lock()
        for userId in userIds {
            self.inFlight.remove(userId)
            // they are asked for again anyway.
            self.requestAgain.remove(userId)
        }
        let back = userIds.filter { !self.waitingSet.contains($0) }
        self.waiting.insert(contentsOf: back, at: 0)
        self.waitingSet.formUnion(back)
        self.isSending = false
        let schedule = self.scheduleFlushLocked()
        self.lock.unlock()
        if schedule {
            self.workQueue.after(TelepathBadgeStore.singleRequestSpacing, {
                self.flush()
            })
        }
    }

    /// keeps the verified `answers` of a request about `userIds` sent at `asked`, announces the ids whose badges changed
    /// and sends the next request after `delay`. a failed request (no answer, an error status, an answer that does not
    /// verify) keeps what is known, and its ids are not asked for again by reading them for `failureBackoff`.
    private func complete(userIds: [Int64], answers: [Int64: Verified], asked: Double, nextAfter delay: Double) {
        let now = Date().timeIntervalSince1970
        var changedIds: [Int64] = []
        var againIds: [Int64] = []
        self.lock.lock()
        for userId in userIds {
            self.inFlight.remove(userId)
            if self.requestAgain.remove(userId) != nil {
                againIds.append(userId)
            }
            guard let answer = answers[userId] else {
                self.failedAt[userId] = now
                continue
            }
            self.failedAt.removeValue(forKey: userId)
            let previous = self.entries[userId]
            // the account's own badges are shown from its own answer while that is newer than the lookup
            // (`TelepathOwnBadgeArrangementStorage.arranged`), so for it a newer lookup is a change too.
            if previous?.badges != answer.badges || TelepathOwnBadgeArrangementStorage.shared.granted(userId: userId) != nil {
                changedIds.append(userId)
            }
            self.entries[userId] = Entry(badges: answer.badges, expires: answer.expires, fetched: now, asked: asked, stale: nil)
        }
        if self.failedAt.count > 1000 {
            self.failedAt = self.failedAt.filter { now - $0.value < TelepathBadgeStore.failureBackoff }
        }
        let snapshot: [Int64: Entry]? = answers.isEmpty ? nil : self.entries
        self.isSending = false
        self.nextSendAt = now + delay
        self.lock.unlock()

        if let snapshot {
            self.store(snapshot)
        }
        if !changedIds.isEmpty {
            Queue.mainQueue().async {
                for userId in changedIds {
                    self.updatedPipe.putNext(userId)
                }
            }
        }
        for userId in againIds {
            self.request(userId: userId)
        }
        self.lock.lock()
        let schedule = self.scheduleFlushLocked()
        self.lock.unlock()
        if schedule {
            self.workQueue.after(delay, {
                self.flush()
            })
        }
    }

    private func store(_ entries: [Int64: Entry]) {
        guard let cacheUrl = self.cacheUrl else {
            return
        }
        var stored: [String: Entry] = [:]
        for (userId, entry) in entries {
            stored["\(userId)"] = entry
        }
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: cacheUrl, options: [.atomic])
        }
    }

    private static func lookupKey(userId: Int64) -> String {
        let digest = SHA256.hash(data: Data((TelepathBadgeStore.keyPrefix + "\(userId)").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static let publicKey: Curve25519.Signing.PublicKey? = {
        guard let publicKeyData = Data(base64Encoded: TelepathBadgeStore.publicKeyBase64) else {
            return nil
        }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData)
    }()

    /// The answer's badges when its signature checks out, it is about `key` and it has not expired.
    private static func verify(data: Data, key: String) -> Verified? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            return nil
        }
        return TelepathBadgeStore.verify(answer: answer, key: key)
    }

    private static func verify(answer: Answer, key: String) -> Verified? {
        guard let payloadData = Data(base64Encoded: answer.payload), let signature = Data(base64Encoded: answer.sig) else {
            return nil
        }
        guard let publicKey = TelepathBadgeStore.publicKey, publicKey.isValidSignature(signature, for: payloadData) else {
            return nil
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: payloadData), payload.v == 1, payload.key == key, payload.exp > Date().timeIntervalSince1970 else {
            return nil
        }
        var badges: [TelepathBadge] = []
        for item in payload.items.prefix(6) {
            guard let fileId = Int64(item.emoji), fileId > 0 else {
                continue
            }
            let placement = item.placement.flatMap(TelepathBadge.Placement.init(rawValue:)) ?? .right
            badges.append(TelepathBadge(customEmojiFileId: fileId, placement: placement, title: item.title, isDescription: item.desc ?? false))
        }
        return (badges, payload.exp)
    }
}

public extension TelepathBadgeStore {
    /// The id a peer's badges are stored under: a user's own id (not a bot's), a channel's or supergroup's in the bot API's
    /// form (-100…), which no user id can take. Nil for anyone else.
    static func badgeId(peer: EnginePeer?) -> Int64? {
        switch peer {
        case let .user(user):
            // A forward's hidden author is a stand-in user outside the cloud's namespace.
            guard user.botInfo == nil, user.id.namespace == Namespaces.Peer.CloudUser else {
                return nil
            }
            return user.id.id._internalGetInt64Value()
        case let .channel(channel):
            guard channel.id.namespace == Namespaces.Peer.CloudChannel else {
                return nil
            }
            return -1000000000000 - channel.id.id._internalGetInt64Value()
        default:
            return nil
        }
    }
}
