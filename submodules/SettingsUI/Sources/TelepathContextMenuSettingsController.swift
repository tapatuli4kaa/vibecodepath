import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import AppBundle

// telepath: settings ▸ telepath ▸ messages ▸ context menu. every action of a message's menu, with the icon it has there
// (the one telepath settings screen whose rows have icons): turned off it moves into the menu's telepath row, and in edit
// mode the rows are dragged to change the menu's order.

/// The bundle image the message menu draws the action with.
private func telepathContextMenuActionIconName(_ action: TelepathContextMenuAction) -> String {
    switch action {
    case .viewInChat:
        return "Chat/Context Menu/GoToMessage"
    case .addToFavorites:
        return "Chat/Context Menu/Fave"
    case .shareCallStats:
        return "Chat/Context Menu/Forward"
    case .rateCall:
        return "Chat/Context Menu/Rate"
    case .saveTelegramTone:
        return "Chat/Context Menu/DownloadTone"
    case .increaseSpeed:
        return "Chat/Context Menu/Speed"
    case .sendGift:
        return "Chat/Context Menu/Gift"
    case .reply:
        return "Chat/Context Menu/Reply"
    case .sendNow:
        return "Chat/Context Menu/Resend"
    case .editTime:
        return "Chat/Context Menu/Schedule"
    case .copyStickerId:
        return "Chat/Context Menu/Copy"
    case .shot:
        return "TelepathShot"
    case .copy:
        return "Chat/Context Menu/Copy"
    case .translate:
        return "Chat/Context Menu/Translate"
    case .speak:
        return "Chat/Context Menu/Message"
    case .saveMedia:
        return "Chat/Context Menu/Save"
    case .saveToFiles:
        return "Chat/Context Menu/Save"
    case .sendLogs:
        return "Chat/Context Menu/Message"
    case .messageReplies:
        return "Chat/Context Menu/Replies"
    case .edit:
        return "Chat/Context Menu/Edit"
    case .renameFile:
        return "Chat/Context Menu/TagEditName"
    case .editPrice:
        return "Chat/Context Menu/PriceTag"
    case .suggestPost:
        return "Chat/Context Menu/Customize"
    case .unvote:
        return "Chat/Context Menu/Unvote"
    case .addTask:
        return "Chat/Context Menu/AddCircle"
    case .pin:
        return "Chat/Context Menu/Pin"
    case .stopPoll:
        return "Chat/Context Menu/StopPoll"
    case .copyLink:
        return "Chat/Context Menu/Link"
    case .saveGif:
        return "Chat/Context Menu/Save"
    case .editSticker:
        return "Chat/Context Menu/Draw"
    case .viewStickerSet:
        return "Chat/Context Menu/Sticker"
    case .forward:
        return "Chat/Context Menu/Forward"
    case .hideForwardName:
        return "Chat/Context Menu/Forward"
    case .saveToCloud:
        return "Chat/Context Menu/Fave"
    case .telepath:
        return "Chat/Context Menu/TelepathLogo"
    case .selectFromUser:
        return "Chat/Context Menu/SelectAll"
    case .report:
        return "Chat/Context Menu/Report"
    case .restrict:
        return "Chat/Context Menu/Restrict"
    case .statistics:
        return "Chat/Context Menu/Statistics"
    case .pollStats:
        return "Chat/Context Menu/Statistics"
    case .factCheck:
        return "Chat/Context Menu/FactCheck"
    case .viewInChannel:
        return "Chat/Context Menu/GoToMessage"
    case .delete:
        return "Chat/Context Menu/Delete"
    case .select:
        return "Chat/Context Menu/Select"
    }
}

private final class TelepathContextMenuSettingsArguments {
    let update: (TelepathContextMenuAction, Bool) -> Void

    init(update: @escaping (TelepathContextMenuAction, Bool) -> Void) {
        self.update = update
    }
}

private enum TelepathContextMenuSettingsEntry: ItemListNodeEntry {
    case header(String)
    /// The action's place in the menu, the action, its title, whether it is in the menu itself, whether edit mode is on.
    case action(Int, TelepathContextMenuAction, String, Bool, Bool)
    case footer(String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case let .action(_, action, _, _, _):
            return Int32(TelepathContextMenuAction.allCases.firstIndex(of: action) ?? 0) + 1
        case .footer:
            return 10000
        }
    }

    private var sortIndex: Int {
        switch self {
        case .header:
            return -1
        case let .action(index, _, _, _, _):
            return index
        case .footer:
            return 10000
        }
    }

    static func ==(lhs: TelepathContextMenuSettingsEntry, rhs: TelepathContextMenuSettingsEntry) -> Bool {
        switch lhs {
        case let .header(lhsText):
            if case let .header(rhsText) = rhs {
                return lhsText == rhsText
            }
            return false
        case let .action(lhsIndex, lhsAction, lhsTitle, lhsValue, lhsEditing):
            if case let .action(rhsIndex, rhsAction, rhsTitle, rhsValue, rhsEditing) = rhs {
                return lhsIndex == rhsIndex && lhsAction == rhsAction && lhsTitle == rhsTitle && lhsValue == rhsValue && lhsEditing == rhsEditing
            }
            return false
        case let .footer(lhsText):
            if case let .footer(rhsText) = rhs {
                return lhsText == rhsText
            }
            return false
        }
    }

    static func <(lhs: TelepathContextMenuSettingsEntry, rhs: TelepathContextMenuSettingsEntry) -> Bool {
        return lhs.sortIndex < rhs.sortIndex
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathContextMenuSettingsArguments
        switch self {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .action(_, action, title, value, editing):
            let icon = generateTintedImage(image: UIImage(bundleImageName: telepathContextMenuActionIconName(action)), color: presentationData.theme.list.itemAccentColor)
            return TelepathContextMenuActionItem(presentationData: presentationData, icon: icon, title: title, value: value, enabled: action.canHide, displaySwitch: !editing && action != .telepath, displayReorderControl: editing && action.canMove, sectionId: self.section, updated: { value in
                arguments.update(action, value)
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// Telepath: settings ▸ telepath ▸ messages ▸ context menu. `focus`, a tp://settings link's row (the screen names none
/// of its own).
func telepathContextMenuSettingsController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    let editing = ValuePromise<Bool>(false, ignoreRepeated: true)
    let arguments = TelepathContextMenuSettingsArguments(update: { action, value in
        TelepathFlags.setContextMenuShows(action, value)
    })

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, flagsUpdated, editing.get())
    |> map { presentationData, _, isEditing -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = TelepathStrings(presentationData.strings)

        var entries: [TelepathContextMenuSettingsEntry] = [.header(strings.contextMenuActionsHeader)]
        for (index, action) in TelepathContextMenuAction.ordered(TelepathFlags.contextMenuOrder).enumerated() {
            // the shot has its own option; while it is off the menu has no such action.
            if action == .shot && !TelepathFlags.messageShot {
                continue
            }
            entries.append(.action(index, action, strings.contextMenuActionTitle(action, strings: presentationData.strings), TelepathFlags.contextMenuShows(action), isEditing))
        }
        entries.append(.footer(strings.contextMenuActionsInfo))

        let editButton = ItemListNavigationButton(content: .text(isEditing ? presentationData.strings.Common_Done : presentationData.strings.Common_Edit), style: isEditing ? .bold : .regular, enabled: true, action: {
            editing.set(!isEditing)
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.contextMenuSettings), leftNavigationButton: nil, rightNavigationButton: editButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.setReorderEntry({ (fromIndex: Int, toIndex: Int, entries: [TelepathContextMenuSettingsEntry]) -> Signal<Bool, NoError> in
        guard entries.indices.contains(fromIndex), entries.indices.contains(toIndex) else {
            return .single(false)
        }
        guard case let .action(_, source, _, _, isEditing) = entries[fromIndex], isEditing, source.canMove else {
            return .single(false)
        }
        guard case let .action(_, target, _, _, _) = entries[toIndex], target.canMove else {
            return .single(false)
        }
        // only the actions the screen shows trade places; one it hides (the shot while it is off) keeps its own.
        var order = TelepathContextMenuAction.ordered(TelepathFlags.contextMenuOrder)
        let shown = Set(entries.compactMap { entry -> TelepathContextMenuAction? in
            if case let .action(_, action, _, _, _) = entry {
                return action
            }
            return nil
        })
        let slots = order.indices.filter { order[$0].canMove && shown.contains(order[$0]) }
        var movable = slots.map { order[$0] }
        guard let sourceIndex = movable.firstIndex(of: source), let targetIndex = movable.firstIndex(of: target) else {
            return .single(false)
        }
        movable.remove(at: sourceIndex)
        movable.insert(source, at: targetIndex)
        for (slot, action) in zip(slots, movable) {
            order[slot] = action
        }
        TelepathFlags.contextMenuOrder = order.map(\.rawValue)
        return .single(true)
    })
    focus?.install(in: controller, context: context)
    return controller
}
