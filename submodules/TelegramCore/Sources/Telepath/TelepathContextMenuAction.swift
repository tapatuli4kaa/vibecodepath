import Foundation

/// Telepath: the actions of a message's menu that settings ▸ telepath ▸ messages ▸ context menu can hide or move. A case's
/// raw value is what the options store, so it never changes; the order of the cases is the menu's own order.
public enum TelepathContextMenuAction: String, CaseIterable {
    case viewInChat
    case addToFavorites
    case shareCallStats
    case rateCall
    case saveTelegramTone
    case increaseSpeed
    case sendGift
    case reply
    case sendNow
    case editTime
    case copyStickerId
    case shot
    case copy
    case translate
    case speak
    case saveMedia
    case saveToFiles
    case sendLogs
    case messageReplies
    case edit
    case renameFile
    case editPrice
    case suggestPost
    case unvote
    case addTask
    case pin
    case stopPoll
    case copyLink
    case saveGif
    case editSticker
    case viewStickerSet
    case forward
    case hideForwardName
    case saveToCloud
    /// The row that opens the hidden actions. Always there when something is hidden; it never moves.
    case telepath
    case selectFromUser
    case report
    case restrict
    case statistics
    case pollStats
    case factCheck
    case viewInChannel
    case delete
    case select

    /// Whether telepath added the action to the menu. Only these can go into its telepath row's list; telegram's own can
    /// be moved within the menu, but never out of it.
    public var isTelepathAction: Bool {
        switch self {
        case .copyStickerId, .shot, .renameFile, .hideForwardName, .saveToCloud, .selectFromUser, .restrict:
            return true
        default:
            return false
        }
    }

    /// Whether the action can take another place in the menu: every one but the telepath row.
    public var canMove: Bool {
        return self != .telepath
    }

    /// Whether the action can go into the telepath row's list instead of the menu itself.
    public var canHide: Bool {
        return self.isTelepathAction
    }

    /// Every action in the stored order: unknown and repeated names are ignored, actions the order does not name follow
    /// in their own order, and the actions that cannot move keep their own places.
    public static func ordered(_ stored: [String]) -> [TelepathContextMenuAction] {
        var seen = Set<TelepathContextMenuAction>()
        var movable: [TelepathContextMenuAction] = []
        for value in stored {
            if let action = TelepathContextMenuAction(rawValue: value), action.canMove, seen.insert(action).inserted {
                movable.append(action)
            }
        }
        for action in allCases where action.canMove && seen.insert(action).inserted {
            movable.append(action)
        }
        var iterator = movable.makeIterator()
        return allCases.map { action in
            if action.canMove, let next = iterator.next() {
                return next
            }
            return action
        }
    }

    /// The order to store: empty when it is the menu's own.
    public static func storedOrder(_ stored: [String]) -> [String] {
        let result = self.ordered(stored)
        return result == self.allCases ? [] : result.map(\.rawValue)
    }

    /// The stored hidden actions without unknown names and actions that cannot be hidden.
    public static func hidden(_ stored: Set<String>) -> Set<String> {
        return Set(allCases.filter { $0.canHide && stored.contains($0.rawValue) }.map(\.rawValue))
    }
}
