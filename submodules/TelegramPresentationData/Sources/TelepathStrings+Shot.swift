import Foundation
import TelegramCore

// Telepath: the text of the shot (a picture of messages), its settings page, and the small message options that live
// in the chat's bubbles.
extension TelepathStrings {
    // MARK: - Shot

    public var shotTitle: String { return self.text("Shot", "Снимок") }
    public var shotMenuAction: String { return self.text("Shot", "Снимок") }
    public var shotEnabled: String { return self.text("Shot", "Снимок") }
    public var shotEnabledInfo: String { return self.text("Turns messages into a picture: long-press a message, or select several, and choose Shot.", "Превращает сообщения в картинку: зажмите сообщение или выделите несколько и выберите «Снимок».") }
    public var shotOn: String { return self.text("On", "Вкл.") }
    public var shotOff: String { return self.text("Off", "Выкл.") }

    public var shotLookHeader: String { return self.text("LOOK", "ВИД") }
    public var shotShowHeader: String { return self.text("SHOW", "ПОКАЗЫВАТЬ") }
    public var shotShowInfo: String { return self.text("What a shot shows of each message.", "Что снимок показывает в каждом сообщении.") }
    public var shotQuickAccess: String { return self.text("In the Shot Sheet", "В окне снимка") }
    public var shotQuickAccessInfo: String { return self.text("The switches the shot sheet offers under its preview. The message size is always there.", "Переключатели, которые окно снимка показывает под превью. Размер сообщений есть всегда.") }
    public var shotQuickAccessHeader: String { return self.text("SWITCHES IN THE SHEET", "ПЕРЕКЛЮЧАТЕЛИ В ОКНЕ") }

    public var shotPreview: String { return self.text("Preview", "Превью") }
    public var shotPreviewInfo: String { return self.text("Swipe a message left to remove it from the shot. Select text to hide it.", "Смахните сообщение влево, чтобы убрать его из снимка. Выделите текст, чтобы скрыть его.") }
    public var shotPreferences: String { return self.text("Preferences", "Настройки") }
    public var shotAllSettings: String { return self.text("All Shot Settings", "Все настройки снимка") }
    public var shotShare: String { return self.text("Share", "Поделиться") }
    public var shotSaveToPhotos: String { return self.text("Save to Photos", "Сохранить в фото") }
    public var shotSendToChat: String { return self.text("Send to Chat", "Отправить в чат") }
    public var shotHideText: String { return self.text("Hide in Shot", "Скрыть в снимке") }
    public var shotShowText: String { return self.text("Show in Shot", "Показать в снимке") }

    public var shotThemeDefault: String { return self.text("Default", "Как в приложении") }
    public var shotSizeSmall: String { return self.text("Small", "Маленький") }
    public var shotSizeAsInChat: String { return self.text("As in Chat", "Как в чате") }
    public var shotSizeLarge: String { return self.text("Large", "Крупный") }

    public var shotTimeSheetText: String { return self.text("What the time looks like on a shot. Seconds are shown when they are turned on for message bubbles in the client settings.", "Как выглядит время на снимке. Секунды показываются, если они включены для сообщений в настройках клиента.") }
    public var shotTimeHidden: String { return self.text("Don't Show", "Не показывать") }
    public var shotTimeOnly: String { return self.text("Time", "Время") }
    public var shotTimeWithDate: String { return self.text("Date and Time", "Дата и время") }

    public func shotTimeValue(_ settings: TelepathShotSettings) -> String {
        if !settings.showTime {
            return self.shotOff
        }
        return settings.showDate ? self.shotTimeWithDate : self.shotTimeOnly
    }

    public func shotMessageSizeTitle(_ value: Int32) -> String {
        switch TelepathShotSettings.clampedMessageSize(value) {
        case 1:
            return self.shotSizeSmall
        case 3:
            return self.shotSizeLarge
        default:
            return self.shotSizeAsInChat
        }
    }

    public func shotOptionTitle(_ option: TelepathShotSettings.Option) -> String {
        switch option {
        case .theme:
            return self.text("Theme", "Тема")
        case .background:
            return self.text("Show Background", "Показывать фон")
        case .frame:
            return self.text("Golden Frame", "Золотая рамка")
        case .quality:
            return self.text("Message Size", "Размер сообщений")
        case .incoming:
            return self.text("Own Messages as Incoming", "Свои сообщения как входящие")
        case .names:
            return self.text("Names and Badges", "Имена и значки")
        case .userpics:
            return self.text("Userpics", "Аватарки")
        case .replies:
            return self.text("Replies and Quotes", "Ответы и цитаты")
        case .forwards:
            return self.text("Forwarded From", "«Переслано от»")
        case .via:
            return self.text("Via @bot", "Через @бота")
        case .linkPreviews:
            return self.text("Link Previews", "Превью ссылок")
        case .spoilers:
            return self.text("Spoilers", "Спойлеры")
        case .buttons:
            return self.text("Inline Buttons", "Инлайн-кнопки")
        case .reactions:
            return self.text("Reactions", "Реакции")
        case .comments:
            return self.text("Comments", "Комментарии")
        case .views:
            return self.text("Views", "Просмотры")
        case .time:
            return self.text("Time", "Время")
        case .readMarks:
            return self.text("Read Marks", "Отметки о прочтении")
        }
    }

    // MARK: - Message options

    public var messagesOpenMenuOnTap: String { return self.text("Open Menu on Tap", "Меню по нажатию") }
    public var messagesOpenMenuOnTapInfo: String { return self.text("A tap on a message opens its menu. Links, media, buttons and replies still open on a tap.", "Нажатие на сообщение открывает его меню. Ссылки, медиа, кнопки и ответы по-прежнему открываются нажатием.") }
    public var messagesDoubleTapToEdit: String { return self.text("Double-Tap to Edit Messages", "Двойное нажатие — редактирование") }
    public var messagesDoubleTapToEditInfo: String { return self.text("A double tap on your own message starts editing it instead of reacting.", "Двойное нажатие на своё сообщение открывает редактирование вместо реакции.") }
    public var messagesHidePreviewLinks: String { return self.text("Hide Link Previews", "Скрывать превью ссылок") }
    public var messagesHidePreviewLinksInfo: String { return self.text("Messages are sent without link previews, and link previews in chats are not shown.", "Сообщения отправляются без превью ссылок, а превью ссылок в чатах не показываются.") }
    public var messagesForwardCounts: String { return self.text("Forward Counts", "Число пересылок") }
    public var messagesExactViewCounts: String { return self.text("Exact View Counts", "Точное число просмотров") }
    public var messagesCountsInfo: String { return self.text("Channel posts show how many times they were forwarded, and views are counted in full (12 345 rather than 12K).", "Посты каналов показывают, сколько раз их переслали, а просмотры считаются полностью (12 345 вместо 12K).") }
    public var messagesDisableWidgets: String { return self.text("Disable Widgets", "Отключить виджеты") }
    public var messagesDisableWidgetsInfo: String { return self.text("Message widgets are not run; their messages show plain text.", "Виджеты в сообщениях не запускаются; такие сообщения показывают обычный текст.") }
    public var messagesRememberSendAs: String { return self.text("Post as Channel by Default", "Писать от канала по умолчанию") }
    public var messagesRememberSendAsInfo: String { return self.text("The channel you last posted as in a chat is chosen in every chat that allows posting as it.", "Канал, от имени которого вы писали в последний раз, выбирается во всех чатах, где можно писать от него.") }
}
