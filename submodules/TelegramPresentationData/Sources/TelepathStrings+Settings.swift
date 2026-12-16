import Foundation

// Telepath: the text of Settings ▸ telepath ▸ Settings ▸ Settings Profiles and Crash Logs.
extension TelepathStrings {
    // MARK: - Settings profiles

    public var profilesSavedHeader: String { return self.text("SAVED PROFILES", "СОХРАНЁННЫЕ ПРОФИЛИ") }
    public var profilesEmpty: String { return self.text("No profiles yet. Save the current settings to create the first one.", "Профилей пока нет. Сохраните текущие настройки, чтобы создать первый.") }
    public var profilesActionsHeader: String { return self.text("ACTIONS", "ДЕЙСТВИЯ") }
    public var profilesSaveCurrent: String { return self.text("Save Current as…", "Сохранить текущие как…") }
    public var profilesImport: String { return self.text("Import from Files", "Импорт из «Файлов»") }
    public var profilesInfo: String { return self.text("A profile stores telepath's options under a name. Tap a profile to apply it. Some options, such as the lowercase interface, take effect after the app restarts. The Calls tab is not part of a profile.", "Профиль хранит параметры telepath под именем. Нажмите на профиль, чтобы применить его. Некоторые параметры, например интерфейс строчными буквами, вступают в силу после перезапуска приложения. Вкладка звонков в профиль не входит.") }
    public var profilesNamePrompt: String { return self.text("Profile Name", "Название профиля") }
    public var profilesDefaultName: String { return self.text("My Profile", "Мой профиль") }
    public var profilesApply: String { return self.text("Apply", "Применить") }
    public var profilesApplyTitle: String { return self.text("Apply Profile?", "Применить профиль?") }
    public func profilesApplyText(_ name: String) -> String {
        return self.text("telepath's options will be replaced with the ones saved in “\(name)”. Some options, such as the lowercase interface, take effect after the app restarts.", "Параметры telepath будут заменены сохранёнными в «\(name)». Некоторые параметры, например интерфейс строчными буквами, вступают в силу после перезапуска приложения.")
    }
    public var profilesApplied: String { return self.text("Profile applied. Restart the app for the lowercase interface to change.", "Профиль применён. Чтобы изменился интерфейс строчными буквами, перезапустите приложение.") }
    public var profilesRename: String { return self.text("Rename", "Переименовать") }
    public var profilesExport: String { return self.text("Export as File", "Экспортировать в файл") }
    public var profilesDelete: String { return self.text("Delete Profile", "Удалить профиль") }
    public var profilesDeleteTitle: String { return self.text("Delete Profile?", "Удалить профиль?") }
    public func profilesDeleteText(_ name: String) -> String {
        return self.text("“\(name)” will be removed from this device.", "«\(name)» будет удалён с этого устройства.")
    }
    public var profilesDeleteAction: String { return self.text("Delete", "Удалить") }
    public func profilesOptionsCount(_ count: Int) -> String {
        return self.text("Options: \(count)", "Параметров: \(count)")
    }
    public var profilesImportFailed: String { return self.text("This file is not a telepath profile.", "Этот файл не является профилем telepath.") }
    public func profilesImported(_ name: String) -> String {
        return self.text("Profile “\(name)” imported. Tap it to apply.", "Профиль «\(name)» импортирован. Нажмите на него, чтобы применить.")
    }
    public var profilesExportFailed: String { return self.text("Could not create the file.", "Не удалось создать файл.") }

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
