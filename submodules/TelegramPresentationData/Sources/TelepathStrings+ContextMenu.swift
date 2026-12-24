import Foundation
import TelegramCore

// Telepath: settings ▸ telepath ▸ messages ▸ context menu, the message menu's telepath row and the actions telepath adds
// to the menu.
extension TelepathStrings {
    // MARK: - Settings

    public var contextMenuSettings: String { return self.text("Context Menu", "Контекстное меню") }
    public var contextMenuInMenuHeader: String { return self.text("IN THE CONTEXT MENU", "В САМОМ КОНТЕКСТНОМ МЕНЮ") }
    /// The divider between the menu's own actions and the ones its telepath row opens.
    public var contextMenuInListHeader: String { return self.text("UNDER THE TELEPATH BUTTON", "ПОД КНОПКОЙ TELEPATH") }
    public var contextMenuActionsInfo: String { return self.text("Tap Edit to drag actions and change their order. The ones telepath adds can also be moved across the divider: then they open from the menu's telepath button. Telegram's own actions always stay in the menu.", "Нажмите «Изм.», чтобы перетаскивать действия и менять их порядок. Действия, которые добавляет telepath, можно ещё переносить через разделитель: тогда они открываются кнопкой telepath в контекстном меню. Действия самого Telegram всегда остаются в меню.") }

    // MARK: - The menu's telepath row

    /// The title of the row that opens the hidden actions; the client's name, always lowercase.
    public var contextMenuTelepathRow: String { return "telepath" }

    // MARK: - Actions telepath adds

    public var contextMenuHideSenderName: String { return self.text("Hide Sender Name", "Скрыть отправителя") }
    public var contextMenuSaveToCloud: String { return self.text("Save to Cloud", "Сохранить в облако") }
    public var contextMenuSelectFromUser: String { return self.text("Select from User", "Выбрать от пользователя") }
    public var contextMenuShot: String { return self.text("Shot", "Снимок") }
    public var contextMenuRenameFile: String { return self.text("Rename File", "Переименовать файл") }

    // MARK: - Rename file

    public var renameFileTitle: String { return self.text("Rename File", "Переименовать файл") }
    public var renameFilePlaceholder: String { return self.text("File Name", "Имя файла") }
    public var renameFileAlreadySent: String { return self.text("The file has already been sent. Rename it from the message menu.", "Файл уже отправлен. Переименуйте его из меню сообщения.") }
    public var renameFileDownloadFirst: String { return self.text("Download the file first.", "Сначала скачайте файл.") }

    // MARK: - Action names in settings

    public func contextMenuActionTitle(_ action: TelepathContextMenuAction, strings: PresentationStrings) -> String {
        switch action {
        case .viewInChat:
            return strings.SharedMedia_ViewInChat
        case .addToFavorites:
            return strings.Stickers_AddToFavorites
        case .shareCallStats:
            return strings.Call_ShareStats
        case .rateCall:
            return strings.Call_RateCall
        case .saveTelegramTone:
            return strings.Chat_SaveForNotifications
        case .increaseSpeed:
            return strings.Conversation_IncreaseSpeed
        case .sendGift:
            return self.text("Send a Gift", "Отправить подарок")
        case .reply:
            return strings.Conversation_ContextMenuReply
        case .sendNow:
            return strings.ScheduledMessages_SendNow
        case .editTime:
            return strings.ScheduledMessages_EditTime
        case .copyStickerId:
            return self.copyStickerId
        case .shot:
            return self.contextMenuShot
        case .copy:
            return strings.Conversation_ContextMenuCopy
        case .translate:
            return strings.Conversation_ContextMenuTranslate
        case .speak:
            return strings.Conversation_ContextMenuSpeak
        case .saveMedia:
            return self.text("Save Photo or Video", "Сохранить фото или видео")
        case .saveToFiles:
            return strings.Conversation_SaveToFiles
        case .sendLogs:
            return self.text("Send Logs", "Отправить логи")
        case .messageReplies:
            return strings.Conversation_ContextViewThread
        case .edit:
            return strings.Conversation_MessageDialogEdit
        case .renameFile:
            return self.contextMenuRenameFile
        case .editPrice:
            return strings.Chat_ContextMenu_SuggestedPost_EditPrice
        case .suggestPost:
            return strings.Chat_ContextMenu_SuggestedPost_Create
        case .unvote:
            return strings.Conversation_UnvotePoll
        case .addTask:
            return strings.Chat_Todo_ContextMenu_AddTask
        case .pin:
            return strings.Conversation_Pin
        case .stopPoll:
            return strings.Conversation_StopPoll
        case .copyLink:
            return strings.Conversation_ContextMenuCopyLink
        case .saveGif:
            return strings.Conversation_SaveGif
        case .editSticker:
            return strings.Stickers_EditSticker
        case .viewStickerSet:
            return strings.StickerPack_ViewPack
        case .forward:
            return strings.Conversation_ContextMenuForward
        case .hideForwardName:
            return self.contextMenuHideSenderName
        case .saveToCloud:
            return self.contextMenuSaveToCloud
        case .telepath:
            return self.contextMenuTelepathRow
        case .selectFromUser:
            return self.contextMenuSelectFromUser
        case .report:
            return strings.Conversation_ContextMenuReport
        case .restrict:
            return strings.Conversation_ContextMenuBan
        case .statistics:
            return strings.Conversation_ContextViewStats
        case .pollStats:
            return strings.Conversation_ViewPollStats
        case .factCheck:
            return strings.Conversation_ContextMenuAddFactCheck
        case .viewInChannel:
            return strings.Conversation_ViewInChannel
        case .delete:
            return strings.Conversation_ContextMenuDelete
        case .select:
            return strings.Conversation_ContextMenuSelect
        }
    }
}
