import Foundation

// Telepath: the options of settings ▸ telepath ▸ messages ▸ context menu, with their defaults.
extension TelepathFlags {
    /// The message menu's actions that are not in the menu itself but in its telepath row's list (raw values of
    /// `TelepathContextMenuAction`). The ones a chat rarely needs start there (select from user, forward without the
    /// sender's name, restrict); the rest, telepath's save to cloud, rename file and shot among them, start in the menu.
    public static var contextMenuHiddenActions: Set<String> {
        get {
            let stored = string("contextMenuHiddenActions", "selectFromUser,hideForwardName,restrict")
            let names = stored.split(separator: ",").map { String($0) }
            return TelepathContextMenuAction.hidden(Set(names))
        }
        set {
            let names = TelepathContextMenuAction.hidden(newValue)
            let ordered = TelepathContextMenuAction.allCases.map(\.rawValue).filter { names.contains($0) }
            setString("contextMenuHiddenActions", ordered.joined(separator: ","))
        }
    }

    /// The order of the message menu's actions (raw values of `TelepathContextMenuAction`); empty for the menu's own.
    public static var contextMenuOrder: [String] {
        get {
            let stored = string("contextMenuOrder", "")
            if stored.isEmpty {
                return []
            }
            return TelepathContextMenuAction.storedOrder(stored.split(separator: ",").map { String($0) })
        }
        set {
            setString("contextMenuOrder", TelepathContextMenuAction.storedOrder(newValue).joined(separator: ","))
        }
    }

    /// Whether an action of the message menu is in the menu itself rather than in its telepath row's list.
    public static func contextMenuShows(_ action: TelepathContextMenuAction) -> Bool {
        if !action.canHide {
            return true
        }
        return !contextMenuHiddenActions.contains(action.rawValue)
    }

    public static func setContextMenuShows(_ action: TelepathContextMenuAction, _ value: Bool) {
        guard action.canHide else {
            return
        }
        var hidden = contextMenuHiddenActions
        if value {
            hidden.remove(action.rawValue)
        } else {
            hidden.insert(action.rawValue)
        }
        contextMenuHiddenActions = hidden
    }
}
