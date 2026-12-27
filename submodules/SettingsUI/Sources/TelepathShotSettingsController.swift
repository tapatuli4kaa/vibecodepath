import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext

// Telepath: settings ▸ telepath ▸ messages ▸ shot: the shot (a picture of messages), what it shows and how it looks,
// and which switches its sheet offers. rows have no icons; option rows pick from a menu anchored to the row, the time's from a sheet.

private enum TelepathShotSettingsRow: Equatable {
    case header(String)
    case toggle(String, Bool)
    case choice(String, String)
    case link(String)
    case info(String)
}

private struct TelepathShotSettingsEntry: ItemListNodeEntry {
    let id: Int32
    let sectionId: Int32
    let row: TelepathShotSettingsRow
    /// The row's name in a tp://settings link.
    let deepLink: String?

    var section: ItemListSectionId {
        return self.sectionId
    }

    var stableId: Int32 {
        return self.id
    }

    static func <(lhs: TelepathShotSettingsEntry, rhs: TelepathShotSettingsEntry) -> Bool {
        return lhs.id < rhs.id
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathShotSettingsArguments
        let id = self.id
        switch self.row {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(id, value)
            })
        case let .choice(title, value):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            }, tag: TelepathShotSettingsRowTag(id: id))
        case let .link(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// Finds a choice row's node, for the menu of its options.
private struct TelepathShotSettingsRowTag: ItemListItemTag {
    let id: Int32

    func isEqual(to other: ItemListItemTag) -> Bool {
        if let other = other as? TelepathShotSettingsRowTag {
            return self.id == other.id
        }
        return false
    }
}

private final class TelepathShotSettingsArguments {
    let toggle: (Int32, Bool) -> Void
    let select: (Int32) -> Void

    init(toggle: @escaping (Int32, Bool) -> Void, select: @escaping (Int32) -> Void) {
        self.toggle = toggle
        self.select = select
    }
}

// Row ids. An option's row is its section's hundreds plus its place in `TelepathShotSettings.Option.allCases`.
private let telepathShotEnabledId: Int32 = 0
private let telepathShotEnabledInfoId: Int32 = 1
private let telepathShotLookHeaderId: Int32 = 100
private let telepathShotShowHeaderId: Int32 = 200
private let telepathShotShowInfoId: Int32 = 299
private let telepathShotQuickAccessId: Int32 = 300
private let telepathShotQuickAccessInfoId: Int32 = 301

private func telepathShotOptionIsLook(_ option: TelepathShotSettings.Option) -> Bool {
    switch option {
    case .theme, .background, .frame, .quality:
        return true
    default:
        return false
    }
}

private func telepathShotOptionId(_ option: TelepathShotSettings.Option) -> Int32 {
    let index = Int32(TelepathShotSettings.Option.allCases.firstIndex(of: option) ?? 0)
    return (telepathShotOptionIsLook(option) ? 100 : 200) + 1 + index
}

private func telepathShotOption(id: Int32) -> TelepathShotSettings.Option? {
    return TelepathShotSettings.Option.allCases.first(where: { telepathShotOptionId($0) == id })
}

private func telepathShotOptionDeepLink(_ option: TelepathShotSettings.Option) -> String {
    switch option {
    case .theme:
        return telepathRow(deepLink: "shot/theme")
    case .background:
        return telepathRow(deepLink: "shot/background")
    case .frame:
        return telepathRow(deepLink: "shot/frame")
    case .quality:
        return telepathRow(deepLink: "shot/size")
    case .incoming:
        return telepathRow(deepLink: "shot/incoming")
    case .names:
        return telepathRow(deepLink: "shot/names")
    case .userpics:
        return telepathRow(deepLink: "shot/userpics")
    case .replies:
        return telepathRow(deepLink: "shot/replies")
    case .forwards:
        return telepathRow(deepLink: "shot/forwards")
    case .via:
        return telepathRow(deepLink: "shot/via")
    case .linkPreviews:
        return telepathRow(deepLink: "shot/link-previews")
    case .spoilers:
        return telepathRow(deepLink: "shot/spoilers")
    case .buttons:
        return telepathRow(deepLink: "shot/buttons")
    case .reactions:
        return telepathRow(deepLink: "shot/reactions")
    case .comments:
        return telepathRow(deepLink: "shot/comments")
    case .views:
        return telepathRow(deepLink: "shot/views")
    case .time:
        return telepathRow(deepLink: "shot/time")
    case .readMarks:
        return telepathRow(deepLink: "shot/read-marks")
    }
}

private func telepathShotThemeTitle(_ theme: TelepathShotSettings.Theme, strings: PresentationStrings) -> String {
    switch theme {
    case .current:
        return TelepathStrings(strings).shotThemeDefault
    case .dayClassic:
        return strings.Appearance_ThemeCarouselClassic
    case .day:
        return strings.Appearance_ThemeCarouselDay
    case .nightAccent:
        return strings.Appearance_ThemeCarouselTintedNight
    case .night:
        return strings.Appearance_ThemeCarouselNight
    }
}

private func telepathShotSettingsEntries(strings: TelepathStrings, presentationStrings: PresentationStrings) -> [TelepathShotSettingsEntry] {
    let settings = TelepathFlags.shotSettings
    var entries: [TelepathShotSettingsEntry] = []

    entries.append(TelepathShotSettingsEntry(id: telepathShotEnabledId, sectionId: 0, row: .toggle(strings.shotEnabled, TelepathFlags.messageShot), deepLink: telepathRow(deepLink: "shot/enabled")))
    entries.append(TelepathShotSettingsEntry(id: telepathShotEnabledInfoId, sectionId: 0, row: .info(strings.shotEnabledInfo), deepLink: nil))

    entries.append(TelepathShotSettingsEntry(id: telepathShotLookHeaderId, sectionId: 1, row: .header(strings.shotLookHeader), deepLink: nil))
    entries.append(TelepathShotSettingsEntry(id: telepathShotShowHeaderId, sectionId: 2, row: .header(strings.shotShowHeader), deepLink: nil))
    for option in TelepathShotSettings.Option.allCases {
        let row: TelepathShotSettingsRow
        switch option {
        case .theme:
            row = .choice(strings.shotOptionTitle(option), telepathShotThemeTitle(settings.theme, strings: presentationStrings))
        case .quality:
            row = .choice(strings.shotOptionTitle(option), strings.shotMessageSizeTitle(settings.messageSize))
        case .time:
            row = .choice(strings.shotOptionTitle(option), strings.shotTimeValue(settings))
        default:
            row = .toggle(strings.shotOptionTitle(option), settings.isOn(option) ?? false)
        }
        entries.append(TelepathShotSettingsEntry(id: telepathShotOptionId(option), sectionId: telepathShotOptionIsLook(option) ? 1 : 2, row: row, deepLink: telepathShotOptionDeepLink(option)))
    }
    entries.append(TelepathShotSettingsEntry(id: telepathShotShowInfoId, sectionId: 2, row: .info(strings.shotShowInfo), deepLink: nil))

    entries.append(TelepathShotSettingsEntry(id: telepathShotQuickAccessId, sectionId: 3, row: .link(strings.shotQuickAccess), deepLink: telepathRow(deepLink: "shot/sheet")))
    entries.append(TelepathShotSettingsEntry(id: telepathShotQuickAccessInfoId, sectionId: 3, row: .info(strings.shotQuickAccessInfo), deepLink: nil))
    // the options are listed in their own order, looks and contents mixed; the list needs its entries sorted by id.
    return entries.sorted()
}

/// Telepath: the shot's settings page, for the shot sheet's "all shot settings".
public func telepathShotSettingsController(context: AccountContext) -> ViewController {
    return telepathShotSettingsController(context: context, focus: nil)
}

/// Telepath: the shot's settings page. `focus`, a tp://settings link's row.
func telepathShotSettingsController(context: AccountContext, focus: TelepathSettingsFocus?) -> ViewController {
    var pushImpl: ((ViewController) -> Void)?
    var presentImpl: ((ViewController) -> Void)?
    var presentMenuImpl: ((Int32, [TelepathPickerOption]) -> Void)?

    let arguments = TelepathShotSettingsArguments(toggle: { id, value in
        if id == telepathShotEnabledId {
            TelepathFlags.messageShot = value
        } else if let option = telepathShotOption(id: id) {
            TelepathFlags.shotSettings = TelepathFlags.shotSettings.withOption(option, on: value)
        }
    }, select: { id in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = TelepathStrings(presentationData.strings)
        if id == telepathShotQuickAccessId {
            pushImpl?(telepathShotQuickAccessController(context: context))
            return
        }
        guard let option = telepathShotOption(id: id) else {
            return
        }
        let settings = TelepathFlags.shotSettings
        switch option {
        case .theme:
            presentMenuImpl?(id, TelepathShotSettings.Theme.allCases.map { theme in
                return TelepathPickerOption(title: telepathShotThemeTitle(theme, strings: presentationData.strings), isSelected: settings.theme == theme, action: {
                    var updated = TelepathFlags.shotSettings
                    updated.theme = theme
                    TelepathFlags.shotSettings = updated
                })
            })
        case .quality:
            presentMenuImpl?(id, TelepathShotSettings.messageSizeRange.map { size in
                return TelepathPickerOption(title: strings.shotMessageSizeTitle(size), isSelected: settings.messageSize == size, action: {
                    var updated = TelepathFlags.shotSettings
                    updated.messageSize = size
                    TelepathFlags.shotSettings = updated
                })
            })
        case .time:
            presentImpl?(telepathShotTimeSheet(presentationData: presentationData, settings: settings, select: { showTime, showDate in
                var updated = TelepathFlags.shotSettings
                updated.showTime = showTime
                updated.showDate = showDate
                TelepathFlags.shotSettings = updated
            }))
        default:
            break
        }
    })

    // Every setter announces itself on `TelepathFlags.updated`, which rebuilds the page.
    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, flagsUpdated)
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, TelepathShotSettingsArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.shotTitle), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = telepathShotSettingsEntries(strings: strings, presentationStrings: presentationData.strings)
        let scrollToItem = focus?.update(rows: entries.map { $0.deepLink })
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: scrollToItem, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] c in
        controller?.push(c)
    }
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    presentMenuImpl = { [weak controller] id, options in
        guard let controller, let sourceNode = controller.itemNode(forTag: TelepathShotSettingsRowTag(id: id)) as? ItemListDisclosureItemNode else {
            return
        }
        telepathPresentPicker(context: context, controller: controller, sourceNode: sourceNode, options: options)
    }
    focus?.install(in: controller, context: context)
    return controller
}

/// Telepath: which of the shot's options its sheet offers as switches under the preview. The message size is always
/// there.
private func telepathShotQuickAccessController(context: AccountContext) -> ViewController {
    let arguments = TelepathShotSettingsArguments(toggle: { id, value in
        let index = Int(id) - 1
        if index >= 0 && index < TelepathShotSettings.Option.allCases.count {
            TelepathFlags.shotSettings = TelepathFlags.shotSettings.withQuickAccess(TelepathShotSettings.Option.allCases[index], included: value)
        }
    }, select: { _ in
    })

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, flagsUpdated)
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, TelepathShotSettingsArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let settings = TelepathFlags.shotSettings
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.shotQuickAccess), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        var entries: [TelepathShotSettingsEntry] = []
        entries.append(TelepathShotSettingsEntry(id: 0, sectionId: 0, row: .header(strings.shotQuickAccessHeader), deepLink: nil))
        for option in TelepathShotSettings.Option.allCases where option != .quality {
            // One section, so the ids only need to be distinct and in order.
            let id = 1 + Int32(TelepathShotSettings.Option.allCases.firstIndex(of: option) ?? 0)
            entries.append(TelepathShotSettingsEntry(id: id, sectionId: 0, row: .toggle(strings.shotOptionTitle(option), settings.quickAccess.contains(option)), deepLink: nil))
        }
        entries.append(TelepathShotSettingsEntry(id: 1000, sectionId: 0, row: .info(strings.shotQuickAccessInfo), deepLink: nil))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}
