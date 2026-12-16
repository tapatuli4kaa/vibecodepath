import Foundation
import Postbox
import SwiftSignalKit

// telepath: the options of telepath ▸ messages that the chat list, the chat screen and the notifications read: hide
// notifications, spoilers, the disguised-link warning and the chat list's read actions. the notification and spoiler
// options are mirrored into the app group (`TelepathSharedFlags`) for the notification extension.
extension TelepathFlags {
    // MARK: - hide notifications

    /// the master switch of "hide notifications"; only its categories that are on are hidden, and with none on it
    /// hides nothing.
    public static var hideNotifications: Bool {
        get { return bool("hideNotifications", false) }
        set {
            setBool("hideNotifications", newValue)
            TelepathSharedFlags.store()
        }
    }

    /// no unseen-reaction badge in the chat list, no reactions button in chats, no "reacted to your message" preview.
    public static var hideReactionNotifications: Bool {
        get { return bool("hideReactionNotifications", false) }
        set {
            setBool("hideReactionNotifications", newValue)
            TelepathSharedFlags.store()
        }
    }

    /// no unseen-mention badge in the chat list and no mentions button in chats.
    public static var hideMentionNotifications: Bool {
        get { return bool("hideMentionNotifications", false) }
        set {
            setBool("hideMentionNotifications", newValue)
            TelepathSharedFlags.store()
        }
    }

    /// no in-app notification, push or chat list badge for received ton.
    public static var hideMoneyNotifications: Bool {
        get { return bool("hideMoneyNotifications", false) }
        set {
            setBool("hideMoneyNotifications", newValue)
            TelepathSharedFlags.store()
        }
    }

    /// whether any category is chosen; the master switch is offered only with one.
    public static var hasHiddenNotificationCategories: Bool {
        return hideReactionNotifications || hideMentionNotifications || hideMoneyNotifications
    }

    /// what the app hides now: the master switch and the category.
    public static var effectiveHideReactionNotifications: Bool {
        return hideNotifications && hideReactionNotifications
    }

    public static var effectiveHideMentionNotifications: Bool {
        return hideNotifications && hideMentionNotifications
    }

    public static var effectiveHideMoneyNotifications: Bool {
        return hideNotifications && hideMoneyNotifications
    }

    /// whether a message with this media is a money notification: received ton.
    public static func isMoneyNotification(media: [Media]) -> Bool {
        return media.contains(where: { media in
            if let action = media as? TelegramMediaAction, case .gramTransfer = action.action {
                return true
            }
            return false
        })
    }

    /// whether a push with these `loc-key`s announces money (`isMoneyNotification`).
    public static func isMoneyNotificationKey(_ key: String) -> Bool {
        return key.hasPrefix("MESSAGE_GRAM_TRANSFER") || key.hasPrefix("REACT_GRAM_TRANSFER") || key == "MONEYTRANSFER"
    }

    // MARK: - spoilers

    /// text spoilers render as plain text everywhere (messages, previews, replies, notifications). the login codes in
    /// the telegram notifications chat stay covered.
    public static var disableTextSpoilers: Bool {
        get { return bool("disableTextSpoilers", false) }
        set {
            setBool("disableTextSpoilers", newValue)
            TelepathSharedFlags.store()
        }
    }

    /// media sent under a spoiler shows without its cover everywhere (messages, previews, replies, shared media,
    /// notifications).
    public static var disableMediaSpoilers: Bool {
        get { return bool("disableMediaSpoilers", false) }
        set {
            setBool("disableMediaSpoilers", newValue)
            TelepathSharedFlags.store()
        }
    }

    // MARK: - links

    /// a text link whose visible text is another address than the one it opens gets a red mark, and opening it asks
    /// first, naming the real address. checked on the device only.
    public static var warnMisleadingLinks: Bool {
        get { return bool("warnMisleadingLinks", true) }
        set { setBool("warnMisleadingLinks", newValue) }
    }

    // MARK: - read actions

    /// "Read Mentions" in a chat's long-press menu in the chat list while it has unseen mentions.
    public static var readActionsMentions: Bool {
        get { return bool("readActionsMentions", true) }
        set { setBool("readActionsMentions", newValue) }
    }

    /// "Read Reactions" in a chat's long-press menu in the chat list while it has unseen reactions.
    public static var readActionsReactions: Bool {
        get { return bool("readActionsReactions", true) }
        set { setBool("readActionsReactions", newValue) }
    }

    /// "Read All" in the long-press menus of the all chats tab and of the chats tab bar item while something outside
    /// the archive is unread.
    public static var readActionsAllChats: Bool {
        get { return bool("readActionsAllChats", true) }
        set { setBool("readActionsAllChats", newValue) }
    }
}
