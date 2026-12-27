import Foundation
import UIKit
import Display
import TelegramCore
import TelegramPresentationData
import TextFormat

// Telepath: how a shot (a picture of messages) shows the time of its messages. opened from the shot's sheet and from its
// settings page.

/// Slides up from below and offers no time, the time, or the day and the time, each as it would look right now.
/// `select` gets whether the time is shown and whether the day goes with it.
public func telepathShotTimeSheet(presentationData: PresentationData, settings: TelepathShotSettings, select: @escaping (_ showTime: Bool, _ showDate: Bool) -> Void) -> ViewController {
    let strings = presentationData.strings
    let telepathStrings = TelepathStrings(strings)

    let timestamp = Int32(Date().timeIntervalSince1970)
    let time = stringForMessageTimestamp(timestamp: timestamp, dateTimeFormat: presentationData.dateTimeFormat, withSeconds: showsTimestampSeconds(in: .bubbles))
    let months: [String] = [strings.Month_ShortJanuary, strings.Month_ShortFebruary, strings.Month_ShortMarch, strings.Month_ShortApril, strings.Month_ShortMay, strings.Month_ShortJune, strings.Month_ShortJuly, strings.Month_ShortAugust, strings.Month_ShortSeptember, strings.Month_ShortOctober, strings.Month_ShortNovember, strings.Month_ShortDecember]
    var value = time_t(timestamp)
    var timeinfo = tm()
    localtime_r(&value, &timeinfo)
    let day = strings.Date_ChatDateHeader(months[max(0, min(months.count - 1, Int(timeinfo.tm_mon)))], "\(timeinfo.tm_mday)").string
    let dateAndTime = strings.Message_FullDateFormat(day, time).string

    let actionSheet = ActionSheetController(presentationData: presentationData)
    let dismissAction: () -> Void = { [weak actionSheet] in
        actionSheet?.dismissAnimated()
    }
    actionSheet.setItemGroups([
        ActionSheetItemGroup(items: [
            ActionSheetTextItem(title: telepathStrings.shotTimeSheetText, parseMarkdown: false),
            ActionSheetCheckboxItem(title: telepathStrings.shotTimeHidden, label: "", value: !settings.showTime, action: { _ in
                dismissAction()
                select(false, settings.showDate)
            }),
            ActionSheetCheckboxItem(title: time, label: "", value: settings.showTime && !settings.showDate, action: { _ in
                dismissAction()
                select(true, false)
            }),
            ActionSheetCheckboxItem(title: dateAndTime, label: "", value: settings.showTime && settings.showDate, action: { _ in
                dismissAction()
                select(true, true)
            })
        ]),
        ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: strings.Common_Cancel, color: .accent, font: .bold, action: {
                dismissAction()
            })
        ])
    ])
    return actionSheet
}
