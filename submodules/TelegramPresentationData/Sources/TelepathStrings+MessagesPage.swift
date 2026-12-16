import Foundation

// Telepath: the words of settings ▸ telepath ▸ messages that the page itself owns: its section headers and the footers
// that cover several rows. the rows' own titles live with the packages that ported them.
extension TelepathStrings {
    public var messagesPageRecordingHeader: String { return self.text("ROUND VIDEOS & VOICE MESSAGES", "КРУЖКИ И ГОЛОСОВЫЕ") }
    public var messagesPageContextMenuHeader: String { return self.text("CONTEXT MENU", "КОНТЕКСТНОЕ МЕНЮ") }
    public var messagesPageOtherHeader: String { return self.text("OTHER", "ДРУГОЕ") }
    public var messagesPageForwardsInfo: String { return self.text("The menu of a forwarded message shows when its original was written. Channel posts show how many times they were forwarded, and views are counted in full (12 345 rather than 12K).", "В меню пересланного сообщения показывается, когда был написан оригинал. Посты каналов показывают, сколько раз их переслали, а просмотры считаются полностью (12 345 вместо 12K).") }
    public var messagesPageSendingInfo: String { return self.text("Post as channel: the channel you last posted as is chosen in every chat that allows it. Hide link previews: messages are sent without them, and chats do not show them. Disable widgets: message widgets are not run.", "Писать от канала: канал, от имени которого вы писали в последний раз, выбирается во всех чатах, где это можно. Скрывать превью ссылок: сообщения отправляются без них, а в чатах они не показываются. Отключить виджеты: виджеты в сообщениях не запускаются.") }
}
