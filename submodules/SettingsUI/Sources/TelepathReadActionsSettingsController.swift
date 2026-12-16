import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext

// telepath: settings ▸ telepath ▸ messages ▸ read actions: which read actions the chat list's menus offer. rows have no
// icons.

private enum TelepathReadActionsRow: Equatable {
    case header(String)
    case toggle(String, Bool)
    case info(String)
}

private enum TelepathReadActionsRowId: Int32 {
    case chatListHeader = 0
    case mentions
    case reactions
    case chatInfo
    case allChats = 100
    case allChatsInfo
}

private struct TelepathReadActionsEntry: ItemListNodeEntry {
    let id: Int32
    let sectionId: Int32
    let row: TelepathReadActionsRow

    var section: ItemListSectionId {
        return self.sectionId
    }

    var stableId: Int32 {
        return self.id
    }

    /// the row's name in a tp://settings link.
    var deepLink: String? {
        guard let rowId = TelepathReadActionsRowId(rawValue: self.id) else {
            return nil
        }
        switch rowId {
        case .chatListHeader, .chatInfo, .allChatsInfo:
            return nil
        case .mentions:
            return telepathRow(deepLink: "read-actions/mentions")
        case .reactions:
            return telepathRow(deepLink: "read-actions/reactions")
        case .allChats:
            return telepathRow(deepLink: "read-actions/all-chats")
        }
    }

    static func <(lhs: TelepathReadActionsEntry, rhs: TelepathReadActionsEntry) -> Bool {
        return lhs.id < rhs.id
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathReadActionsArguments
        let id = self.id
        switch self.row {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(id, value)
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private final class TelepathReadActionsArguments {
    let toggle: (Int32, Bool) -> Void

    init(toggle: @escaping (Int32, Bool) -> Void) {
        self.toggle = toggle
    }
}

private func telepathReadActionsEntries(strings: TelepathStrings) -> [TelepathReadActionsEntry] {
    var entries: [TelepathReadActionsEntry] = []
    func add(_ id: TelepathReadActionsRowId, section: Int32, _ row: TelepathReadActionsRow) {
        entries.append(TelepathReadActionsEntry(id: id.rawValue, sectionId: section, row: row))
    }

    add(.chatListHeader, section: 0, .header(strings.readActionsChatListHeader))
    add(.mentions, section: 0, .toggle(strings.readActionsMentions, TelepathFlags.readActionsMentions))
    add(.reactions, section: 0, .toggle(strings.readActionsReactions, TelepathFlags.readActionsReactions))
    add(.chatInfo, section: 0, .info(strings.readActionsChatInfo))

    add(.allChats, section: 1, .toggle(strings.readActionsAllChats, TelepathFlags.readActionsAllChats))
    add(.allChatsInfo, section: 1, .info(strings.readActionsAllChatsInfo))
    return entries
}

/// telepath: the read actions page. `focus`, a tp://settings link's row.
func telepathReadActionsSettingsController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    let arguments = TelepathReadActionsArguments(toggle: { id, value in
        switch TelepathReadActionsRowId(rawValue: id) {
        case .mentions?:
            TelepathFlags.readActionsMentions = value
        case .reactions?:
            TelepathFlags.readActionsReactions = value
        case .allChats?:
            TelepathFlags.readActionsAllChats = value
        default:
            break
        }
    })

    // every setter announces itself on `TelepathFlags.updated`, which rebuilds the page.
    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, flagsUpdated)
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, TelepathReadActionsArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.readActions), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = telepathReadActionsEntries(strings: strings)
        let scrollToItem = focus?.update(rows: entries.map { $0.deepLink })
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: scrollToItem, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    focus?.install(in: controller, context: context)
    return controller
}
