import AccountContext
import ChatTimerScreen
import Display
import Foundation
import ItemListPeerItem
import ItemListUI
import PresentationDataUtils
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import UIKit

// telepath: the chat export's sheet: which topics of a forum, which media, the media limit and the dates.

private enum TelepathChatExportMediaCategory: Int32 {
    case photos
    case videos
    case voiceMessages
    case videoMessages
    case stickers
    case gifs
    case files
}

private final class TelepathChatExportSettingsArguments {
    let context: AccountContext
    let updateMedia: (TelepathChatExportMediaCategory, Bool) -> Void
    let updateMediaSize: (Int64) -> Void
    let selectDate: (Bool) -> Void
    let toggleAllTopics: () -> Void
    let toggleTopic: (Int64) -> Void

    init(
        context: AccountContext,
        updateMedia: @escaping (TelepathChatExportMediaCategory, Bool) -> Void,
        updateMediaSize: @escaping (Int64) -> Void,
        selectDate: @escaping (Bool) -> Void,
        toggleAllTopics: @escaping () -> Void,
        toggleTopic: @escaping (Int64) -> Void
    ) {
        self.context = context
        self.updateMedia = updateMedia
        self.updateMediaSize = updateMediaSize
        self.selectDate = selectDate
        self.toggleAllTopics = toggleAllTopics
        self.toggleTopic = toggleTopic
    }
}

private enum TelepathChatExportSettingsSection: Int32 {
    case topics
    case media
    case size
    case dates
}

private enum TelepathChatExportSettingsEntry: ItemListNodeEntry {
    case topicsHeader(String, String?)
    case topic(index: Int32, peer: EnginePeer, topic: TelepathChatExportTopic, checked: Bool)
    case topicsLoading(String)
    case topicsFooter(String)
    case mediaHeader(String)
    case media(TelepathChatExportMediaCategory, String, Bool)
    case sizeHeader(String)
    case size(Int64)
    case sizeFooter(String)
    case datesHeader(String)
    case date(Bool, String, String)

    var section: ItemListSectionId {
        switch self {
        case .topicsHeader, .topic, .topicsLoading, .topicsFooter:
            return TelepathChatExportSettingsSection.topics.rawValue
        case .mediaHeader, .media:
            return TelepathChatExportSettingsSection.media.rawValue
        case .sizeHeader, .size, .sizeFooter:
            return TelepathChatExportSettingsSection.size.rawValue
        case .datesHeader, .date:
            return TelepathChatExportSettingsSection.dates.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .topicsHeader:
            return -100_000
        case .topicsLoading:
            return -99_998
        case let .topic(index, _, _, _):
            return -99_000 + index
        case .topicsFooter:
            return -1
        case .mediaHeader:
            return 0
        case let .media(category, _, _):
            return 1 + category.rawValue
        case .sizeHeader:
            return 20
        case .size:
            return 21
        case .sizeFooter:
            return 22
        case .datesHeader:
            return 30
        case let .date(isFrom, _, _):
            return isFrom ? 31 : 32
        }
    }

    static func <(lhs: TelepathChatExportSettingsEntry, rhs: TelepathChatExportSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathChatExportSettingsArguments
        switch self {
        case let .topicsHeader(text, actionText):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, actionText: actionText, action: actionText == nil ? nil : {
                arguments.toggleAllTopics()
            }, sectionId: self.section)
        case let .topic(_, peer, topic, checked):
            // the forum's own topic row: draws the topic's real icon (custom emoji or the coloured
            // bubble) and puts the check on the left, clear of it.
            return ItemListPeerItem(
                presentationData: presentationData,
                systemStyle: .glass,
                dateTimeFormat: PresentationDateTimeFormat(),
                nameDisplayOrder: presentationData.nameDisplayOrder,
                context: arguments.context,
                peer: peer,
                threadInfo: EngineMessageHistoryThread.Info(title: topic.title, icon: topic.iconFileId, iconColor: topic.iconColor),
                height: .generic,
                presence: nil,
                text: .none,
                label: .none,
                editing: ItemListPeerItemEditing(editable: false, editing: false, revealed: false),
                switchValue: ItemListPeerItemSwitch(value: checked, style: .leftCheck),
                enabled: true,
                selectable: true,
                highlightable: false,
                sectionId: self.section,
                action: {
                    arguments.toggleTopic(topic.id)
                },
                setPeerIdWithRevealedOptions: { _, _ in
                },
                removePeer: { _ in
                }
            )
        case let .topicsLoading(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .topicsFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .mediaHeader(text):
            return ItemListSectionHeaderItem(
                presentationData: presentationData,
                text: text,
                sectionId: self.section
            )
        case let .media(category, title, value):
            return ItemListSwitchItem(
                presentationData: presentationData,
                systemStyle: .glass,
                title: title,
                value: value,
                sectionId: self.section,
                style: .blocks,
                updated: { value in
                    arguments.updateMedia(category, value)
                }
            )
        case let .sizeHeader(text):
            return ItemListSectionHeaderItem(
                presentationData: presentationData,
                text: text,
                sectionId: self.section
            )
        case let .size(value):
            return TelepathChatExportSizeLimitItem(
                theme: presentationData.theme,
                strings: presentationData.strings,
                systemStyle: .glass,
                decimalSeparator: presentationData.dateTimeFormat.decimalSeparator,
                value: value,
                sectionId: self.section,
                updated: { value in
                    arguments.updateMediaSize(value)
                }
            )
        case let .datesHeader(title):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: title, sectionId: self.section)
        case let .date(isFrom, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.selectDate(isFrom)
            })
        case let .sizeFooter(text):
            return ItemListTextItem(
                presentationData: presentationData,
                text: .plain(text),
                sectionId: self.section
            )
        }
    }
}

private func telepathChatExportSettingsEntries(
    configuration: TelepathChatExportConfiguration,
    presentationData: PresentationData,
    forumPeer: EnginePeer?,
    isForum: Bool,
    topics: [TelepathChatExportTopic]?
) -> [TelepathChatExportSettingsEntry] {
    let strings = TelepathStrings(presentationData.strings)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: strings.isRussian ? "ru" : "en")
    formatter.dateStyle = .medium
    formatter.timeStyle = .medium
    var entries: [TelepathChatExportSettingsEntry] = []
    if isForum {
        let actionText: String?
        if let topics, !topics.isEmpty {
            actionText = configuration.topicIds == nil ? strings.exportDeselectAll : strings.exportSelectAll
        } else {
            actionText = nil
        }
        entries.append(.topicsHeader(strings.exportTopicsHeader, actionText))
        if let topics, let forumPeer {
            for (index, topic) in topics.prefix(900).enumerated() {
                let checked = configuration.topicIds?.contains(topic.id) ?? true
                entries.append(.topic(index: Int32(index), peer: forumPeer, topic: topic, checked: checked))
            }
        } else {
            entries.append(.topicsLoading(strings.exportTopicsLoading))
        }
        entries.append(.topicsFooter(strings.exportTopicsFooter))
    }
    return entries + [
        .mediaHeader(strings.exportMediaHeader),
        .media(.photos, strings.exportPhotos, configuration.includePhotos),
        .media(.videos, strings.exportVideos, configuration.includeVideos),
        .media(.voiceMessages, strings.exportVoiceMessages, configuration.includeVoiceMessages),
        .media(.videoMessages, strings.exportVideoMessages, configuration.includeVideoMessages),
        .media(.stickers, strings.exportStickers, configuration.includeStickers),
        .media(.gifs, strings.exportGifs, configuration.includeGifs),
        .media(.files, strings.exportFiles, configuration.includeFiles),
        .sizeHeader(strings.exportSizeHeader),
        .size(configuration.mediaSizeLimit),
        .sizeFooter(strings.exportSizeFooter),
        .datesHeader(strings.exportDatesHeader),
        .date(true, strings.exportFromDate, configuration.fromDate.map { formatter.string(from: $0) } ?? strings.exportBeginning),
        .date(false, strings.exportToDate, configuration.toDate.map { formatter.string(from: $0) } ?? strings.exportNow)
    ]
}

/// `forumPeerId` turns on the topic picker; the topics are loaded from the server.
public func telepathChatExportSettingsController(
    context: AccountContext,
    forumPeerId: EnginePeer.Id? = nil,
    initialConfiguration: TelepathChatExportConfiguration = TelepathChatExportConfiguration(),
    completion: @escaping (TelepathChatExportConfiguration) -> Void
) -> ViewController {
    let forumPeerPromise = Promise<EnginePeer?>(nil)
    if let forumPeerId {
        forumPeerPromise.set(context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: forumPeerId)))
    }
    let topicsPromise = Promise<[TelepathChatExportTopic]?>(nil)
    let topicsValue = Atomic<[TelepathChatExportTopic]?>(value: nil)
    if let forumPeerId {
        topicsPromise.set(context.engine.messages.telepathChatExportForumTopics(peerId: forumPeerId)
        |> map { topics -> [TelepathChatExportTopic]? in
            let value = topics ?? []
            let _ = topicsValue.swap(value)
            return value
        })
    }
    let stateValue = Atomic<TelepathChatExportConfiguration>(value: initialConfiguration)
    let statePromise = ValuePromise<TelepathChatExportConfiguration>(initialConfiguration, ignoreRepeated: true)

    let updateState: ((TelepathChatExportConfiguration) -> TelepathChatExportConfiguration) -> Void = { f in
        statePromise.set(stateValue.modify(f))
    }

    var dismissImpl: ((() -> Void)?) -> Void = { completion in completion?() }
    var presentDateImpl: ((Bool) -> Void)?
    let arguments = TelepathChatExportSettingsArguments(
        context: context,
        updateMedia: { category, value in
            updateState { current in
                var current = current
                switch category {
                case .photos:
                    current.includePhotos = value
                case .videos:
                    current.includeVideos = value
                case .voiceMessages:
                    current.includeVoiceMessages = value
                case .videoMessages:
                    current.includeVideoMessages = value
                case .stickers:
                    current.includeStickers = value
                case .gifs:
                    current.includeGifs = value
                case .files:
                    current.includeFiles = value
                }
                return current
            }
        },
        updateMediaSize: { value in
            updateState { current in
                var current = current
                current.mediaSizeLimit = value
                return current
            }
        },
        selectDate: { isFrom in
            presentDateImpl?(isFrom)
        },
        toggleAllTopics: {
            updateState { current in
                var current = current
                // "select all" selects every topic; with everything selected it reads "deselect all".
                current.topicIds = current.topicIds == nil ? Set() : nil
                return current
            }
        },
        toggleTopic: { topicId in
            let allIds = Set((topicsValue.with { $0 } ?? []).map(\.id))
            updateState { current in
                var current = current
                var selected = current.topicIds ?? allIds
                if selected.contains(topicId) {
                    selected.remove(topicId)
                } else {
                    selected.insert(topicId)
                }
                current.topicIds = (!allIds.isEmpty && selected == allIds) ? nil : selected
                return current
            }
        }
    )

    let signal = combineLatest(
        queue: .mainQueue(),
        context.sharedContext.presentationData,
        statePromise.get(),
        topicsPromise.get(),
        forumPeerPromise.get()
    )
    |> map { presentationData, configuration, topics, forumPeer -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = TelepathStrings(presentationData.strings)
        let leftButton = ItemListNavigationButton(
            content: .text(presentationData.strings.Common_Cancel),
            style: .regular,
            enabled: true,
            action: {
                dismissImpl(nil)
            }
        )
        let rightButton = ItemListNavigationButton(
            content: .text(strings.exportAction),
            style: .bold,
            enabled: forumPeerId == nil || configuration.topicIds?.isEmpty != true,
            action: {
                var configuration = stateValue.with { $0 }
                if forumPeerId == nil {
                    configuration.topicIds = nil
                }
                dismissImpl { completion(configuration) }
            }
        )
        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(strings.exportSheetTitle),
            leftNavigationButton: leftButton,
            rightNavigationButton: rightButton,
            backNavigationButton: nil,
            animateChanges: true
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: telepathChatExportSettingsEntries(configuration: configuration, presentationData: presentationData, forumPeer: forumPeer, isForum: forumPeerId != nil, topics: topics),
            style: .blocks,
            animateChanges: true
        )
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.navigationPresentation = .modal
    var dismissing = false
    dismissImpl = { [weak controller] completion in
        guard let controller, !dismissing else { return }
        dismissing = true
        if controller.navigationController is NavigationController {
            // modalSheet presentation pushes a modal navigation entry. remove that entry,
            // so the navigation container also restores the underlying screen's geometry.
            controller.dismiss(completion: completion)
        } else if let node = controller.displayNode as? ItemListControllerNode {
            node.animateOut(completion: completion)
        } else {
            controller.dismiss(completion: completion)
        }
    }
    presentDateImpl = { [weak controller] isFrom in
        guard let controller else { return }
        let configuration = stateValue.with { $0 }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = TelepathStrings(presentationData.strings)
        let beginning = Date(timeIntervalSince1970: 1376438400)
        let today = Date()
        let updateDate: (Date?) -> Void = { date in
            updateState { current in
                var current = current
                if isFrom { current.fromDate = date } else { current.toDate = date }
                return current
            }
        }
        let picker = ChatTimerScreen(
            context: context,
            updatedPresentationData: nil,
            configuration: ChatTimerScreen.Configuration(
                style: .default,
                title: { _ in isFrom ? strings.exportFromDate : strings.exportToDate },
                picker: .telepathDateTimeSeconds,
                currentValue: Int32(clamping: Int64(((isFrom ? configuration.fromDate : configuration.toDate) ?? today).timeIntervalSince1970)),
                minimumDate: isFrom ? beginning : (configuration.fromDate ?? beginning),
                maximumDate: isFrom ? (configuration.toDate ?? today) : today,
                pickerValueMapping: .rawTimestamp,
                primaryActionTitle: { presentationStrings, _, _ in presentationStrings.Common_Done },
                secondaryAction: ChatTimerScreen.Configuration.SecondaryAction(
                    title: { _ in strings.exportAllDates },
                    style: .accent,
                    value: { nil }
                )
            ),
            completion: { value in
                updateDate(value.map { Date(timeIntervalSince1970: Double($0)) })
            }
        )
        controller.present(picker, in: .window(.root))
    }
    return controller
}
