import Foundation

// Telepath: the message menu's "copy id" actions for stickers and custom emoji.
extension TelepathStrings {
    public var copyEmojiId: String { return self.text("Copy Emoji ID", "Скопировать ID эмодзи") }
    public var copyEmojiIds: String { return self.text("Copy Emoji IDs", "Скопировать ID эмодзи") }
    public var copyStickerId: String { return self.text("Copy Sticker ID", "Скопировать ID стикера") }
    public var emojiIdCopied: String { return self.text("Emoji ID copied to clipboard.", "ID эмодзи скопирован.") }
    public var emojiIdsCopied: String { return self.text("Emoji IDs copied to clipboard.", "ID эмодзи скопированы.") }
    public var stickerIdCopied: String { return self.text("Sticker ID copied to clipboard.", "ID стикера скопирован.") }
}
