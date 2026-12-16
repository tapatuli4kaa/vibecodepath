import Foundation

// Telepath: the options of Settings ▸ telepath ▸ Stickers, Emoji & Keyboard, with their defaults.
extension TelepathFlags {
    // MARK: - Stickers

    /// Stickers and large emoji in chats, in percent of their usual size (0...100).
    public static var stickerSize: Int32 {
        get { return max(0, min(100, int("stickerSize", 100))) }
        set { setInt("stickerSize", max(0, min(100, newValue))) }
    }

    /// The time over a sticker in chats.
    public static var stickerTimestamp: Bool {
        get { return bool("stickerTimestamp", true) }
        set { setBool("stickerTimestamp", newValue) }
    }

    // MARK: - Input panel buttons

    /// The attach button.
    public static var keyboardAttachButton: Bool {
        get { return bool("keyboardAttachButton", true) }
        set { setBool("keyboardAttachButton", newValue) }
    }

    /// The bot commands button.
    public static var keyboardCommandsButton: Bool {
        get { return bool("keyboardCommandsButton", true) }
        set { setBool("keyboardCommandsButton", newValue) }
    }

    /// The auto-delete timer button.
    public static var keyboardTTLButton: Bool {
        get { return bool("keyboardTTLButton", true) }
        set { setBool("keyboardTTLButton", newValue) }
    }

    /// The emoji and stickers button (the keyboard button that closes them stays).
    public static var keyboardEmojiButton: Bool {
        get { return bool("keyboardEmojiButton", true) }
        set { setBool("keyboardEmojiButton", newValue) }
    }

    /// The gift button.
    public static var keyboardGiftButton: Bool {
        get { return bool("keyboardGiftButton", true) }
        set { setBool("keyboardGiftButton", newValue) }
    }

    /// The AI editor button, in the input panel and the article editor, and dictation's Enhance.
    public static var keyboardAIEditorButton: Bool {
        get { return bool("keyboardAIEditorButton", true) }
        set { setBool("keyboardAIEditorButton", newValue) }
    }

    /// Hides the button that expands the input field into the article editor.
    public static var hideExpandInputButton: Bool {
        get { return bool("hideExpandInputButton", false) }
        set { setBool("hideExpandInputButton", newValue) }
    }

    /// Hides the send-as avatar in the input panel.
    public static var hideSendAsButton: Bool {
        get { return bool("hideSendAsButton", false) }
        set { setBool("hideSendAsButton", newValue) }
    }

    // MARK: - Recording button

    /// The recording button offers voice messages. With neither kind offered the button is gone.
    public static var voiceRecordingButton: Bool {
        get { return bool("voiceRecordingButton", true) }
        set { setBool("voiceRecordingButton", newValue) }
    }

    /// The recording button offers round videos.
    public static var roundVideoRecordingButton: Bool {
        get { return bool("roundVideoRecordingButton", true) }
        set { setBool("roundVideoRecordingButton", newValue) }
    }

    // MARK: - Confirm before sending

    public static var confirmBeforeSendingStickers: Bool {
        get { return bool("confirmBeforeSendingStickers", false) }
        set { setBool("confirmBeforeSendingStickers", newValue) }
    }

    public static var confirmBeforeSendingGIFs: Bool {
        get { return bool("confirmBeforeSendingGIFs", false) }
        set { setBool("confirmBeforeSendingGIFs", newValue) }
    }

    public static var confirmBeforeSendingVoiceAndRoundMessages: Bool {
        get { return bool("confirmBeforeSendingVoiceAndRoundMessages", false) }
        set { setBool("confirmBeforeSendingVoiceAndRoundMessages", newValue) }
    }

    // MARK: - Emoji keyboard

    /// The emoji and stickers panel opens on the emoji tab.
    public static var emojiTabFirst: Bool {
        get { return bool("emojiTabFirst", false) }
        set { setBool("emojiTabFirst", newValue) }
    }

    /// The standard emoji come right after the recent ones, before the custom packs.
    public static var standardEmojisFirst: Bool {
        get { return bool("standardEmojisFirst", false) }
        set { setBool("standardEmojisFirst", newValue) }
    }
}
