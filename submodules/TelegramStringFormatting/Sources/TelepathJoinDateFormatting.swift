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

/// Telepath: a join date in a member list, with no word between the day and the time and the clock's am or pm as
/// uppercase as the device writes it: "today 14:22", "yesterday 3:25 PM", "27.10.2026 3:25 PM" (the full year).
public func telepathJoinDateListString(strings: PresentationStrings, dateTimeFormat: PresentationDateTimeFormat, timestamp: Int32) -> String {
    var t = time_t(timestamp)
    var timeinfo = tm()
    localtime_r(&t, &timeinfo)
    var now = time_t(Int32(CFAbsoluteTimeGetCurrent() + NSTimeIntervalSince1970))
    var timeinfoNow = tm()
    localtime_r(&now, &timeinfoNow)

    let telepathStrings = TelepathStrings(strings)
    let timeString = stringForShortTimestamp(hours: timeinfo.tm_hour, minutes: timeinfo.tm_min, dateTimeFormat: dateTimeFormat)
    let dayString: String
    if timeinfo.tm_year == timeinfoNow.tm_year && timeinfo.tm_yday == timeinfoNow.tm_yday {
        dayString = telepathStrings.joinDateToday
    } else if timeinfo.tm_year == timeinfoNow.tm_year && timeinfo.tm_yday == timeinfoNow.tm_yday - 1 {
        dayString = telepathStrings.joinDateYesterday
    } else if timeinfo.tm_year == timeinfoNow.tm_year - 1 && timeinfo.tm_mon == 11 && timeinfo.tm_mday == 31 && timeinfoNow.tm_yday == 0 {
        dayString = telepathStrings.joinDateYesterday
    } else {
        dayString = stringForTimestamp(day: timeinfo.tm_mday, month: timeinfo.tm_mon + 1, year: timeinfo.tm_year, dateTimeFormat: telepathFullYearDateTimeFormat(dateTimeFormat))
    }
    return dayString + " " + timeString
}

/// telepath: when a member of a group or channel list joined it. never for the owner: the server sends no membership date
/// for them, and the chat's `creationDate` that once stood in is, for a member who looks, that member's own join date.
/// nil without a date. `enclosingPeer` is the chat the list is of.
public func telepathMemberListJoinTimestamp(participant: ChannelParticipant, enclosingPeer: EnginePeer?) -> Int32? {
    switch participant {
    case let .member(_, invitedAt, _, _, _, _):
        return invitedAt > 0 ? invitedAt : nil
    case .creator:
        return nil
    }
}

/// Telepath: the line under a member's name in a group's or channel's member list: "joined today 14:22", or
/// "subscribed …" in a channel's list.
public func telepathMemberListJoinedText(strings: PresentationStrings, dateTimeFormat: PresentationDateTimeFormat, timestamp: Int32, enclosingPeer: EnginePeer?) -> String {
    let telepathStrings = TelepathStrings(strings)
    let dateString = telepathJoinDateListString(strings: strings, dateTimeFormat: dateTimeFormat, timestamp: timestamp)
    if case let .channel(channel) = enclosingPeer, case .broadcast = channel.info {
        return telepathStrings.memberListSubscribed(dateString)
    }
    return telepathStrings.memberListJoined(dateString)
}

/// telepath: the forward date's row in a message's menu, when the original was written: "written today at 1:17 am",
/// "written 03.12.2026 at 1:17 am". the date and the clock as the join dates write them (the full year, the device's
/// 12- or 24-hour clock with am or pm in uppercase); only the words follow the lowercase interface.
public func telepathForwardedWrittenText(strings: PresentationStrings, dateTimeFormat: PresentationDateTimeFormat, timestamp: Int32) -> String {
    var t = time_t(timestamp)
    var timeinfo = tm()
    localtime_r(&t, &timeinfo)
    var now = time_t(Int32(CFAbsoluteTimeGetCurrent() + NSTimeIntervalSince1970))
    var timeinfoNow = tm()
    localtime_r(&now, &timeinfoNow)

    let telepathStrings = TelepathStrings(strings)
    let timeString = stringForShortTimestamp(hours: timeinfo.tm_hour, minutes: timeinfo.tm_min, dateTimeFormat: dateTimeFormat)
    if timeinfo.tm_year == timeinfoNow.tm_year && timeinfo.tm_yday == timeinfoNow.tm_yday {
        return telepathStrings.forwardedWrittenTodayPrefix() + " " + timeString
    }
    let isYesterday = (timeinfo.tm_year == timeinfoNow.tm_year && timeinfo.tm_yday == timeinfoNow.tm_yday - 1) || (timeinfo.tm_year == timeinfoNow.tm_year - 1 && timeinfo.tm_mon == 11 && timeinfo.tm_mday == 31 && timeinfoNow.tm_yday == 0)
    if isYesterday {
        return telepathStrings.forwardedWrittenYesterdayPrefix() + " " + timeString
    }
    let dateString = stringForTimestamp(day: timeinfo.tm_mday, month: timeinfo.tm_mon + 1, year: timeinfo.tm_year, dateTimeFormat: telepathFullYearDateTimeFormat(dateTimeFormat))
    return telepathStrings.forwardedWrittenDatePrefix() + " " + dateString + " " + telepathStrings.forwardedWrittenAt() + " " + timeString
}
