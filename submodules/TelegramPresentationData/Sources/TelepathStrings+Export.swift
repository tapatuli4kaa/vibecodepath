import Foundation

// telepath: the chat export, its exported chats screen and editing a forward's text (telepath ▸ messages).
extension TelepathStrings {
    /// the russian form for `count`: one (1, 21…), few (2–4, 22–24…) or many.
    private func russianPlural(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        let value = abs(count)
        let lastTwo = value % 100
        let last = value % 10
        if lastTwo >= 11 && lastTwo <= 14 {
            return many
        } else if last == 1 {
            return one
        } else if last >= 2 && last <= 4 {
            return few
        } else {
            return many
        }
    }

    // MARK: - Settings page

    public var settingsChatExportHeader: String { return self.text("CHAT EXPORT", "ЭКСПОРТ ЧАТОВ") }
    public var settingsChatExport: String { return self.text("Chat Export", "Экспорт чатов") }
    public var settingsExportedChats: String { return self.text("Exported Chats", "Экспортированные чаты") }
    public var settingsChatExportInfo: String { return self.text("The ⋯ menu of a chat's profile gets “Export chat history”: the whole chat with the media you pick, as a web page in a ZIP archive. Finished exports are kept in Exported Chats.", "В меню ⋯ профиля чата появляется «Экспорт истории чата»: весь чат с выбранными медиа в виде веб-страницы в ZIP-архиве. Готовые экспорты хранятся в разделе «Экспортированные чаты».") }
    public var settingsEditTextWhenForwarding: String { return self.text("Edit Text When Forwarding", "Изменение текста при пересылке") }
    public var settingsEditTextWhenForwardingInfo: String { return self.text("The forward options above the message field get “Edit Text”: the forwarded message's text goes into the field and is sent as a new message, without the sender's name.", "В параметрах пересылки над полем ввода появляется «Изменить текст»: текст пересылаемого сообщения попадает в поле ввода и отправляется новым сообщением, без имени отправителя.") }

    // MARK: - Menus

    public var exportChatHistory: String { return self.text("Export Chat History", "Экспорт истории чата") }
    public var exportGroupHistory: String { return self.text("Export Group History", "Экспорт истории группы") }
    public var exportChannelHistory: String { return self.text("Export Channel History", "Экспорт истории канала") }
    public var exportSavedHistory: String { return self.text("Export Saved History", "Экспорт избранного") }

    // MARK: - Export sheet

    public var exportSheetTitle: String { return self.text("Chat Export", "Экспорт чата") }
    public var exportAction: String { return self.text("Export", "Экспорт") }
    public var exportTopicsHeader: String { return self.text("TOPICS", "ТЕМЫ") }
    public var exportTopicsLoading: String { return self.text("Loading topics…", "Загрузка тем…") }
    public var exportTopicsFooter: String { return self.text("The export opens on a list of the selected topics; each topic shows its own messages.", "Экспорт открывается списком выбранных тем; в каждой теме — её сообщения.") }
    public var exportSelectAll: String { return self.text("Select All", "Выбрать все") }
    public var exportDeselectAll: String { return self.text("Deselect All", "Снять выбор") }
    public var exportMediaHeader: String { return self.text("MEDIA", "МЕДИА") }
    public var exportPhotos: String { return self.text("Photos", "Фото") }
    public var exportVideos: String { return self.text("Videos", "Видео") }
    public var exportVoiceMessages: String { return self.text("Voice Messages", "Голосовые сообщения") }
    public var exportVideoMessages: String { return self.text("Video Messages", "Видеосообщения") }
    public var exportStickers: String { return self.text("Stickers", "Стикеры") }
    public var exportGifs: String { return self.text("GIFs", "GIF") }
    public var exportFiles: String { return self.text("Files", "Файлы") }
    public var exportSizeHeader: String { return self.text("TOTAL EXPORT LIMIT", "ОБЩИЙ ЛИМИТ ЭКСПОРТА") }
    public var exportSizeFooter: String { return self.text("The limit applies to the export as a whole. Media is added smallest first until the limit is reached — anything that no longer fits is left out of the archive.", "Лимит действует на весь экспорт. Медиа добавляются начиная с самых маленьких, пока лимит не исчерпан, — всё, что не помещается, в архив не попадает.") }
    public var exportDatesHeader: String { return self.text("EXPORT DATES", "ДАТЫ ЭКСПОРТА") }
    public var exportFromDate: String { return self.text("From Date", "С даты") }
    public var exportToDate: String { return self.text("To Date", "По дату") }
    public var exportBeginning: String { return self.text("Beginning", "С начала") }
    public var exportNow: String { return self.text("Now", "Сейчас") }
    public var exportAllDates: String { return self.text("All Dates", "Все даты") }

    // MARK: - Progress panel

    public var exportPanelPreparing: String { return self.text("Preparing chat export", "Подготовка экспорта чата") }
    public var exportPanelLoadingHistory: String { return self.text("Loading history…", "Загрузка истории…") }
    public func exportPanelMessagesLoaded(_ count: Int) -> String {
        return self.text("\(count) messages loaded", "Загружено сообщений: \(count)")
    }
    public func exportPanelDownloadingMedia(_ completed: Int, _ total: Int) -> String {
        return self.text("Exporting chat media (\(completed)/\(total))", "Экспорт медиа чата (\(completed)/\(total))")
    }
    public var exportPanelDownloadingSelectedMedia: String { return self.text("Downloading selected media…", "Загрузка выбранных медиа…") }
    public var exportPanelArchiving: String { return self.text("Creating ZIP archive", "Создание ZIP-архива") }
    public func exportPanelMessages(_ count: Int) -> String {
        return self.text("\(count) \(count == 1 ? "message" : "messages")", "\(count) \(self.russianPlural(count, "сообщение", "сообщения", "сообщений"))")
    }
    public var exportPanelReady: String { return self.text("Chat export is ready", "Экспорт чата готов") }
    public var exportPanelSaved: String { return self.text("Saved to Exported Chats", "Сохранён в «Экспортированные чаты»") }

    // MARK: - Results

    public var exportDone: String { return self.text("Chat exported", "Чат экспортирован") }
    public var exportTapToView: String { return self.text("View", "Открыть") }
    public var exportFailedTitle: String { return self.text("Export Failed", "Экспорт не удался") }
    public var exportCancelled: String { return self.text("The export was cancelled.", "Экспорт отменён.") }
    public var exportHistoryUnavailable: String { return self.text("The complete chat history could not be loaded. Please check your connection and try again.", "Не удалось загрузить всю историю чата. Проверьте подключение и попробуйте ещё раз.") }
    public var exportArchiveFailed: String { return self.text("The ZIP archive could not be created. Please make sure the device has enough free space.", "Не удалось создать ZIP-архив. Проверьте, что на устройстве достаточно свободного места.") }
    public var exportZipFailed: String { return self.text("The archive could not be created. Please make sure the device has enough free space.", "Не удалось создать архив. Проверьте, что на устройстве достаточно свободного места.") }

    // MARK: - Exported page

    public var exportSummaryRichMessage: String { return self.text("Rich message", "Форматированное сообщение") }
    public var exportSummaryMessage: String { return self.text("Message", "Сообщение") }
    public var exportTopicGeneral: String { return self.text("General", "Общая") }
    public func exportTopicTitle(_ id: Int64) -> String {
        return self.text("Topic \(id)", "Тема \(id)")
    }
    public var exportServiceHistoryCleared: String { return self.text("Chat history was cleared", "История чата очищена") }
    public var exportServiceGroupUpgraded: String { return self.text("This group was upgraded to a channel", "Группа преобразована в канал") }
    public var exportServiceMessage: String { return self.text("Service message", "Служебное сообщение") }

    // MARK: - Exported chats

    public var exportedChatsTitle: String { return self.text("Exported Chats", "Экспортированные чаты") }
    public var exportedEmpty: String { return self.text("Chats you export appear here. Open a chat's profile, tap ⋯ and choose Export Chat History.", "Здесь появляются экспортированные чаты. Откройте профиль чата, нажмите ⋯ и выберите «Экспорт истории чата».") }
    public var exportedShare: String { return self.text("Share", "Поделиться") }
    public var exportedSend: String { return self.text("Send", "Отправить") }
    public func exportedShareSelected(_ count: Int) -> String {
        return self.text("Export Selected (\(count))", "Экспортировать выбранные (\(count))")
    }
    public func exportedSendSelected(_ count: Int) -> String {
        return self.text("Send Selected (\(count))", "Отправить выбранные (\(count))")
    }
    public func exportedDeleteSelected(_ count: Int) -> String {
        return self.text("Delete Selected (\(count))", "Удалить выбранные (\(count))")
    }
    public var exportSendTo: String { return self.text("Send to…", "Отправить в…") }
    /// the name of an exported chat that was saved without one.
    public var exportedChatFallbackTitle: String { return self.text("Chat", "Чат") }

    // MARK: - Editing a forward's text

    public var forwardEditText: String { return self.text("Edit Text", "Изменить текст") }
    public var forwardRestoreOriginalText: String { return self.text("Restore Original Text", "Вернуть исходный текст") }
    public var forwardTextEdited: String { return self.text("Text edited, sender's name hidden", "Текст изменён, имя отправителя скрыто") }
}
