import Foundation

// telepath: the words of telepath ▸ messages' hide notifications, spoilers, disguised links and read actions, and of
// what those options add to menus and prompts.
extension TelepathStrings {
    // MARK: - hide notifications

    public var hideNotifications: String { return self.text("Hide Notifications", "Скрыть уведомления") }
    public var hideNotificationsReactions: String { return self.text("Reactions", "Реакции") }
    public var hideNotificationsMentions: String { return self.text("Mentions", "Упоминания") }
    public var hideNotificationsMoney: String { return self.text("Money", "Деньги") }
    public var hideNotificationsInfo: String { return self.text("Reactions and mentions lose their badges in the chat list and their buttons in chats. Received TON shows no notification, in the app or as a push.", "У реакций и упоминаний пропадают значки в списке чатов и кнопки в чатах. О полученных TON не приходит уведомлений — ни в приложении, ни пушем.") }

    // MARK: - spoilers

    public var spoilersHeader: String { return self.text("SPOILERS", "СПОЙЛЕРЫ") }
    public var disableTextSpoilers: String { return self.text("Disable Spoilers for Text", "Отключить спойлеры в тексте") }
    public var disableMediaSpoilers: String { return self.text("Disable Spoilers for Media", "Отключить спойлеры на медиа") }
    public var disableSpoilersInfo: String { return self.text("Hidden text and media show at once: in chats, the chat list, replies, shared media and notifications. Login codes from Telegram stay hidden.", "Скрытый текст и медиа видны сразу: в чатах, списке чатов, ответах, общих медиа и уведомлениях. Коды входа от Telegram остаются скрытыми.") }

    // MARK: - disguised links

    public var warnMisleadingLinks: String { return self.text("Warn About Disguised Links", "Предупреждать о подменённых ссылках") }
    public var warnMisleadingLinksInfo: String { return self.text("A link whose text shows one address but opens another is shown in red, and opening it shows where it really goes. Nothing is sent anywhere to check.", "Ссылка, текст которой показывает один адрес, а открывает другой, выделяется красным, а при открытии видно, куда она ведёт на самом деле. Для проверки ничего никуда не отправляется.") }
    public var misleadingLinkTitle: String { return self.text("This Link Leads Elsewhere", "Ссылка ведёт в другое место") }

    /// "The link says example.org, but it opens:".
    public func misleadingLinkText(_ linkText: String) -> String {
        return self.text("The link says", "В ссылке написано") + " \(linkText)" + self.text(", but it opens:", ", но она открывает:")
    }

    // MARK: - read actions

    public var readActions: String { return self.text("Read Actions", "Действия прочтения") }
    public var readActionsChatListHeader: String { return self.text("CHAT LIST", "СПИСОК ЧАТОВ") }
    public var readActionsMentions: String { return self.text("Read Mentions", "Прочитать упоминания") }
    public var readActionsReactions: String { return self.text("Read Reactions", "Прочитать реакции") }
    public var readActionsChatInfo: String { return self.text("In a chat's long-press menu while it has unread mentions or reactions. Only that badge is cleared; the chat stays unread.", "В меню чата по долгому нажатию, когда в нём есть непрочитанные упоминания или реакции. Убирается только этот значок, сам чат остаётся непрочитанным.") }
    public var readActionsAllChats: String { return self.text("Read All Chats", "Прочитать все чаты") }
    public var readActionsAllChatsInfo: String { return self.text("In the long-press menus of the All Chats tab and of the Chats tab while something outside the archive is unread.", "В меню вкладки «Все чаты» и вкладки «Чаты» по долгому нажатию, когда вне архива есть непрочитанное.") }

    /// the menu items.
    public var readActionsReadMentions: String { return self.text("Read Mentions", "Прочитать упоминания") }
    public var readActionsReadReactions: String { return self.text("Read Reactions", "Прочитать реакции") }
    public var readActionsReadAllChats: String { return self.text("Read All Chats", "Прочитать все чаты") }
}
