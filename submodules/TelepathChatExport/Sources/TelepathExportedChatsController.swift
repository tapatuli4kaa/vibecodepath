import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import AvatarNode
import ItemListUI
import ItemListPeerItem
import ContextUI

// telepath: telepath ▸ messages ▸ exported chats: the finished chat exports, opened in a viewer, shared or sent as a
// zip, deleted; several at once in editing mode.

private struct TelepathExportedChatsState: Equatable {
    var editing: Bool = false
    var selectedIds: Set<String> = Set()
}

private final class TelepathExportedChatsArguments {
    let context: AccountContext
    let open: (TelepathExportedChat) -> Void
    let openContextMenu: (TelepathExportedChat, ASDisplayNode, ContextGesture?) -> Void
    let toggleSelection: (String) -> Void
    let shareSelected: () -> Void
    let sendSelected: () -> Void
    let deleteSelected: () -> Void

    init(
        context: AccountContext,
        open: @escaping (TelepathExportedChat) -> Void,
        openContextMenu: @escaping (TelepathExportedChat, ASDisplayNode, ContextGesture?) -> Void,
        toggleSelection: @escaping (String) -> Void,
        shareSelected: @escaping () -> Void,
        sendSelected: @escaping () -> Void,
        deleteSelected: @escaping () -> Void
    ) {
        self.context = context
        self.open = open
        self.openContextMenu = openContextMenu
        self.toggleSelection = toggleSelection
        self.shareSelected = shareSelected
        self.sendSelected = sendSelected
        self.deleteSelected = deleteSelected
    }
}

private enum TelepathExportedChatsSection: Int32 {
    case items
    case actions
}

private enum TelepathExportedChatsEntry: ItemListNodeEntry {
    case empty(String)
    case item(index: Int, entry: TelepathExportedChat, peer: EnginePeer, subtitle: String, isSavedMessages: Bool, editing: Bool, selected: Bool)
    case shareSelected(Int)
    case sendSelected(Int)
    case deleteSelected(Int)

    var section: ItemListSectionId {
        switch self {
        case .empty, .item:
            return TelepathExportedChatsSection.items.rawValue
        case .shareSelected, .sendSelected, .deleteSelected:
            return TelepathExportedChatsSection.actions.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .empty:
            return 0
        case let .item(index, _, _, _, _, _, _):
            return 1000 + Int32(index)
        case .shareSelected:
            return 2_000_000
        case .sendSelected:
            return 2_000_001
        case .deleteSelected:
            return 2_000_002
        }
    }

    static func ==(lhs: TelepathExportedChatsEntry, rhs: TelepathExportedChatsEntry) -> Bool {
        switch lhs {
        case let .empty(lhsText):
            if case let .empty(rhsText) = rhs {
                return lhsText == rhsText
            }
            return false
        case let .item(lhsIndex, lhsEntry, lhsPeer, lhsSubtitle, lhsIsSavedMessages, lhsEditing, lhsSelected):
            if case let .item(rhsIndex, rhsEntry, rhsPeer, rhsSubtitle, rhsIsSavedMessages, rhsEditing, rhsSelected) = rhs {
                return lhsIndex == rhsIndex && lhsEntry == rhsEntry && lhsPeer == rhsPeer && lhsSubtitle == rhsSubtitle && lhsIsSavedMessages == rhsIsSavedMessages && lhsEditing == rhsEditing && lhsSelected == rhsSelected
            }
            return false
        case let .shareSelected(lhsCount):
            if case let .shareSelected(rhsCount) = rhs {
                return lhsCount == rhsCount
            }
            return false
        case let .sendSelected(lhsCount):
            if case let .sendSelected(rhsCount) = rhs {
                return lhsCount == rhsCount
            }
            return false
        case let .deleteSelected(lhsCount):
            if case let .deleteSelected(rhsCount) = rhs {
                return lhsCount == rhsCount
            }
            return false
        }
    }

    static func <(lhs: TelepathExportedChatsEntry, rhs: TelepathExportedChatsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathExportedChatsArguments
        switch self {
        case let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .item(_, entry, peer, subtitle, isSavedMessages, editing, selected):
            return ItemListPeerItem(
                presentationData: presentationData,
                systemStyle: .glass,
                dateTimeFormat: presentationData.dateTimeFormat,
                nameDisplayOrder: presentationData.nameDisplayOrder,
                context: arguments.context,
                peer: peer,
                height: .peerList,
                customAvatarIcon: isSavedMessages ? generateAvatarImage(size: CGSize(width: 40.0, height: 40.0), icon: savedMessagesIcon, iconScale: 0.5, color: .blue) : nil,
                presence: nil,
                text: .text(subtitle, .secondary),
                label: .none,
                editing: ItemListPeerItemEditing(editable: false, editing: false, revealed: false),
                switchValue: editing ? ItemListPeerItemSwitch(value: selected, style: .leftCheck, isEnabled: true) : nil,
                enabled: true,
                selectable: true,
                sectionId: self.section,
                action: {
                    if editing {
                        arguments.toggleSelection(entry.id)
                    } else {
                        arguments.open(entry)
                    }
                },
                setPeerIdWithRevealedOptions: { _, _ in },
                removePeer: { _ in },
                contextAction: editing ? nil : { node, gesture in
                    arguments.openContextMenu(entry, node, gesture)
                }
            )
        case let .shareSelected(count):
            let strings = TelepathStrings(arguments.context.sharedContext.currentPresentationData.with { $0 }.strings)
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: strings.exportedShareSelected(count), kind: count > 0 ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.shareSelected()
            })
        case let .sendSelected(count):
            let strings = TelepathStrings(arguments.context.sharedContext.currentPresentationData.with { $0 }.strings)
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: strings.exportedSendSelected(count), kind: count > 0 ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.sendSelected()
            })
        case let .deleteSelected(count):
            let strings = TelepathStrings(arguments.context.sharedContext.currentPresentationData.with { $0 }.strings)
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: strings.exportedDeleteSelected(count), kind: count > 0 ? .destructive : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.deleteSelected()
            })
        }
    }
}

private func telepathExportedChatsSubtitle(entry: TelepathExportedChat, presentationData: PresentationData) -> String {
    let dateFormatter = DateFormatter()
    dateFormatter.locale = Locale.current
    dateFormatter.dateStyle = .medium
    dateFormatter.timeStyle = .medium
    let dateString = dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(entry.date)))
    let sizeString = dataSizeString(entry.size, formatting: DataSizeStringFormatting(strings: presentationData.strings, decimalSeparator: presentationData.dateTimeFormat.decimalSeparator))
    return "\(dateString) · \(sizeString)"
}

private func telepathExportedChatsPlaceholderPeer(entry: TelepathExportedChat, title: String? = nil, fallbackTitle: String) -> EnginePeer {
    let user = TelegramUser(
        id: EnginePeer.Id(entry.peerId),
        accessHash: nil,
        firstName: (title ?? entry.title).isEmpty ? fallbackTitle : (title ?? entry.title),
        lastName: nil,
        username: nil,
        phone: nil,
        photo: [],
        botInfo: nil,
        restrictionInfo: nil,
        flags: [],
        emojiStatus: nil,
        usernames: [],
        storiesHidden: nil,
        nameColor: nil,
        backgroundEmojiId: nil,
        profileColor: nil,
        profileBackgroundEmojiId: nil,
        subscriberCount: nil,
        verificationIconFileId: nil
    )
    return EnginePeer.user(user)
}

public func telepathExportedChatsController(context: AccountContext) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?
    var presentInGlobalOverlayImpl: ((ViewController) -> Void)?
    var getControllerImpl: (() -> ViewController?)?

    let stateValue = Atomic<TelepathExportedChatsState>(value: TelepathExportedChatsState())
    let statePromise = ValuePromise<TelepathExportedChatsState>(TelepathExportedChatsState(), ignoreRepeated: true)
    let updateState: ((TelepathExportedChatsState) -> TelepathExportedChatsState) -> Void = { f in
        statePromise.set(stateValue.modify(f))
    }

    let reloadPromise = ValuePromise<Bool>(true, ignoreRepeated: false)
    var reloadToken = true

    let reload: () -> Void = {
        reloadToken.toggle()
        reloadPromise.set(reloadToken)
    }

    let selectedEntries: () -> [TelepathExportedChat] = {
        let selected = stateValue.with { $0.selectedIds }
        return TelepathExportedChatsStore.shared.list().filter { selected.contains($0.id) }
    }

    let arguments = TelepathExportedChatsArguments(
        context: context,
        open: { entry in
            pushControllerImpl?(TelepathExportedChatViewController(context: context, entry: entry))
        },
        openContextMenu: { entry, sourceNode, gesture in
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let strings = TelepathStrings(presentationData.strings)
            var items: [ContextMenuItem] = []

            items.append(.action(ContextMenuActionItem(text: strings.exportedShare, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Share"), color: theme.contextMenu.primaryColor)
            }, action: { _, f in
                f(.dismissWithoutContent)
                if let controller = getControllerImpl?() {
                    telepathShareExportedChatFile(context: context, entry: entry, from: controller)
                }
            })))

            items.append(.action(ContextMenuActionItem(text: strings.exportedSend, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Forward"), color: theme.contextMenu.primaryColor)
            }, action: { _, f in
                f(.dismissWithoutContent)
                if let controller = getControllerImpl?() {
                    telepathSendExportedChatFile(context: context, entry: entry, from: controller)
                }
            })))

            items.append(.action(ContextMenuActionItem(text: presentationData.strings.Common_Delete, textColor: .destructive, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.contextMenu.destructiveColor)
            }, action: { _, f in
                f(.dismissWithoutContent)
                TelepathExportedChatsStore.shared.remove(id: entry.id)
                reload()
            })))

            guard let controller = getControllerImpl?() else {
                gesture?.cancel()
                return
            }
            let contextController = makeContextController(
                presentationData: presentationData,
                source: .reference(TelepathExportedChatsContextReferenceContentSource(controller: controller, sourceNode: sourceNode)),
                items: .single(ContextController.Items(content: .list(items))),
                gesture: gesture
            )
            presentInGlobalOverlayImpl?(contextController)
        },
        toggleSelection: { id in
            updateState { current in
                var current = current
                if current.selectedIds.contains(id) {
                    current.selectedIds.remove(id)
                } else {
                    current.selectedIds.insert(id)
                }
                return current
            }
        },
        shareSelected: {
            guard let controller = getControllerImpl?() else {
                return
            }
            telepathPrepareExportedChatZips(context: context, entries: selectedEntries(), from: controller, completion: { [weak controller] files in
                guard !files.isEmpty, let controller else {
                    return
                }
                telepathPresentActivityController(context: context, urls: files.map { $0.url }, from: controller)
            })
        },
        sendSelected: {
            guard let controller = getControllerImpl?() else {
                return
            }
            telepathPrepareExportedChatZips(context: context, entries: selectedEntries(), from: controller, completion: { files in
                telepathSendLocalFilesToChat(context: context, files: files.map { (path: $0.url.path, fileName: $0.fileName, mimeType: "application/zip") }, from: controller)
            })
        },
        deleteSelected: {
            for entry in selectedEntries() {
                TelepathExportedChatsStore.shared.remove(id: entry.id)
            }
            updateState { current in
                var current = current
                current.selectedIds = Set()
                current.editing = false
                return current
            }
            reload()
        }
    )

    let dataSignal: Signal<[TelepathExportedChat], NoError> = reloadPromise.get()
    |> mapToSignal { _ -> Signal<[TelepathExportedChat], NoError> in
        return Signal { subscriber in
            let list = TelepathExportedChatsStore.shared.list()
            subscriber.putNext(list)
            subscriber.putCompletion()
            return EmptyDisposable
        }
        |> runOn(Queue.concurrentDefaultQueue())
        |> deliverOnMainQueue
    }

    let peersSignal: Signal<([TelepathExportedChat], [Int64: EnginePeer]), NoError> = dataSignal
    |> mapToSignal { exports -> Signal<([TelepathExportedChat], [Int64: EnginePeer]), NoError> in
        if exports.isEmpty {
            return .single((exports, [:]))
        }
        let peerIds = exports.map { EnginePeer.Id($0.peerId) }
        return context.engine.data.get(EngineDataList(peerIds.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
        |> map { peers -> ([TelepathExportedChat], [Int64: EnginePeer]) in
            var dict: [Int64: EnginePeer] = [:]
            for (index, peer) in peers.enumerated() {
                if let peer {
                    dict[peerIds[index].toInt64()] = peer
                }
            }
            return (exports, dict)
        }
    }

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        peersSignal,
        statePromise.get()
    )
    |> map { presentationData, data, state -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let (exports, peers) = data
        let strings = TelepathStrings(presentationData.strings)

        var entries: [TelepathExportedChatsEntry] = []
        if exports.isEmpty {
            entries.append(.empty(strings.exportedEmpty))
        } else {
            for (index, entry) in exports.enumerated() {
                let isSavedMessages = entry.isSavedMessages
                let peer: EnginePeer
                if isSavedMessages {
                    peer = telepathExportedChatsPlaceholderPeer(entry: entry, title: presentationData.strings.DialogList_SavedMessages, fallbackTitle: strings.exportedChatFallbackTitle)
                } else {
                    peer = peers[entry.peerId] ?? telepathExportedChatsPlaceholderPeer(entry: entry, fallbackTitle: strings.exportedChatFallbackTitle)
                }
                let subtitle = telepathExportedChatsSubtitle(entry: entry, presentationData: presentationData)
                entries.append(.item(index: index, entry: entry, peer: peer, subtitle: subtitle, isSavedMessages: isSavedMessages, editing: state.editing, selected: state.selectedIds.contains(entry.id)))
            }
            if state.editing {
                entries.append(.shareSelected(state.selectedIds.count))
                entries.append(.sendSelected(state.selectedIds.count))
                entries.append(.deleteSelected(state.selectedIds.count))
            }
        }

        var rightNavigationButton: ItemListNavigationButton?
        if !exports.isEmpty {
            if state.editing {
                rightNavigationButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Done), style: .bold, enabled: true, action: {
                    updateState { current in
                        var current = current
                        current.editing = false
                        current.selectedIds = Set()
                        return current
                    }
                })
            } else {
                rightNavigationButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Edit), style: .regular, enabled: true, action: {
                    updateState { current in
                        var current = current
                        current.editing = true
                        return current
                    }
                })
            }
        }

        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(strings.exportedChatsTitle),
            leftNavigationButton: nil,
            rightNavigationButton: rightNavigationButton,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back),
            animateChanges: false
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: entries,
            style: .blocks,
            animateChanges: true
        )
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    presentInGlobalOverlayImpl = { [weak controller] c in
        controller?.presentInGlobalOverlay(c, with: nil)
    }
    getControllerImpl = { [weak controller] in
        return controller
    }
    return controller
}

private final class TelepathExportedChatsContextReferenceContentSource: ContextReferenceContentSource {
    private let controller: ViewController
    private let sourceNode: ASDisplayNode

    init(controller: ViewController, sourceNode: ASDisplayNode) {
        self.controller = controller
        self.sourceNode = sourceNode
    }

    func transitionInfo() -> ContextControllerReferenceViewInfo? {
        return ContextControllerReferenceViewInfo(referenceView: self.sourceNode.view, contentAreaInScreenSpace: UIScreen.main.bounds)
    }
}
