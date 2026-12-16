import Foundation

// telepath: the words of the forward date's row in a message's menu. only the words follow the lowercase interface; the
// date and the clock keep their own case (am and pm stay uppercase).
extension TelepathStrings {
    /// "written today at 1:17 AM".
    public func forwardedWrittenTodayPrefix() -> String {
        return self.text("written today at", "написано сегодня в")
    }

    /// "written yesterday at 1:17 AM".
    public func forwardedWrittenYesterdayPrefix() -> String {
        return self.text("written yesterday at", "написано вчера в")
    }

    /// "written 03.12.2026 at 1:17 AM": the word before the date and the one between the date and the time.
    public func forwardedWrittenDatePrefix() -> String {
        return self.text("written", "написано")
    }

    public func forwardedWrittenAt() -> String {
        return self.text("at", "в")
    }
}
