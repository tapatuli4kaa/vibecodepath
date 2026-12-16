import Foundation

// telepath: settings ▸ telepath ▸ accounts, and what its options put in profiles.
extension TelepathStrings {
    // MARK: - Accounts page

    public var accountsHeader: String { return self.text("ACCOUNTS", "АККАУНТЫ") }
    public var accountsUnlimited: String { return self.text("Unlimited Accounts", "Без лимита аккаунтов") }
    public var accountsUnlimitedInfo: String { return self.text("Accounts can be added past Telegram's limit of three (four with Telegram Premium).", "Можно добавить больше аккаунтов, чем позволяет Telegram (три, с Telegram Premium — четыре).") }
    public var accountsNotifications: String { return self.text("Notifications", "Уведомления") }
    public var accountsNotificationsHeader: String { return self.text("ACCOUNTS", "АККАУНТЫ") }
    public var accountsNotificationsInfo: String { return self.text("An account switched off receives no notifications at all: it is left out of the push registration, so nothing is sent for it. It stays signed in, and its unread counts are still there when you open the app.", "Аккаунт, у которого уведомления выключены, не получает их совсем: он не регистрируется для пуш-уведомлений, и для него ничего не присылается. Из аккаунта при этом не выходит, а счётчики непрочитанного видны, когда приложение открыто.") }
    public var accountsShowDataCenter: String { return self.text("Show Data Center", "Показывать дата-центр") }
    public var accountsDataCenterWithId: String { return self.text("Data Center Next to ID", "Дата-центр рядом с ID") }
    public var accountsMutualContact: String { return self.text("Show Mutual Contact", "Показывать взаимный контакт") }
    public var accountsProfileInfoInfo: String { return self.text("Profiles show the ID of users, bots, groups and channels, the data center of their profile photo, and whether a user has you in their contacts too.", "В профилях показываются ID пользователей, ботов, групп и каналов, дата-центр их фото профиля и то, есть ли вы в контактах у пользователя.") }
    public var accountsMyProfileHeader: String { return self.text("MY PROFILE", "МОЙ ПРОФИЛЬ") }
    public var accountsOtherProfilesHeader: String { return self.text("OTHER PROFILES", "ЧУЖИЕ ПРОФИЛИ") }
    public var accountsHidePhone: String { return self.text("Hide Phone", "Скрыть номер") }
    public var accountsHideId: String { return self.text("Hide ID", "Скрыть ID") }
    public var accountsHideUsernames: String { return self.text("Hide Usernames", "Скрыть юзернеймы") }
    public var accountsHideBalance: String { return self.text("Hide Wallet Balance", "Скрыть баланс кошелька") }
    public var accountsCoveringOff: String { return self.text("Off", "Выкл.") }
    public var accountsCoveringFull: String { return self.text("Full", "Полностью") }
    public var accountsCoveringSpoiler: String { return self.text("Spoiler", "Спойлер") }
    public var accountsCoveringCapture: String { return self.text("Screen Capture", "Запись экрана") }
    public var accountsMyProfileInfo: String { return self.text("The same covering, for your own profile and settings. “Full” takes the phone row away altogether, so it does not combine with the rest. Where a value cannot be covered (the settings header), it is left out.", "То же скрытие — для вашего профиля и настроек. «Полностью» убирает строку с номером совсем, поэтому не сочетается с остальным. Там, где значение не скрыть спойлером (шапка настроек), его нет совсем.") }
    public var accountsOtherProfilesInfo: String { return self.text("Covers other people's details in their profiles. “Full” takes the row away altogether, so it does not combine with the rest; “Spoiler” hides the value behind a tap to reveal and “Screen Capture” keeps it out of screenshots and screen recordings, and those two can be used together.", "Скрывает данные других людей в их профилях. «Полностью» убирает строку совсем, поэтому не сочетается с остальным; «Спойлер» прячет значение до нажатия, а «Запись экрана» не пускает его в скриншоты и запись экрана — эти два можно включить вместе.") }

    // MARK: - Settings menu

    public var settingsMenu: String { return self.text("Settings Menu", "Меню настроек") }
    public var settingsMenuRowsHeader: String { return self.text("SETTINGS", "НАСТРОЙКИ") }
    public var settingsMenuRowsInfo: String { return self.text("Choose which rows and buttons the Telegram settings screen shows. The telepath row cannot be switched off from here.", "Выберите, какие строки и кнопки показывает экран настроек Telegram. Строку telepath отсюда не выключить.") }
    public var settingsMenuFoldersHeader: String { return self.text("RECOMMENDED FOLDERS", "РЕКОМЕНДУЕМЫЕ ПАПКИ") }
    public var settingsMenuFoldersInfo: String { return self.text("Recommended folders offered on the Chat Folders screen. Folders you have already created are not affected.", "Рекомендуемые папки на экране «Папки с чатами». Уже созданные папки это не затрагивает.") }
    public var settingsMenuProfileHeader: String { return self.text("PROFILE", "ПРОФИЛЬ") }
    public var settingsMenuDescriptions: String { return self.text("Descriptions", "Пояснения") }
    public var settingsMenuDescriptionsInfo: String { return self.text("The explanatory lines under the fields when editing your profile.", "Поясняющие строки под полями при редактировании профиля.") }

    // MARK: - About

    public var settingsChannel: String { return self.text("Telepath Channel", "Канал telepath") }

    // MARK: - Profiles

    public var dataCenterLabel: String { return self.text("Data center", "Дата-центр") }
    public var mutualContactText: String { return self.text("Mutual contact", "Взаимный контакт") }
    public var hiddenValue: String { return self.text("Hidden", "Скрыто") }

    /// the city of a telegram data center, from the public list of them.
    public func dataCenterCity(_ id: Int) -> String? {
        switch id {
        case 1, 3:
            return self.text("Miami, USA", "Майами, США")
        case 2, 4:
            return self.text("Amsterdam, Netherlands", "Амстердам, Нидерланды")
        case 5:
            return self.text("Singapore", "Сингапур")
        default:
            return nil
        }
    }
}
