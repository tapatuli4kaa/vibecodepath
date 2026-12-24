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

// telepath: settings ▸ telepath ▸ messages ▸ context menu. every action of a message's menu, each with the icon it has
// there (the one telepath settings screen whose rows have icons), in two parts: the ones in the menu itself and, under a
// divider, the ones its telepath row opens. in edit mode the rows are dragged to change the order; the ones telepath
// adds can also cross the divider, telegram's own cannot.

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

private enum TelepathContextMenuSettingsEntry: ItemListNodeEntry {
    case menuHeader(String)
    /// The action's place on the page, the action, its title, whether the telepath row's list has it, whether edit mode
    /// is on.
    case action(Int, TelepathContextMenuAction, String, Bool, Bool)
    /// The divider: the actions under it are in the telepath row's list.
    case listHeader(Int, String)
    case footer(String)

    var section: ItemListSectionId {
        switch self {
        case .menuHeader:
            return 0
        case let .action(_, _, _, isInList, _):
            return isInList ? 1 : 0
        case .listHeader, .footer:
            return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .menuHeader:
            return 0
        case let .action(_, action, _, _, _):
            return Int32(TelepathContextMenuAction.allCases.firstIndex(of: action) ?? 0) + 1
        case .listHeader:
            return 9999
        case .footer:
            return 10000
        }
    }

    private var sortIndex: Int {
        switch self {
        case .menuHeader:
            return -1
        case let .action(index, _, _, _, _):
            return index
        case let .listHeader(index, _):
            return index
        case .footer:
            return 10000
        }
    }

    static func <(lhs: TelepathContextMenuSettingsEntry, rhs: TelepathContextMenuSettingsEntry) -> Bool {
        return lhs.sortIndex < rhs.sortIndex
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self {
        case let .menuHeader(text), let .listHeader(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .action(_, action, title, _, isEditing):
            let icon = generateTintedImage(image: UIImage(bundleImageName: telepathContextMenuActionIconName(action)), color: presentationData.theme.list.itemAccentColor)
            return TelepathContextMenuActionItem(presentationData: presentationData, icon: icon, title: title, displayReorderControl: isEditing, sectionId: self.section)
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// Telepath: settings ▸ telepath ▸ messages ▸ context menu. `focus`, a tp://settings link's row (the screen names none
/// of its own).
func telepathContextMenuSettingsController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    let editing = ValuePromise<Bool>(false, ignoreRepeated: true)

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, flagsUpdated, editing.get())
    |> map { presentationData, _, isEditing -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = TelepathStrings(presentationData.strings)

        // the shot has its own option; while it is off the menu has no such action.
        let actions = TelepathContextMenuAction.ordered(TelepathFlags.contextMenuOrder).filter { action in
            return action != .telepath && (action != .shot || TelepathFlags.messageShot)
        }
        var entries: [TelepathContextMenuSettingsEntry] = [.menuHeader(strings.contextMenuInMenuHeader)]
        var index = 0
        for action in actions where TelepathFlags.contextMenuShows(action) {
            entries.append(.action(index, action, strings.contextMenuActionTitle(action, strings: presentationData.strings), false, isEditing))
            index += 1
        }
        entries.append(.listHeader(index, strings.contextMenuInListHeader))
        index += 1
        for action in actions where !TelepathFlags.contextMenuShows(action) {
            entries.append(.action(index, action, strings.contextMenuActionTitle(action, strings: presentationData.strings), true, isEditing))
            index += 1
        }
        entries.append(.footer(strings.contextMenuActionsInfo))

        let editButton = ItemListNavigationButton(content: .text(isEditing ? presentationData.strings.Common_Done : presentationData.strings.Common_Edit), style: isEditing ? .bold : .regular, enabled: true, action: {
            editing.set(!isEditing)
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.contextMenuSettings), leftNavigationButton: nil, rightNavigationButton: editButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, 0))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.setReorderEntry({ (fromIndex: Int, toIndex: Int, entries: [TelepathContextMenuSettingsEntry]) -> Signal<Bool, NoError> in
        // the first header and the footer keep their places; the divider can be crossed.
        guard entries.indices.contains(fromIndex), toIndex > 0, toIndex < entries.count - 1, fromIndex != toIndex else {
            return .single(false)
        }
        guard case let .action(_, _, _, _, isEditing) = entries[fromIndex], isEditing else {
            return .single(false)
        }
        var moved = entries
        let entry = moved.remove(at: fromIndex)
        moved.insert(entry, at: toIndex)

        var menu: [TelepathContextMenuAction] = []
        var list: [TelepathContextMenuAction] = []
        var isInList = false
        for entry in moved {
            switch entry {
            case .menuHeader, .footer:
                break
            case .listHeader:
                isInList = true
            case let .action(_, action, _, _, _):
                if isInList {
                    // telegram's own actions stay in the menu.
                    if !action.canHide {
                        return .single(false)
                    }
                    list.append(action)
                } else {
                    menu.append(action)
                }
            }
        }
        TelepathFlags.setContextMenuArrangement(menu: menu, list: list)
        return .single(true)
    })
    focus?.install(in: controller, context: context)
    return controller
}
