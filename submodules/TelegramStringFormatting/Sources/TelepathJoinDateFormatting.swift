import Foundation
import TelegramCore
import TelegramPresentationData
import TextFormat

/// Telepath: `dateTimeFormat` with four-digit years, for join dates ("27.10.2026", not "27.10.26").
public func telepathFullYearDateTimeFormat(_ dateTimeFormat: PresentationDateTimeFormat) -> PresentationDateTimeFormat {
    return PresentationDateTimeFormat(timeFormat: dateTimeFormat.timeFormat, dateFormat: dateTimeFormat.dateFormat, dateSeparator: dateTimeFormat.dateSeparator, dateSuffix: dateTimeFormat.dateSuffix, requiresFullYear: true, decimalSeparator: dateTimeFormat.decimalSeparator, groupingSeparator: dateTimeFormat.groupingSeparator)
}

/// Telepath: a join date in a member list or under a name: "today at 14:22", "27.10.2026 at 3:25 PM". The device's
/// 12- or 24-hour clock, the full year.
public func telepathJoinDateShortString(strings: PresentationStrings, dateTimeFormat: PresentationDateTimeFormat, timestamp: Int32) -> String {
    return humanReadableStringForTimestamp(strings: strings, dateTimeFormat: telepathFullYearDateTimeFormat(dateTimeFormat), timestamp: timestamp, alwaysShowTime: true).string
}

/// Telepath: a join date in the profile, all in numbers and with seconds: "27.10.2026 15:25:07", or "27.10.2026
/// 3:25:07 PM" on a 12-hour clock.
public func telepathJoinDateFullString(dateTimeFormat: PresentationDateTimeFormat, timestamp: Int32) -> String {
    var t = time_t(timestamp)
    var timeinfo = tm()
    localtime_r(&t, &timeinfo)
    let dateString = stringForTimestamp(day: timeinfo.tm_mday, month: timeinfo.tm_mon + 1, year: timeinfo.tm_year, dateTimeFormat: telepathFullYearDateTimeFormat(dateTimeFormat))
    let timeString = stringForShortTimestamp(hours: timeinfo.tm_hour, minutes: timeinfo.tm_min, seconds: timeinfo.tm_sec, dateTimeFormat: dateTimeFormat, formatAsPlainText: true)
    return dateString + " " + timeString
}

/// telepath: the forward date's row in a message's menu, when the original was written: always the date, never "today",
/// and the time with seconds: "written 03.12.2026 at 1:17:06 AM". the full year and the device's 12- or 24-hour clock
/// with am or pm in uppercase; only the words follow the lowercase interface.
public func telepathForwardedWrittenText(strings: PresentationStrings, dateTimeFormat: PresentationDateTimeFormat, timestamp: Int32) -> String {
    var t = time_t(timestamp)
    var timeinfo = tm()
    localtime_r(&t, &timeinfo)

    let telepathStrings = TelepathStrings(strings)
    let timeString = stringForShortTimestamp(hours: timeinfo.tm_hour, minutes: timeinfo.tm_min, seconds: timeinfo.tm_sec, dateTimeFormat: dateTimeFormat, formatAsPlainText: true)
    let dateString = stringForTimestamp(day: timeinfo.tm_mday, month: timeinfo.tm_mon + 1, year: timeinfo.tm_year, dateTimeFormat: telepathFullYearDateTimeFormat(dateTimeFormat))
    return telepathStrings.forwardedWrittenDatePrefix() + " " + dateString + " " + telepathStrings.forwardedWrittenAt() + " " + timeString
}
