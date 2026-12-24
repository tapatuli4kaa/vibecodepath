import Foundation

// telepath: the text of the admin and member rights screens' join date line.
extension TelepathStrings {
    /// "joined 27.10.2026 3:25:07 PM", or "subscribed …" in a channel. only the word follows the lowercase interface; the
    /// date keeps its own case (am and pm stay uppercase).
    public func participantJoined(_ date: String, isChannel: Bool) -> String {
        let word = isChannel ? self.text("subscribed", "подписался(-ась)") : self.text("joined", "вступил(а)")
        return word + " " + date
    }
}
