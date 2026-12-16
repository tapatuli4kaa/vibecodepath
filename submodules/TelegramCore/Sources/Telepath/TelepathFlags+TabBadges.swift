import Foundation

// telepath: settings ▸ telepath ▸ appearance ▸ tabs ▸ notification badge: which tabs of the root tab bar draw their
// badge (the chats tab's unread count, the settings tab's warnings). both by default.
extension TelepathFlags {
    /// the chats tab shows its unread badge.
    public static var tabBarBadgeChats: Bool {
        get { return bool("tabBarBadgeChats", true) }
        set { setBool("tabBarBadgeChats", newValue) }
    }

    /// the settings tab shows its badge.
    public static var tabBarBadgeSettings: Bool {
        get { return bool("tabBarBadgeSettings", true) }
        set { setBool("tabBarBadgeSettings", newValue) }
    }
}
