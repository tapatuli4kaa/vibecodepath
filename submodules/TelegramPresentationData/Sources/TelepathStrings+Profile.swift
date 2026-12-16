import Foundation

// telepath: the text of the profile's and the member lists' telepath rows.
extension TelepathStrings {
    /// a join date in a member list: "joined today 14:22", "joined 27.10.2026 3:25 PM". only the word follows the
    /// lowercase interface; the date keeps its own case (am and pm stay uppercase).
    public func memberListJoined(_ date: String) -> String {
        return self.text("joined", "вступил(а)") + " " + date
    }

    /// as `memberListJoined`, in a channel's list of subscribers.
    public func memberListSubscribed(_ date: String) -> String {
        return self.text("subscribed", "подписался(-ась)") + " " + date
    }

    /// the day of a join date in a member list, for today and yesterday ("today 14:22").
    public var joinDateToday: String { return self.text("today", "сегодня") }
    public var joinDateYesterday: String { return self.text("yesterday", "вчера") }
}
