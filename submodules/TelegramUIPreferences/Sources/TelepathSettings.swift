import Foundation
import TelegramCore

/// Telepath client options. They live in the app's own user defaults: every reader is in the main app, and a missing
/// value reads as the default, so nothing has to be migrated or synced.
///
/// Values are read on hot paths (every message and member cell layout), so each one is read from user defaults once
/// and then served from memory; setters update both.
public enum TelepathSettings {
    private struct Key {
        let name: String
        let defaultValue: Bool
    }

    private static let showPeerIdsKey = Key(name: "telepath.showPeerIds", defaultValue: true)
    // Telepath: "telepath.showMessageSeconds" is TelepathFlags.secondsInTimes's now (TelegramCore, where the
    // formatters can read it).
    private static let showJoinDatesKey = Key(name: "telepath.showJoinDates", defaultValue: true)
    private static let showForwardDatesKey = Key(name: "telepath.showForwardDates", defaultValue: true)

    private static let lock = NSLock()
    private static var cache: [String: Bool] = [:]

    private static func value(_ key: Key) -> Bool {
        lock.lock()
        defer {
            lock.unlock()
        }
        if let value = cache[key.name] {
            return value
        }
        let value = (UserDefaults.standard.object(forKey: key.name) as? Bool) ?? key.defaultValue
        cache[key.name] = value
        return value
    }

    private static func setValue(_ value: Bool, _ key: Key) {
        lock.lock()
        cache[key.name] = value
        lock.unlock()
        UserDefaults.standard.set(value, forKey: key.name)
    }

    // Telepath: after the user defaults were rewritten behind the setters' back (a settings profile was applied),
    // forgets every cached value so the next read comes from user defaults.
    public static func reloadFromDefaults() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
        TelepathFlags.reloadSecondsInTimesFromDefaults()
    }

    /// IDs of users, bots, groups and channels in their profiles.
    public static var showPeerIds: Bool {
        get {
            return value(showPeerIdsKey)
        }
        set {
            setValue(newValue, showPeerIdsKey)
        }
    }

    /// Seconds in the times the app shows: the master of `TelepathFlags.secondsInTimes`, whose places choose where.
    public static var showMessageSeconds: Bool {
        get {
            return TelepathFlags.secondsInTimes
        }
        set {
            TelepathFlags.secondsInTimes = newValue
        }
    }

    /// The date a member joined, in the member lists of groups and channels.
    public static var showJoinDates: Bool {
        get {
            return value(showJoinDatesKey)
        }
        set {
            setValue(newValue, showJoinDatesKey)
        }
    }

    /// When the original of a forwarded message was written, as a row of the message's context menu.
    public static var showForwardDates: Bool {
        get {
            return value(showForwardDatesKey)
        }
        set {
            setValue(newValue, showForwardDatesKey)
        }
    }

    /// The ID in the form bots and the Bot API use: users as is, basic groups negative, channels and supergroups
    /// with the -100 prefix.
    public static func displayId(_ peerId: EnginePeer.Id) -> String {
        let value = peerId.id._internalGetInt64Value()
        if peerId.namespace == Namespaces.Peer.CloudChannel {
            return "-100\(value)"
        } else if peerId.namespace == Namespaces.Peer.CloudGroup {
            return "-\(value)"
        } else {
            return "\(value)"
        }
    }
}
