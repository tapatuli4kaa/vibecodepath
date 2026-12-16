import Foundation

// Telepath: the text of Settings ▸ telepath ▸ Stickers, Emoji & Keyboard, and of the questions its options ask in chats.
extension TelepathStrings {
    public var stickersTitle: String { return self.text("Stickers, Emoji & Keyboard", "Стикеры, эмодзи и клавиатура") }
    public var stickersSizeHeader: String { return self.text("STICKERS AND EMOJI SIZE", "РАЗМЕР СТИКЕРОВ И ЭМОДЗИ") }
    public var stickersSize: String { return self.text("Size", "Размер") }
    public var stickersShowTimestamp: String { return self.text("Show Timestamp", "Показывать время") }

    public var stickersKeyboardHeader: String { return self.text("KEYBOARD", "КЛАВИАТУРА") }
    public var stickersKeyboardAttach: String { return self.text("Attach", "Вложения") }
    public var stickersKeyboardCommands: String { return self.text("Commands", "Команды") }
    public var stickersKeyboardTTL: String { return self.text("Auto-Delete Timer", "Таймер автоудаления") }
    public var stickersKeyboardEmoji: String { return self.text("Emoji", "Эмодзи") }
    public var stickersKeyboardGift: String { return self.text("Gift", "Подарок") }
    public var stickersKeyboardAIEditor: String { return self.text("AI Editor", "ИИ-редактор") }
    public var stickersKeyboardArticle: String { return self.text("Article", "Статья") }
    public var stickersKeyboardSendAs: String { return self.text("Send As", "Отправлять от имени") }
    public var stickersKeyboardInfo: String { return self.text("Buttons of the message input panel. AI Editor also turns off dictation's Enhance and the AI button of the article editor.", "Кнопки панели ввода сообщения. ИИ-редактор также отключает улучшение диктовки и кнопку ИИ в редакторе статьи.") }

    public var stickersRecordingButton: String { return self.text("Recording Button", "Кнопка записи") }
    public var stickersRecordingVoice: String { return self.text("Voice Recording", "Голосовые") }
    public var stickersRecordingRoundVideos: String { return self.text("Round Videos", "Круглые видео") }
    public var stickersRecordingInfo: String { return self.text("What the button next to the input field records. With both off the button is hidden.", "Что записывает кнопка рядом с полем ввода. Если отключить оба варианта, кнопка скрывается.") }

    public var stickersConfirmBeforeSending: String { return self.text("Confirm Before Sending", "Подтверждение отправки") }
    public var stickersConfirmStickers: String { return self.text("Stickers", "Стикеры") }
    public var stickersConfirmGifs: String { return self.text("GIF", "GIF") }
    public var stickersConfirmVoiceAndRound: String { return self.text("Voice & Round Messages", "Голосовые сообщения и кружки") }

    public var stickersEmojiTabFirst: String { return self.text("Emoji Tab First", "Сначала вкладка эмодзи") }
    public var stickersStandardEmojisFirst: String { return self.text("Standard Emoji First", "Сначала стандартные эмодзи") }

    // The questions asked in chats.
    public var stickersConfirmTitle: String { return self.text("Confirm Before Sending", "Подтверждение отправки") }
    public var stickersConfirmSend: String { return self.text("Send", "Отправить") }
    public var stickersConfirmSticker: String { return self.text("Send this sticker?", "Отправить этот стикер?") }
    public var stickersConfirmGif: String { return self.text("Send this GIF?", "Отправить эту GIF-анимацию?") }
    public var stickersConfirmVoiceMessage: String { return self.text("Send this voice message?", "Отправить это голосовое сообщение?") }
    public var stickersConfirmRoundVideo: String { return self.text("Send this round video?", "Отправить этот кружок?") }
}
