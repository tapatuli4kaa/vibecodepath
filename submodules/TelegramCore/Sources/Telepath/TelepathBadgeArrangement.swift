import Foundation
import SwiftSignalKit

/// how the account owner arranged their own badges (settings ▸ telepath ▸ appearance ▸ my badges): the badges before the
/// name and after it, each side in order, the hidden ones, and the badge whose title the profile shows as the
/// description. the badge server keeps it and applies it in its signed answers, so other people see it too
/// (`TelepathOwnBadges`); this is the client's copy of that state.
public struct TelepathOwnBadgeArrangement: Codable, Equatable {
    /// custom emoji file ids before the name, first leftmost.
    public var left: [Int64]
    /// custom emoji file ids after the name, first nearest to it.
    public var right: [Int64]
    /// custom emoji file ids not shown, in the order they were hidden.
    public var hidden: [Int64]
    /// the badge whose title the profile shows; nil for the first shown one that has a title.
    public var descriptionFileId: Int64?

    public init(left: [Int64], right: [Int64], hidden: [Int64], descriptionFileId: Int64?) {
        self.left = left
        self.right = right
        self.hidden = hidden
        self.descriptionFileId = descriptionFileId
    }

    /// the arrangement `badges` have as they come: each on its own side, in its order, none hidden.
    public init(badges: [TelepathBadge]) {
        self.left = badges.filter({ $0.placement == .left }).map(\.customEmojiFileId)
        self.right = badges.filter({ $0.placement == .right }).map(\.customEmojiFileId)
        self.hidden = []
        self.descriptionFileId = nil
    }

    /// this arrangement made to cover exactly `badges`: ids it names that are not among them are dropped, and badges it
    /// does not name yet (granted since) join the end of their own side.
    public func normalized(badges: [TelepathBadge]) -> TelepathOwnBadgeArrangement {
        let known = Set(badges.map(\.customEmojiFileId))
        var seen = Set<Int64>()
        func keep(_ ids: [Int64]) -> [Int64] {
            var result: [Int64] = []
            for id in ids where known.contains(id) && !seen.contains(id) {
                seen.insert(id)
                result.append(id)
            }
            return result
        }
        var left = keep(self.left)
        var right = keep(self.right)
        let hidden = keep(self.hidden)
        for badge in badges where !seen.contains(badge.customEmojiFileId) {
            seen.insert(badge.customEmojiFileId)
            switch badge.placement {
            case .left:
                left.append(badge.customEmojiFileId)
            case .right:
                right.append(badge.customEmojiFileId)
            }
        }
        var descriptionFileId = self.descriptionFileId
        if let current = descriptionFileId, !known.contains(current) {
            descriptionFileId = nil
        }
        return TelepathOwnBadgeArrangement(left: left, right: right, hidden: hidden, descriptionFileId: descriptionFileId)
    }

    /// `badges` as they are shown under this arrangement: the left ones, then the right ones, each in order and with its
    /// arranged placement; hidden ones left out; titles as the server sent them.
    public func apply(badges: [TelepathBadge]) -> [TelepathBadge] {
        let arrangement = self.normalized(badges: badges)
        var result: [TelepathBadge] = []
        for (ids, placement) in [(arrangement.left, TelepathBadge.Placement.left), (arrangement.right, TelepathBadge.Placement.right)] {
            for id in ids {
                if let badge = badges.first(where: { $0.customEmojiFileId == id }) {
                    result.append(TelepathBadge(customEmojiFileId: id, placement: placement, title: badge.title))
                }
            }
        }
        return result
    }
}

/// the client's copy of each account's arrangement, by the account's user id, in the app's user defaults: the last state
/// the server answered with, or an edit on its way to it. read once and then served from memory, since list rows ask for
/// badges on every layout (off the main thread too).
///
/// with it, every badge granted to the account as the server's last answer about the account's own badges listed them
/// (hidden ones included), and when that answer came. the signed lookups leave hidden badges out, so a badge brought
/// back from hidden is known only from here until a lookup asked after the save comes back.
final class TelepathOwnBadgeArrangementStorage {
    static let shared = TelepathOwnBadgeArrangementStorage()

    private static let defaultsKey = "telepath.badges.ownArrangement"
    private static let grantedDefaultsKey = "telepath.badges.ownGranted"

    struct Granted: Codable {
        var badges: [TelepathBadge]
        /// when the server answered with them (unix time).
        var time: Double
    }

    private let lock = NSLock()
    private var arrangements: [Int64: TelepathOwnBadgeArrangement] = [:]
    private var grantedByUser: [Int64: Granted] = [:]

    private init() {
        if let data = UserDefaults.standard.data(forKey: TelepathOwnBadgeArrangementStorage.defaultsKey), let stored = try? JSONDecoder().decode([String: TelepathOwnBadgeArrangement].self, from: data) {
            for (key, arrangement) in stored {
                if let userId = Int64(key) {
                    self.arrangements[userId] = arrangement
                }
            }
        }
        if let data = UserDefaults.standard.data(forKey: TelepathOwnBadgeArrangementStorage.grantedDefaultsKey), let stored = try? JSONDecoder().decode([String: Granted].self, from: data) {
            for (key, value) in stored {
                if let userId = Int64(key) {
                    self.grantedByUser[userId] = value
                }
            }
        }
    }

    func arrangement(userId: Int64) -> TelepathOwnBadgeArrangement? {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.arrangements[userId]
    }

    func setArrangement(_ arrangement: TelepathOwnBadgeArrangement?, userId: Int64) {
        self.lock.lock()
        self.arrangements[userId] = arrangement
        var stored: [String: TelepathOwnBadgeArrangement] = [:]
        for (key, value) in self.arrangements {
            stored["\(key)"] = value
        }
        self.lock.unlock()
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: TelepathOwnBadgeArrangementStorage.defaultsKey)
        }
    }

    func granted(userId: Int64) -> Granted? {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.grantedByUser[userId]
    }

    /// keeps `badges` as every badge granted to the account with user id `userId`, as the server just answered.
    func setGranted(_ badges: [TelepathBadge], userId: Int64) {
        self.lock.lock()
        self.grantedByUser[userId] = Granted(badges: badges, time: Date().timeIntervalSince1970)
        var stored: [String: Granted] = [:]
        for (key, value) in self.grantedByUser {
            stored["\(key)"] = value
        }
        self.lock.unlock()
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: TelepathOwnBadgeArrangementStorage.grantedDefaultsKey)
        }
    }

    /// the lookup's `badges` (asked for at `asked`) with this device's arrangement laid over them. the arrangement is laid
    /// over every granted badge instead when the server's own answer is newer than the lookup: the lookup leaves out
    /// whatever was hidden when it was asked, so a badge just brought back from hidden would otherwise be dropped (and
    /// with every badge hidden before, the lookup is empty and nothing at all would show).
    func arranged(badges: [TelepathBadge], asked: Double?, userId: Int64) -> [TelepathBadge] {
        guard let arrangement = self.arrangement(userId: userId) else {
            return badges
        }
        var base = badges
        if let granted = self.granted(userId: userId), !granted.badges.isEmpty, granted.time > (asked ?? 0.0) {
            base = granted.badges
        }
        return arrangement.apply(badges: base)
    }
}

public extension TelepathBadgeStore {
    /// every badge granted to the account with user id `userId` (hidden ones included, with titles) as the server last
    /// listed them to this device; nil before it has.
    func ownGrantedBadges(userId: Int64) -> [TelepathBadge]? {
        return TelepathOwnBadgeArrangementStorage.shared.granted(userId: userId)?.badges
    }

    /// this device's copy of the arrangement of the account with user id `userId`; nil when it has none.
    func ownArrangement(userId: Int64) -> TelepathOwnBadgeArrangement? {
        return TelepathOwnBadgeArrangementStorage.shared.arrangement(userId: userId)
    }

    /// keeps `arrangement` as this device's copy for the account with user id `userId` (nil drops it) and redraws that
    /// id's badges wherever they are shown (`updated` names it). the copy is laid over the server's answers for that id
    /// only, so an edit shows at once, before the server's signed answer carries it; only the account's own id is passed.
    func setOwnArrangement(_ arrangement: TelepathOwnBadgeArrangement?, userId: Int64) {
        TelepathOwnBadgeArrangementStorage.shared.setArrangement(arrangement, userId: userId)
        Queue.mainQueue().async {
            self.updatedPipe.putNext(userId)
        }
    }

    /// the badge whose title the profile shows for `userId` (the description under the profile, and its footer): the one
    /// chosen on the "my badges" page while it is shown and has a title, otherwise the first shown badge with a title
    /// (the server puts the chosen one first in its answers). nil when no shown badge has one.
    func descriptionBadge(userId: Int64) -> TelepathBadge? {
        guard let badges = self.badges(userId: userId) else {
            return nil
        }
        let titled = badges.filter { !($0.title ?? "").isEmpty }
        if let chosenFileId = self.ownArrangement(userId: userId)?.descriptionFileId, let chosen = titled.first(where: { $0.customEmojiFileId == chosenFileId }) {
            return chosen
        }
        // the owner's choice, as the server marks it for everyone.
        if let chosen = titled.first(where: { $0.isDescription }) {
            return chosen
        }
        return titled.first
    }
}
