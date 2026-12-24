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

    /// Stores the actions as the settings arrange them: the ones in the menu itself, then the ones in its telepath row's
    /// list, each in order. An action in neither (the settings leave out the shot while it is off) stays after the action
    /// it followed. Announced once, as one change.
    public static func setContextMenuArrangement(menu: [TelepathContextMenuAction], list: [TelepathContextMenuAction]) {
        var hidden = contextMenuHiddenActions
        for action in menu {
            hidden.remove(action.rawValue)
        }
        for action in list {
            hidden.insert(action.rawValue)
        }
        hidden = TelepathContextMenuAction.hidden(hidden)
        let hiddenNames = TelepathContextMenuAction.allCases.map(\.rawValue).filter { hidden.contains($0) }
        var arranged = menu + list
        var previous: TelepathContextMenuAction?
        for action in TelepathContextMenuAction.ordered(contextMenuOrder) where action.canMove {
            if !arranged.contains(action) {
                let index = previous.flatMap { arranged.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                arranged.insert(action, at: index)
            }
            previous = action
        }
        let order = TelepathContextMenuAction.storedOrder(arranged.map(\.rawValue))
        setStrings(["contextMenuHiddenActions": hiddenNames.joined(separator: ","), "contextMenuOrder": order.joined(separator: ",")])
    }
}
