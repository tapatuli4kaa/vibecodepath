import Foundation

// Telepath: the options picked from a menu in telepath's settings, and appearance ▸ tabs ▸ notification badge.
extension TelepathStrings {
    public var appearanceTabBarBadge: String { return self.text("Notification Badge", "Бейдж уведомлений") }
    public var appearanceTabBarBadgeDisableAll: String { return self.text("Disable All", "Отключить все") }
    public var appearanceTabBarBadgeChats: String { return self.text("Chats", "Чаты") }
    public var appearanceTabBarBadgeSettings: String { return self.text("Settings", "Настройки") }
    /// the message of the quick reactions preview.
    public var appearanceQuickReactionsPreviewMessage: String { return self.text("meow meow", "meow meow") }
}
