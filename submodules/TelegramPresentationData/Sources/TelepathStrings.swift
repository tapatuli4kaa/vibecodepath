import Foundation
import TelegramCore

/// Telepath's own interface text.
///
/// Telegram ships only English strings in the bundle and downloads every other language from its server, which knows
/// nothing of Telepath. So Telepath keeps its text here: Russian when the interface language is Russian, English
/// otherwise.
public struct TelepathStrings {
    public let isRussian: Bool

    public init(_ strings: PresentationStrings) {
        switch TelepathFlags.menuLanguage {
        case .automatic:
            self.isRussian = strings.baseLanguageCode.lowercased().hasPrefix("ru")
        case .english:
            self.isRussian = false
        case .russian:
            self.isRussian = true
        }
    }

    /// Also used by extensions of this type in other files.
    func text(_ en: String, _ ru: String) -> String {
        let value = self.isRussian ? ru : en
        return TelepathFlags.lowercaseInterface ? value.lowercased() : value
    }

    // MARK: - Client settings

    public var settingsTitle: String { return "telepath" }
    public var settingsProfilesHeader: String { return self.text("PROFILES", "ПРОФИЛИ") }
    public var settingsShowIds: String { return self.text("Show IDs", "Показывать ID") }
    public var settingsShowIdsInfo: String { return self.text("The ID of users, bots, groups and channels is shown in their profile.", "ID пользователей, ботов, групп и каналов показывается в их профиле.") }
    public var settingsMessagesHeader: String { return self.text("MESSAGES", "СООБЩЕНИЯ") }
    public var settingsMessageSeconds: String { return self.text("Seconds in Message Time", "Секунды во времени сообщений") }
    public var settingsForwardDates: String { return self.text("Original Date of Forwards", "Дата оригинала у пересланных") }
    public var settingsForwardDatesInfo: String { return self.text("The menu of a forwarded message shows when its original was written.", "В меню пересланного сообщения показывается, когда был написан оригинал.") }
    public var settingsGroupsHeader: String { return self.text("GROUPS AND CHANNELS", "ГРУППЫ И КАНАЛЫ") }
    public var settingsJoinDates: String { return self.text("Member Join Dates", "Дата вступления участников") }
    // Telepath: the join dates are shown in profiles only.
    public var settingsJoinDatesInfo: String { return self.text("The profile of a group or channel shows when you joined it; a member's profile opened from a group or channel shows when they joined.", "В профиле группы или канала показывается, когда вы вступили или подписались, а в профиле участника, открытом из группы или канала, — когда вступил он.") }

    public func settingsVersion(_ version: String, _ build: String) -> String {
        return "telepath \(version) (\(build))"
    }

    // MARK: - Words where telegram names itself

    public var unsupportedMessageText: String { return self.text("Update telepath to view this message", "Обновите telepath, чтобы посмотреть это сообщение") }

    // MARK: - App icons

    public var appIconBlue: String { return self.text("Blue", "Голубая") }
    public var appIconGreen: String { return self.text("Green", "Зелёная") }
    public var appIconPurple: String { return self.text("Purple", "Фиолетовая") }

    // MARK: - Settings sections

    public var settingsFunctionsHeader: String { return self.text("FEATURES", "ФУНКЦИИ") }
    public var settingsAboutHeader: String { return self.text("ABOUT", "О ПРИЛОЖЕНИИ") }
    public var settingsAccounts: String { return self.text("Accounts", "Аккаунты") }
    public var settingsMessages: String { return self.text("Messages", "Сообщения") }
    public var settingsAppearance: String { return self.text("Appearance", "Оформление") }

    // MARK: - Appearance

    public var appearanceTabsHeader: String { return self.text("TABS", "ВКЛАДКИ") }
    public var appearanceShowContactsTab: String { return self.text("Show Contacts Tab", "Показывать вкладку контактов") }
    public var appearanceShowCallsTab: String { return self.text("Show Calls Tab", "Показывать вкладку звонков") }
    public var appearanceShowNewsTab: String { return self.text("Show News Tab", "Показывать вкладку новостей") }
    public var appearanceShowTabNames: String { return self.text("Show Tab Names", "Показывать названия вкладок") }
    public var appearanceWideTabBar: String { return self.text("Wide Tab Bar", "Широкая панель вкладок") }
    public var appearanceFoldersHeader: String { return self.text("CHAT FOLDERS", "ПАПКИ ЧАТОВ") }
    public var appearanceFoldersAtBottom: String { return self.text("Folders at Bottom", "Папки снизу") }
    public var appearanceHideAllChats: String { return self.text("Hide “All Chats”", "Скрыть «Все чаты»") }
    public var appearanceSmallerSpacing: String { return self.text("Smaller Spacing", "Уменьшенные отступы") }
    public var appearanceAllChatsTitle: String { return self.text("“All Chats” Title", "Название «Все чаты»") }
    public var appearanceAllChatsTitleDefault: String { return self.text("Default", "По умолчанию") }
    public var appearanceAllChatsTitleShort: String { return self.text("All", "Все") }
    public var appearanceAllChatsTitleLong: String { return self.text("All Chats", "Все чаты") }
    public var appearanceOpenLastFolder: String { return self.text("Open Last Folder", "Открывать последнюю папку") }
    public var appearanceFolderBadge: String { return self.text("Notifications Badge", "Бейдж уведомлений") }
    public var appearanceReactionsHeader: String { return self.text("REACTIONS", "РЕАКЦИИ") }
    public var appearanceHideReactions: String { return self.text("Hide Reactions", "Скрыть реакции") }
    public var appearanceDoubleTapReactions: String { return self.text("Double-Tap Reaction", "Реакция по двойному нажатию") }
    public var appearanceTripleTapReactions: String { return self.text("Triple-Tap Reaction", "Реакция по тройному нажатию") }
    public var appearanceTripleTapReaction: String { return self.text("Reaction for Triple Tap", "Реакция для тройного нажатия") }
    public var appearanceHideSuggestedReactions: String { return self.text("Hide Suggested", "Скрыть предложенные") }
    public var appearanceServerSuggestedReactions: String { return self.text("Telegram's Suggestions", "Подсказки Telegram") }
    public var appearanceQuickReactionsInfo: String { return self.text("Tap to replace, hold to reorder.", "Нажмите, чтобы заменить, удерживайте, чтобы переставить.") }
    public var appearanceQuickReactionsPreviewText: String { return self.text("Hello from telepath", "Привет из telepath") }
    public var appearancePreview: String { return self.text("Preview", "Предпросмотр") }
    public var appearancePreviewFolderPrivate: String { return self.text("PM", "ЛС") }
    public var appearancePreviewFolderChannels: String { return self.text("Channels", "Каналы") }
    public var appearancePreviewFolderFriends: String { return self.text("Friends", "Друзья") }
    public var appearancePreviewFolderNews: String { return self.text("News", "Новости") }
    public var appearanceGalleryHeader: String { return self.text("GALLERY", "ГАЛЕРЕЯ") }
    public var appearanceGalleryCamera: String { return self.text("Camera in Gallery", "Камера в галерее") }
    public var appearanceGalleryCameraPreview: String { return self.text("Camera Preview in Gallery", "Превью камеры в галерее") }
    public var appearanceAdsHeader: String { return self.text("ADS", "РЕКЛАМА") }
    public var appearanceDisableAds: String { return self.text("Disable Ads", "Отключить рекламу") }
    public var appearanceDisableProxySponsor: String { return self.text("Disable Proxy Sponsor", "Отключить спонсора прокси") }
    public var appearanceNamesHeader: String { return self.text("NAMES", "ИМЕНА") }
    public var appearanceBadgesHeader: String { return self.text("BADGES", "БЕЙДЖИ") }
    public var appearanceShowBadges: String { return self.text("Show Badges", "Показывать бейджи") }
    public var appearanceBadgeParticles: String { return self.text("Badge Particles", "Партиклы у бейджей") }
    public var appearanceFixInvisibleName: String { return self.text("Fix Invisible Names", "Исправлять невидимое имя") }
    public var appearanceOtherHeader: String { return self.text("OTHER", "ДРУГОЕ") }
    public var appearanceChatSnowfall: String { return self.text("Snow in Chats", "Снег в чатах") }
    public var appearanceStickersAndEmoji: String { return self.text("Stickers, Emoji & Keyboard", "Стикеры, эмодзи и клавиатура") }
    public var appearanceChatsAndChannels: String { return self.text("Chats & Channels", "Чаты и каналы") }
    public var settingsProfiles: String { return self.text("Settings Profiles", "Профили настроек") }
    public var settingsProfilesInfo: String { return self.text("Save telepath's settings as a named profile, switch between profiles in one tap, and share them by link.", "Сохраняйте настройки telepath в виде профилей, переключайтесь между ними одним касанием и делитесь ими по ссылке.") }
    public var settingsDebugHeader: String { return self.text("DEBUG", "ОТЛАДКА") }
    public var settingsCrashLogs: String { return self.text("Crash Logs", "Журналы сбоев") }
    public var settingsReloadBadges: String { return self.text("Reset Badge Cache and Reload", "Сбросить кэш бейджей и обновить") }
    public var settingsReloadBadgesDone: String { return self.text("Badge cache cleared, reloading badges", "Кэш бейджей сброшен, бейджи обновляются") }

    // MARK: - Settings

    public var settingsSettings: String { return self.text("Settings", "Настройки") }
    public var settingsLanguageHeader: String { return self.text("LANGUAGE", "ЯЗЫК") }
    public var settingsMenuLanguage: String { return self.text("Menu Language", "Язык меню") }
    public var settingsMenuLanguageAutomatic: String { return self.text("As the App", "Как в приложении") }
    public var settingsLowercaseInterface: String { return self.text("Lowercase Mode", "Режим строчных букв") }
    public var settingsLowercaseInterfaceInfo: String { return self.text("All text of the interface in lowercase letters. Applies after the app restarts.", "Весь текст интерфейса строчными буквами. Применяется после перезапуска приложения.") }
    public var settingsShowTouches: String { return self.text("Show Touches", "Показывать касания") }
    public var settingsShowTouchesInfo: String { return self.text("Circles where you touch the screen, for screen recordings.", "Кружки там, где вы касаетесь экрана, — для записи экрана.") }

    // MARK: - Profiles, member lists, messages

    public var peerIdLabel: String { return "ID" }

    public func joined(_ date: String) -> String {
        return self.text("joined \(date)", "вступил(а) \(date)")
    }

    // Telepath: a channel's subscriber list says "subscribed" where a group's member list says "joined".
    public func subscribed(_ date: String) -> String {
        return self.text("subscribed \(date)", "подписался(-ась) \(date)")
    }

    // Telepath: the profile row with the date this account joined the group or channel.
    public func joinedDateLabel(isChannel: Bool) -> String {
        return isChannel ? self.text("Subscribed", "Дата подписки") : self.text("Joined date", "Дата вступления")
    }

    // Telepath: the profile row with the date a member joined the group or channel the profile was opened from.
    public func memberJoinedLabel(_ chatTitle: String, isChannel: Bool) -> String {
        if isChannel {
            return self.text("Subscribed to «\(chatTitle)»", "Подписался(-ась) на «\(chatTitle)»")
        }
        return self.text("Joined «\(chatTitle)»", "Вступил(а) в «\(chatTitle)»")
    }

    public func forwardedWrittenToday(_ time: String) -> String {
        return self.text("written today at \(time)", "написано сегодня в \(time)")
    }

    public func forwardedWrittenYesterday(_ time: String) -> String {
        return self.text("written yesterday at \(time)", "написано вчера в \(time)")
    }

    public func forwardedWrittenDate(_ date: String) -> String {
        return self.text("written \(date)", "написано \(date)")
    }

    // MARK: - Theme editor

    public var themeEditorOpen: String { return self.text("Advanced Theme Editor", "Расширенный редактор темы") }
    public var themeEditorTitle: String { return self.text("Theme Editor", "Редактор темы") }
    public var themeEditorSearchPlaceholder: String { return self.text("Search: “background”, “bubble”, “007aff”…", "Поиск: «фон», «пузырь», «bubble», «007aff»…") }
    public var themeEditorNothingFound: String { return self.text("Nothing found", "Ничего не найдено") }
    public var themeEditorIntro: String { return self.text("Every color of the app, grouped by screen. Changes show in the preview above at once. Under each color is its key, as in a .tgios-theme file.", "Все цвета приложения разложены по разделам ниже. Изменения сразу видны в превью сверху. Под каждым цветом указан его ключ — такой же, как в файле .tgios-theme.") }
    public var themeEditorSectionsHeader: String { return self.text("SECTIONS", "РАЗДЕЛЫ") }
    public var themeEditorGeneralHeader: String { return self.text("GENERAL", "ОБЩЕЕ") }
    public var themeEditorDarkSystem: String { return self.text("Dark Theme (for system elements)", "Тёмная тема (для системных элементов)") }
    public var themeEditorChangesHeader: String { return self.text("CHANGES", "ИЗМЕНЕНИЯ") }
    public var themeEditorUndo: String { return self.text("Undo Last Change", "Отменить последнее изменение") }
    public var themeEditorReset: String { return self.text("Reset All Changes", "Сбросить все изменения") }
    public var themeEditorResetTitle: String { return self.text("Reset Changes?", "Сбросить изменения?") }
    public var themeEditorResetText: String { return self.text("All colors will return to what they were when the editor was opened.", "Все цвета вернутся к тем, что были при открытии редактора.") }
    public var themeEditorResetAction: String { return self.text("Reset", "Сбросить") }
    public var themeEditorFileHeader: String { return self.text("THEME FILE", "ФАЙЛ ТЕМЫ") }
    public var themeEditorImport: String { return self.text("Import .tgios-theme", "Импортировать .tgios-theme") }
    public var themeEditorExport: String { return self.text("Export File…", "Экспортировать файл…") }
    public var themeEditorSendToSaved: String { return self.text("Send File to Saved Messages", "Отправить файл в «Избранное»") }
    public var themeEditorSentToSaved: String { return self.text("The theme file was sent to Saved Messages.", "Файл темы отправлен в «Избранное».") }
    public var themeEditorPaletteHeader: String { return self.text("PALETTE: REPLACE A COLOR EVERYWHERE", "ПАЛИТРА: ЗАМЕНИТЬ ЦВЕТ ВЕЗДЕ") }
    public var themeEditorPaletteInfo: String { return self.text("Tap a color to replace it everywhere in the theme at once, for example to swap the accent blue for your own.", "Нажмите на цвет, чтобы заменить его во всех местах темы сразу — например, поменять акцентный синий на свой.") }
    public var themeEditorColorRejected: String { return self.text("This color can't be applied.", "Этот цвет нельзя применить.") }
    public var themeEditorImportFailed: String { return self.text("Couldn't read the theme file. It must be a .tgios-theme file from Telegram for iOS.", "Не удалось прочитать файл темы. Нужен файл .tgios-theme из Telegram для iOS.") }
    public var themeEditorExportFailed: String { return self.text("Couldn't save the theme file.", "Не удалось сохранить файл темы.") }
    public var themeEditorPreviewReplyText: String { return self.text("How do you like the new theme?", "Как тебе новая тема?") }
    public var themeEditorPreviewIncoming: String { return self.text("Every color here can be changed 🎨", "Каждый цвет здесь можно поменять 🎨") }
    public var themeEditorPreviewOutgoing: String { return self.text("Looks great!", "Выглядит отлично!") }

    public func themeEditorPaletteUsage(_ count: Int) -> String {
        return self.text("used: \(count)", "используется: \(count)")
    }

    public func themeEditorChoice(_ value: String) -> String {
        switch value.lowercased() {
        case "black":
            return self.text("dark text", "тёмный текст")
        case "white":
            return self.text("light text", "светлый текст")
        case "light":
            return self.text("light", "светлая")
        case "dark":
            return self.text("dark", "тёмная")
        default:
            return value
        }
    }
}
