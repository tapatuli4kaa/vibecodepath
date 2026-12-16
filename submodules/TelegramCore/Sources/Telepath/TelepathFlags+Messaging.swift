import Foundation
import SwiftSignalKit

// Telepath: the options of Settings ▸ telepath ▸ Messages that the messaging package owns: seconds in times and the
// places they are shown in, message deletion effects, sending inline results without "via @bot".
extension TelepathFlags {
    // MARK: - Seconds in times

    /// where "seconds in times" can be switched on and off separately (`TimestampSecondsPlace` in TextFormat mirrors
    /// it for the formatters).
    public enum SecondsPlace {
        /// the time in a message bubble's status corner.
        case bubbles
        /// the time on a chat list row (and on shared media and call list rows).
        case chatList
        /// a user's last seen: the exact time instead of "N minutes ago".
        case lastSeen
        /// every other time of something that happened: message info, read and reaction times, media dates, logs.
        case other
    }

    // the master keeps the key of the setting it grew from ("seconds in message time"), so its value carries over.
    private static let secondsInTimesKey = "telepath.showMessageSeconds"
    private static let secondsInTimesLock = NSLock()
    private static var secondsInTimesCache: Bool?

    /// seconds in the times the app shows, in the places switched on below. off by default.
    public static var secondsInTimes: Bool {
        get {
            secondsInTimesLock.lock()
            defer {
                secondsInTimesLock.unlock()
            }
            if let value = secondsInTimesCache {
                return value
            }
            let value = (UserDefaults.standard.object(forKey: secondsInTimesKey) as? Bool) ?? false
            secondsInTimesCache = value
            return value
        }
        set {
            secondsInTimesLock.lock()
            secondsInTimesCache = newValue
            secondsInTimesLock.unlock()
            UserDefaults.standard.set(newValue, forKey: secondsInTimesKey)
            // announces the change on `updated` like every other option (the stored value is only a change counter).
            setInt("secondsInTimesRevision", int("secondsInTimesRevision", 0) &+ 1)
        }
    }

    /// forgets the cached master, after the user defaults were rewritten behind the setter's back (a settings profile
    /// was applied). `TelepathSettings.reloadFromDefaults()` calls it.
    public static func reloadSecondsInTimesFromDefaults() {
        secondsInTimesLock.lock()
        secondsInTimesCache = nil
        secondsInTimesLock.unlock()
    }

    /// seconds in message bubbles; on by default, which is what the master alone did before the places existed.
    public static var secondsInBubbles: Bool {
        get { return bool("secondsInBubbles", true) }
        set { setBool("secondsInBubbles", newValue) }
    }

    /// seconds on chat list rows (and shared media and call list rows).
    public static var secondsInChatList: Bool {
        get { return bool("secondsInChatList", false) }
        set { setBool("secondsInChatList", newValue) }
    }

    /// the exact last seen, with seconds, instead of "N minutes ago".
    public static var secondsInLastSeen: Bool {
        get { return bool("secondsInLastSeen", false) }
        set { setBool("secondsInLastSeen", newValue) }
    }

    /// seconds everywhere else a time of something that happened is shown.
    public static var secondsInOtherPlaces: Bool {
        get { return bool("secondsInOtherPlaces", false) }
        set { setBool("secondsInOtherPlaces", newValue) }
    }

    /// whether a time shown in `place` carries its seconds: the master and the place's own switch.
    public static func showsSeconds(in place: SecondsPlace) -> Bool {
        guard secondsInTimes else {
            return false
        }
        switch place {
        case .bubbles:
            return secondsInBubbles
        case .chatList:
            return secondsInChatList
        case .lastSeen:
            return secondsInLastSeen
        case .other:
            return secondsInOtherPlaces
        }
    }

    public static func setShowsSeconds(_ value: Bool, in place: SecondsPlace) {
        switch place {
        case .bubbles:
            secondsInBubbles = value
        case .chatList:
            secondsInChatList = value
        case .lastSeen:
            secondsInLastSeen = value
        case .other:
            secondsInOtherPlaces = value
        }
    }

    // MARK: - Deletion

    /// deleted messages turn to dust; off, they disappear as in a chat without the effect.
    public static var messageDeletionEffects: Bool {
        get { return bool("messageDeletionEffects", true) }
        set { setBool("messageDeletionEffects", newValue) }
    }

    // MARK: - Inline bots

    /// an inline bot's result is sent as the account's own message, without "via @bot" and its buttons, and the bot
    /// cannot edit it later. games, invoices and widgets still go through the bot.
    public static var sendInlineResultsWithoutVia: Bool {
        get { return bool("sendInlineResultsWithoutVia", false) }
        set { setBool("sendInlineResultsWithoutVia", newValue) }
    }
}
