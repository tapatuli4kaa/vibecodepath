import Foundation

// Telepath: the text of Settings ▸ telepath ▸ Appearance ▸ Chats & Channels.
extension TelepathStrings {
    public var chatsTitle: String { return self.text("Chats & Channels", "Чаты и каналы") }
    public var chatsChatListHeader: String { return self.text("CHAT LIST", "СПИСОК ЧАТОВ") }
    public var chatsSwipeOptions: String { return self.text("Chat List Swipe Options", "Действия по свайпу в списке чатов") }
    public var chatsSwipeToDelete: String { return self.text("Swipe to Delete Chat", "Удалять чат свайпом") }
    public var chatsCompactChatList: String { return self.text("Compact Chat List", "Компактный список чатов") }
    public var chatsUnlimitedPinnedChats: String { return self.text("Unlimited Pinned Chats", "Безлимитное закрепление чатов") }
    public var chatsUnlimitedPinnedChatsInfo: String { return self.text("Chats pinned beyond Telegram's limit stay pinned on this device only and are lost when you log out.", "Чаты, закреплённые сверх лимита Telegram, закреплены только на этом устройстве и пропадут после выхода из аккаунта.") }
    public var chatsChannelsHeader: String { return self.text("CHANNELS", "КАНАЛЫ") }
    public var chatsDisableWelcomeMessage: String { return self.text("Disable Welcome Message", "Скрыть приветствие канала") }
    public var chatsDisableJoinMessage: String { return self.text("Disable Join Message", "Скрыть «Вы подписались»") }
    public var chatsDisableSimilarChannels: String { return self.text("Disable Similar Channels", "Скрыть похожие каналы") }
    public var chatsPullToNextHeader: String { return self.text("PULL TO NEXT", "ПЕРЕХОД ПОТЯГИВАНИЕМ") }
    public var chatsPullToNextChannel: String { return self.text("Pull to Next Unread Channel", "К следующему непрочитанному каналу") }
    public var chatsPullToNextTopic: String { return self.text("Pull to Next Topic", "К следующей теме") }
    public var chatsDisableCustomBackground: String { return self.text("Disable Custom Background", "Отключить кастомные фоны") }
    public var chatsAvatarOnlineIndicator: String { return self.text("Online Indicator on Avatars", "Индикатор онлайна на аватарках") }
}
