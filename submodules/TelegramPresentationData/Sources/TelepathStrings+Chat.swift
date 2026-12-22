import Foundation

// telepath: texts shown in a chat.
extension TelepathStrings {
    public var sendTextAsFile: String { return self.text("Send as File", "Отправить файлом") }
    public var messageFeeRefundFailed: String { return self.text("Telegram did not refund the stars, so the fee was not removed. Please try again later.", "Telegram не вернул звёзды, поэтому плата не убрана. Попробуйте ещё раз позже.") }
    public var messageFeeRemoveFailed: String { return self.text("Telegram did not remove the fee. Please try again later.", "Telegram не убрал плату. Попробуйте ещё раз позже.") }
}
