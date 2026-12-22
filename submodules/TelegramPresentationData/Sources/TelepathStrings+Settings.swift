import Foundation

// Telepath: the text of Settings ▸ telepath ▸ Settings ▸ Settings Profiles and Crash Logs.
extension TelepathStrings {
    // MARK: - Settings profiles

    public var profilesSavedHeader: String { return self.text("PROFILES", "ПРОФИЛИ") }
    public var profilesEmpty: String { return self.text("No profiles yet. Save your current settings to create one.", "Профилей пока нет. Сохраните текущие настройки, чтобы создать первый.") }
    public var profilesInfo: String { return self.text("A profile keeps telepath's settings under a name. Tap one to apply, update or share it. The Calls tab, Telegram's own settings and anything tied to one account are not part of a profile.", "Профиль хранит настройки telepath под именем. Нажмите на профиль, чтобы применить его, обновить или поделиться им. Вкладка звонков, настройки самого Telegram и всё, что привязано к одному аккаунту, в профиль не входят.") }
    public var profilesActionsHeader: String { return self.text("ACTIONS", "ДЕЙСТВИЯ") }
    public var profilesSaveCurrent: String { return self.text("Save Current Settings", "Сохранить текущие настройки") }
    public var profilesImport: String { return self.text("Import from Link", "Импорт по ссылке") }
    public var profilesNamePrompt: String { return self.text("Profile Name", "Название профиля") }
    public var profilesDefaultName: String { return self.text("Profile", "Профиль") }
    public var profilesApplied: String { return self.text("Applied", "Применён") }
    public func profilesChanges(_ count: Int) -> String {
        return self.text("\(count) \(count == 1 ? "change" : "changes")", "\(count) \(self.russianPlural(count, "изменение", "изменения", "изменений"))")
    }
    public var profilesApply: String { return self.text("Apply", "Применить") }
    public var profilesEdit: String { return self.text("Edit", "Изменить") }
    public var profilesShare: String { return self.text("Share", "Поделиться") }
    public var profilesRevoke: String { return self.text("Revoke Link", "Отозвать ссылку") }
    public var profilesDelete: String { return self.text("Delete", "Удалить") }
    public var profilesLimitReached: String { return self.text("You have reached the maximum number of profiles.", "Достигнуто максимальное число профилей.") }
    public var profilesRestartNeeded: String { return self.text("Profile applied. Restart the app for the lowercase interface to change.", "Профиль применён. Чтобы изменился интерфейс строчными буквами, перезапустите приложение.") }
    public var profilesLinkRevoked: String { return self.text("The link no longer works.", "Ссылка больше не работает.") }
    public var profilesNotFound: String { return self.text("This profile was not found. Its link may have expired or been revoked.", "Профиль не найден. Возможно, срок действия ссылки истёк или её отозвали.") }
    public var profilesUnavailable: String { return self.text("Could not reach the telepath server. Please try again later.", "Не удалось связаться с сервером telepath. Попробуйте позже.") }

    // MARK: - Importing a profile

    public var profilesImportPlaceholder: String { return self.text("Link or code", "Ссылка или код") }
    public var profilesImportInfo: String { return self.text("Paste a telepath profile link or its code. You will see what it changes before anything is applied.", "Вставьте ссылку на профиль telepath или его код. Перед применением будет показано, что изменится.") }
    public var profilesImportContinue: String { return self.text("Continue", "Продолжить") }
    public var profilesImportInvalid: String { return self.text("This is not a telepath profile link.", "Это не ссылка на профиль telepath.") }
    public func profilesPreviewInfo(_ count: Int) -> String {
        if count == 0 {
            return self.text("This profile is the same as your current settings.", "Этот профиль совпадает с вашими текущими настройками.")
        }
        return self.text("Applying this profile makes \(self.profilesChanges(count)). It is also saved to your profiles.", "Применение этого профиля внесёт \(self.profilesChanges(count)). Он также сохранится в ваших профилях.")
    }
    public var profilesPreviewSave: String { return self.text("Save Profile", "Сохранить профиль") }
    public var profilesValueOn: String { return self.text("on", "вкл.") }
    public var profilesValueOff: String { return self.text("off", "выкл.") }
    public var profilesValueChanged: String { return self.text("will change", "изменится") }

    // MARK: - Options as a profile names them

    public var profilesInMyProfile: String { return self.text("my profile", "мой профиль") }
    public var profilesInOtherProfiles: String { return self.text("other profiles", "чужие профили") }
    public var profilesContextMenuActions: String { return self.text("Actions under the telepath Button", "Действия под кнопкой telepath") }
    public var profilesContextMenuOrder: String { return self.text("Order of Actions", "Порядок действий") }
    public var profilesQuickReactions: String { return self.text("Quick Reactions", "Быстрые реакции") }
    public var profilesKeyboard: String { return self.text("Keyboard", "Клавиатура") }

    // MARK: - Crash logs

    public var crashLogsHeader: String { return self.text("RECENT CRASHES", "ПОСЛЕДНИЕ СБОИ") }
    public var crashLogsEmpty: String { return self.text("No crash logs yet.", "Журналов сбоев пока нет.") }
    public var crashLogsInfo: String { return self.text("Crash logs are collected by iOS and usually arrive within a day after a crash, when the app is opened. The 10 most recent ones are kept on this device.", "Журналы сбоев собирает iOS; обычно они приходят в течение суток после сбоя, при запуске приложения. На устройстве хранятся 10 последних.") }
    public var crashLogsLoadFailed: String { return self.text("Could not read the crash logs.", "Не удалось прочитать журналы сбоев.") }
    public var crashLogsLog: String { return self.text("Crash Log", "Журнал сбоя") }
    public var crashLogsView: String { return self.text("View Log", "Открыть журнал") }
    public var crashLogsShare: String { return self.text("Share", "Поделиться") }
    public var crashLogsDelete: String { return self.text("Delete Log", "Удалить журнал") }
    public var crashLogsDeleteAll: String { return self.text("Delete All Logs", "Удалить все журналы") }
    public var crashLogsDeleteAllTitle: String { return self.text("Delete All Crash Logs?", "Удалить все журналы сбоев?") }
    public var crashLogsDeleteText: String { return self.text("The saved logs will be removed from this device.", "Сохранённые журналы будут удалены с этого устройства.") }
    public var crashLogsDeleteAction: String { return self.text("Delete", "Удалить") }
    public var crashLogsUnknownReason: String { return self.text("Unknown reason", "Причина неизвестна") }
    public var crashLogsTestReport: String { return self.text("Test report", "Тестовый отчёт") }
}
