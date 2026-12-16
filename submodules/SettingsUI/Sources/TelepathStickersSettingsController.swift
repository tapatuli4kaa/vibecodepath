import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import ComponentFlow
import SliderComponent
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext

// Telepath: Settings ▸ telepath ▸ Stickers, Emoji & Keyboard, without icons. Adding a caption to a sticker and sticker downloads are not here.

/// The input panel buttons, in this order. Article and Send As are stored as "hide" options and shown inverted.
private enum TelepathKeyboardButton: Int32, CaseIterable {
    case attach
    case commands
    case ttl
    case emoji
    case gift
    case aiEditor
    case article
    case sendAs

    func title(_ strings: TelepathStrings) -> String {
        switch self {
        case .attach:
            return strings.stickersKeyboardAttach
        case .commands:
            return strings.stickersKeyboardCommands
        case .ttl:
            return strings.stickersKeyboardTTL
        case .emoji:
            return strings.stickersKeyboardEmoji
        case .gift:
            return strings.stickersKeyboardGift
        case .aiEditor:
            return strings.stickersKeyboardAIEditor
        case .article:
            return strings.stickersKeyboardArticle
        case .sendAs:
            return strings.stickersKeyboardSendAs
        }
    }

    var isShown: Bool {
        get {
            switch self {
            case .attach:
                return TelepathFlags.keyboardAttachButton
            case .commands:
                return TelepathFlags.keyboardCommandsButton
            case .ttl:
                return TelepathFlags.keyboardTTLButton
            case .emoji:
                return TelepathFlags.keyboardEmojiButton
            case .gift:
                return TelepathFlags.keyboardGiftButton
            case .aiEditor:
                return TelepathFlags.keyboardAIEditorButton
            case .article:
                return !TelepathFlags.hideExpandInputButton
            case .sendAs:
                return !TelepathFlags.hideSendAsButton
            }
        }
        nonmutating set {
            switch self {
            case .attach:
                TelepathFlags.keyboardAttachButton = newValue
            case .commands:
                TelepathFlags.keyboardCommandsButton = newValue
            case .ttl:
                TelepathFlags.keyboardTTLButton = newValue
            case .emoji:
                TelepathFlags.keyboardEmojiButton = newValue
            case .gift:
                TelepathFlags.keyboardGiftButton = newValue
            case .aiEditor:
                TelepathFlags.keyboardAIEditorButton = newValue
            case .article:
                TelepathFlags.hideExpandInputButton = !newValue
            case .sendAs:
                TelepathFlags.hideSendAsButton = !newValue
            }
        }
    }
}

private enum TelepathStickersRow: Equatable {
    case header(String)
    case info(String)
    case slider(String, Int32)
    case toggle(String, Bool)
    /// A switch with options under it, shown when the row is tapped: the switch is on while any option is.
    case options(String, [String], [Bool], expanded: Bool)
}

private enum TelepathStickersRowId: Int32 {
    case sizeHeader = 0
    case size
    case timestamp
    case keyboardHeader = 100
    // The keyboard buttons take 101...108.
    case keyboardInfo = 120
    case recording = 200
    case recordingInfo
    case confirmBeforeSending = 300
    case emojiTabFirst = 400
    case standardEmojisFirst
}

private struct TelepathStickersEntry: ItemListNodeEntry {
    let id: Int32
    let sectionId: Int32
    let row: TelepathStickersRow

    var section: ItemListSectionId {
        return self.sectionId
    }

    var stableId: Int32 {
        return self.id
    }

    /// Telepath: the row's name in a tp://settings link.
    var deepLink: String? {
        if let button = TelepathKeyboardButton(rawValue: self.id - TelepathStickersRowId.keyboardHeader.rawValue - 1), self.id > TelepathStickersRowId.keyboardHeader.rawValue, self.id < TelepathStickersRowId.keyboardInfo.rawValue {
            switch button {
            case .attach:
                return telepathRow(deepLink: "stickers/attach-button")
            case .commands:
                return telepathRow(deepLink: "stickers/commands-button")
            case .ttl:
                return telepathRow(deepLink: "stickers/timer-button")
            case .emoji:
                return telepathRow(deepLink: "stickers/emoji-button")
            case .gift:
                return telepathRow(deepLink: "stickers/gift-button")
            case .aiEditor:
                return telepathRow(deepLink: "stickers/ai-editor-button")
            case .article:
                return telepathRow(deepLink: "stickers/article-button")
            case .sendAs:
                return telepathRow(deepLink: "stickers/send-as-button")
            }
        }
        guard let rowId = TelepathStickersRowId(rawValue: self.id) else {
            return nil
        }
        switch rowId {
        case .sizeHeader, .keyboardHeader, .keyboardInfo, .recordingInfo:
            return nil
        case .size:
            return telepathRow(deepLink: "stickers/sticker-size")
        case .timestamp:
            return telepathRow(deepLink: "stickers/sticker-timestamp")
        case .recording:
            return telepathRow(deepLink: "stickers/recording-button")
        case .confirmBeforeSending:
            return telepathRow(deepLink: "stickers/confirm-before-sending")
        case .emojiTabFirst:
            return telepathRow(deepLink: "stickers/emoji-tab-first")
        case .standardEmojisFirst:
            return telepathRow(deepLink: "stickers/standard-emojis-first")
        }
    }

    static func <(lhs: TelepathStickersEntry, rhs: TelepathStickersEntry) -> Bool {
        return lhs.id < rhs.id
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathStickersArguments
        let id = self.id
        switch self.row {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .slider(title, value):
            return TelepathValueSliderItem(theme: presentationData.theme, title: title, value: value, range: 0.0 ... 100.0, formatValue: { "\($0)%" }, sectionId: self.section, updated: { value in
                arguments.updateValue(id, value)
            })
        case let .toggle(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(id, value)
            })
        case let .options(title, optionTitles, values, expanded):
            return ItemListExpandableSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: values.contains(true), isExpanded: expanded, subItems: optionTitles.enumerated().map { index, optionTitle in
                return ItemListExpandableSwitchItem.SubItem(id: AnyHashable(index), title: optionTitle, isSelected: index < values.count ? values[index] : false, isEnabled: true)
            }, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateOption(id, -1, value)
            }, selectAction: {
                arguments.toggleExpanded(id)
            }, subAction: { subItem in
                guard let index = subItem.id.base as? Int, index >= 0, index < values.count else {
                    return
                }
                arguments.updateOption(id, index, !values[index])
            })
        }
    }
}

private final class TelepathStickersArguments {
    let toggle: (Int32, Bool) -> Void
    let updateValue: (Int32, Int32) -> Void
    /// A row's option changed; the index -1 is the row's own switch, which sets every option.
    let updateOption: (Int32, Int, Bool) -> Void
    let toggleExpanded: (Int32) -> Void

    init(toggle: @escaping (Int32, Bool) -> Void, updateValue: @escaping (Int32, Int32) -> Void, updateOption: @escaping (Int32, Int, Bool) -> Void, toggleExpanded: @escaping (Int32) -> Void) {
        self.toggle = toggle
        self.updateValue = updateValue
        self.updateOption = updateOption
        self.toggleExpanded = toggleExpanded
    }
}

private func telepathStickersEntries(strings: TelepathStrings, expandedRows: Set<Int32>) -> [TelepathStickersEntry] {
    var entries: [TelepathStickersEntry] = []
    func add(_ id: TelepathStickersRowId, section: Int32, _ row: TelepathStickersRow) {
        entries.append(TelepathStickersEntry(id: id.rawValue, sectionId: section, row: row))
    }

    add(.sizeHeader, section: 0, .header(strings.stickersSizeHeader))
    add(.size, section: 0, .slider(strings.stickersSize, TelepathFlags.stickerSize))
    add(.timestamp, section: 0, .toggle(strings.stickersShowTimestamp, TelepathFlags.stickerTimestamp))

    add(.keyboardHeader, section: 1, .header(strings.stickersKeyboardHeader))
    for button in TelepathKeyboardButton.allCases {
        entries.append(TelepathStickersEntry(id: TelepathStickersRowId.keyboardHeader.rawValue + 1 + button.rawValue, sectionId: 1, row: .toggle(button.title(strings), button.isShown)))
    }
    add(.keyboardInfo, section: 1, .info(strings.stickersKeyboardInfo))

    add(.recording, section: 2, .options(strings.stickersRecordingButton, [strings.stickersRecordingVoice, strings.stickersRecordingRoundVideos], [TelepathFlags.voiceRecordingButton, TelepathFlags.roundVideoRecordingButton], expanded: expandedRows.contains(TelepathStickersRowId.recording.rawValue)))
    add(.recordingInfo, section: 2, .info(strings.stickersRecordingInfo))

    add(.confirmBeforeSending, section: 3, .options(strings.stickersConfirmBeforeSending, [strings.stickersConfirmStickers, strings.stickersConfirmGifs, strings.stickersConfirmVoiceAndRound], [TelepathFlags.confirmBeforeSendingStickers, TelepathFlags.confirmBeforeSendingGIFs, TelepathFlags.confirmBeforeSendingVoiceAndRoundMessages], expanded: expandedRows.contains(TelepathStickersRowId.confirmBeforeSending.rawValue)))

    add(.emojiTabFirst, section: 4, .toggle(strings.stickersEmojiTabFirst, TelepathFlags.emojiTabFirst))
    add(.standardEmojisFirst, section: 4, .toggle(strings.stickersStandardEmojisFirst, TelepathFlags.standardEmojisFirst))
    return entries
}

// Telepath: `focus`, a tp://settings link's row.
func telepathStickersSettingsController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    let version = ValuePromise<Int>(0, ignoreRepeated: false)
    let expandedRowsValue = Atomic<Set<Int32>>(value: Set())
    let expandedRows = ValuePromise<Set<Int32>>(Set(), ignoreRepeated: true)

    let arguments = TelepathStickersArguments(toggle: { id, value in
        let keyboardIds = (TelepathStickersRowId.keyboardHeader.rawValue + 1) ... (TelepathStickersRowId.keyboardHeader.rawValue + Int32(TelepathKeyboardButton.allCases.count))
        if keyboardIds.contains(id) {
            if let button = TelepathKeyboardButton(rawValue: id - TelepathStickersRowId.keyboardHeader.rawValue - 1) {
                button.isShown = value
            }
        } else if let rowId = TelepathStickersRowId(rawValue: id) {
            switch rowId {
            case .timestamp:
                TelepathFlags.stickerTimestamp = value
            case .emojiTabFirst:
                TelepathFlags.emojiTabFirst = value
            case .standardEmojisFirst:
                TelepathFlags.standardEmojisFirst = value
            default:
                break
            }
        }
        version.set(0)
    }, updateValue: { id, value in
        if id == TelepathStickersRowId.size.rawValue {
            TelepathFlags.stickerSize = value
        }
        version.set(0)
    }, updateOption: { id, index, value in
        switch TelepathStickersRowId(rawValue: id) {
        case .recording?:
            if index == -1 || index == 0 {
                TelepathFlags.voiceRecordingButton = value
            }
            if index == -1 || index == 1 {
                TelepathFlags.roundVideoRecordingButton = value
            }
        case .confirmBeforeSending?:
            if index == -1 || index == 0 {
                TelepathFlags.confirmBeforeSendingStickers = value
            }
            if index == -1 || index == 1 {
                TelepathFlags.confirmBeforeSendingGIFs = value
            }
            if index == -1 || index == 2 {
                TelepathFlags.confirmBeforeSendingVoiceAndRoundMessages = value
            }
        default:
            break
        }
        version.set(0)
    }, toggleExpanded: { id in
        let updated = expandedRowsValue.modify { current in
            var current = current
            if current.contains(id) {
                current.remove(id)
            } else {
                current.insert(id)
            }
            return current
        }
        expandedRows.set(updated)
    })

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, version.get(), flagsUpdated, expandedRows.get())
    |> map { presentationData, _, _, expandedRows -> (ItemListControllerState, (ItemListNodeState, TelepathStickersArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.stickersTitle), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = telepathStickersEntries(strings: strings, expandedRows: expandedRows)
        let scrollToItem = focus?.update(rows: entries.map { $0.deepLink })
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: scrollToItem, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    focus?.install(in: controller, context: context)
    return controller
}

// MARK: - Slider row

/// A row with a title, the value on the right and a slider under them.
private final class TelepathValueSliderItem: ListViewItem, ItemListItem {
    let theme: PresentationTheme
    let systemStyle: ItemListSystemStyle
    let title: String
    let value: Int32
    let range: ClosedRange<CGFloat>
    let formatValue: (Int32) -> String
    let sectionId: ItemListSectionId
    let updated: (Int32) -> Void
    let tag: ItemListItemTag? = nil

    init(theme: PresentationTheme, systemStyle: ItemListSystemStyle = .glass, title: String, value: Int32, range: ClosedRange<CGFloat>, formatValue: @escaping (Int32) -> String, sectionId: ItemListSectionId, updated: @escaping (Int32) -> Void) {
        self.theme = theme
        self.systemStyle = systemStyle
        self.title = title
        self.value = value
        self.range = range
        self.formatValue = formatValue
        self.sectionId = sectionId
        self.updated = updated
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = TelepathValueSliderItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            if let nodeValue = node() as? TelepathValueSliderItemNode {
                let makeLayout = nodeValue.asyncLayout()
                async {
                    let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                    Queue.mainQueue().async {
                        completion(layout, { _ in apply() })
                    }
                }
            }
        }
    }
}

private final class TelepathValueSliderItemNode: ListViewItemNode {
    private let backgroundNode: ASDisplayNode
    private let topStripeNode: ASDisplayNode
    private let bottomStripeNode: ASDisplayNode
    private let maskNode: ASImageNode
    private let titleNode: TextNode
    private let valueNode: TextNode
    private let slider = ComponentView<Empty>()

    private var item: TelepathValueSliderItem?
    // A drag reports every point it passes; only a change of the whole value goes to `updated`, and while the stored
    // value is the one the finger produced, the thumb stays where the finger put it.
    private var userSliderValue: CGFloat?
    private var lastReportedValue: Int32?
    private var labelLayoutParams: ListViewItemLayoutParams?

    init() {
        self.backgroundNode = ASDisplayNode()
        self.backgroundNode.isLayerBacked = true
        self.topStripeNode = ASDisplayNode()
        self.topStripeNode.isLayerBacked = true
        self.bottomStripeNode = ASDisplayNode()
        self.bottomStripeNode.isLayerBacked = true
        self.maskNode = ASImageNode()
        self.titleNode = TextNode()
        self.titleNode.isUserInteractionEnabled = false
        self.valueNode = TextNode()
        self.valueNode.isUserInteractionEnabled = false

        super.init(layerBacked: false)

        self.addSubnode(self.titleNode)
        self.addSubnode(self.valueNode)
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }

    /// Lays the value label out for `value` at once, with the geometry of the last layout.
    private func applyDisplayedValue(_ value: Int32) {
        guard let item = self.item, let params = self.labelLayoutParams else {
            return
        }
        let (valueLayout, valueApply) = TextNode.asyncLayout(self.valueNode)(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.formatValue(value), font: Font.regular(17.0), textColor: item.theme.list.itemSecondaryTextColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end, constrainedSize: CGSize(width: params.width, height: .greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))
        let _ = valueApply()
        self.valueNode.frame = CGRect(origin: CGPoint(x: params.width - params.rightInset - 16.0 - valueLayout.size.width, y: 14.0), size: valueLayout.size)
    }

    func asyncLayout() -> (_ item: TelepathValueSliderItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        let makeTitleLayout = TextNode.asyncLayout(self.titleNode)
        let makeValueLayout = TextNode.asyncLayout(self.valueNode)

        return { [weak self] item, params, neighbors in
            let leftInset: CGFloat = 16.0 + params.leftInset
            let value = max(Int32(item.range.lowerBound), min(Int32(item.range.upperBound), item.value))

            let (titleLayout, titleApply) = makeTitleLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.title, font: Font.regular(17.0), textColor: item.theme.list.itemPrimaryTextColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end, constrainedSize: CGSize(width: params.width, height: .greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))
            let (valueLayout, valueApply) = makeValueLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.formatValue(value), font: Font.regular(17.0), textColor: item.theme.list.itemSecondaryTextColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end, constrainedSize: CGSize(width: params.width, height: .greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))

            let contentSize = CGSize(width: params.width, height: 88.0)
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let separatorHeight = UIScreenPixel
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)
            let layoutSize = layout.size

            return (layout, { [weak self] in
                guard let strongSelf = self else {
                    return
                }
                strongSelf.item = item

                strongSelf.backgroundNode.backgroundColor = item.theme.list.itemBlocksBackgroundColor
                strongSelf.topStripeNode.backgroundColor = item.theme.list.itemBlocksSeparatorColor
                strongSelf.bottomStripeNode.backgroundColor = item.theme.list.itemBlocksSeparatorColor
                if strongSelf.backgroundNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.backgroundNode, at: 0)
                }
                if strongSelf.topStripeNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.topStripeNode, at: 1)
                }
                if strongSelf.bottomStripeNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.bottomStripeNode, at: 2)
                }
                if strongSelf.maskNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.maskNode, at: 3)
                }

                let hasCorners = itemListHasRoundedBlockLayout(params)
                var hasTopCorners = false
                var hasBottomCorners = false
                switch neighbors.top {
                case .sameSection(false):
                    strongSelf.topStripeNode.isHidden = true
                default:
                    hasTopCorners = true
                    strongSelf.topStripeNode.isHidden = hasCorners
                }
                switch neighbors.bottom {
                case .sameSection(false):
                    strongSelf.bottomStripeNode.isHidden = false
                default:
                    hasBottomCorners = true
                    strongSelf.bottomStripeNode.isHidden = hasCorners
                }
                strongSelf.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(item.theme, top: hasTopCorners, bottom: hasBottomCorners, glass: item.systemStyle == .glass) : nil
                strongSelf.backgroundNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: params.width, height: contentSize.height + min(insets.top, separatorHeight) + min(insets.bottom, separatorHeight)))
                strongSelf.maskNode.frame = strongSelf.backgroundNode.frame.inset(by: UIEdgeInsets(top: 0.0, left: params.leftInset, bottom: 0.0, right: params.rightInset))
                strongSelf.topStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: layoutSize.width, height: separatorHeight))
                strongSelf.bottomStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: contentSize.height), size: CGSize(width: layoutSize.width, height: separatorHeight))

                let _ = titleApply()
                let _ = valueApply()
                strongSelf.titleNode.frame = CGRect(origin: CGPoint(x: leftInset, y: 14.0), size: titleLayout.size)
                strongSelf.valueNode.frame = CGRect(origin: CGPoint(x: params.width - params.rightInset - 16.0 - valueLayout.size.width, y: 14.0), size: valueLayout.size)

                // An outside change moves the thumb; a rebuild that has not caught up with the finger yet does not.
                let awaitsReportedValue = strongSelf.lastReportedValue != nil && strongSelf.lastReportedValue != value
                if !awaitsReportedValue, let userSliderValue = strongSelf.userSliderValue, Int32(max(item.range.lowerBound, min(item.range.upperBound, userSliderValue.rounded()))) != value {
                    strongSelf.userSliderValue = nil
                }
                let sliderContent: SliderComponent.Content = .continuous(SliderComponent.Continuous(
                    value: strongSelf.userSliderValue ?? CGFloat(value),
                    range: item.range,
                    valueUpdated: { [weak self] newValue in
                        guard let self, let item = self.item else {
                            return
                        }
                        self.userSliderValue = newValue
                        let roundedValue = Int32(max(item.range.lowerBound, min(item.range.upperBound, newValue.rounded())))
                        if roundedValue != (self.lastReportedValue ?? item.value) {
                            self.lastReportedValue = roundedValue
                            self.applyDisplayedValue(roundedValue)
                            item.updated(roundedValue)
                        }
                    }
                ))
                if strongSelf.lastReportedValue == value {
                    strongSelf.lastReportedValue = nil
                }

                let sliderSize = strongSelf.slider.update(
                    transition: .immediate,
                    component: AnyComponent(
                        SliderComponent(
                            content: sliderContent,
                            useNative: true,
                            trackBackgroundColor: item.theme.list.itemSwitchColors.frameColor,
                            trackForegroundColor: item.theme.list.itemAccentColor
                        )
                    ),
                    environment: {},
                    containerSize: CGSize(width: params.width - params.leftInset - params.rightInset - 15.0 * 2.0, height: 44.0)
                )
                if let sliderView = strongSelf.slider.view {
                    if sliderView.superview == nil {
                        strongSelf.view.addSubview(sliderView)
                    }
                    sliderView.frame = CGRect(origin: CGPoint(x: params.leftInset + floorToScreenPixels((params.width - params.leftInset - params.rightInset - sliderSize.width) / 2.0), y: 44.0), size: sliderSize)
                }

                strongSelf.labelLayoutParams = params
                if let lastReportedValue = strongSelf.lastReportedValue {
                    strongSelf.applyDisplayedValue(lastReportedValue)
                }
            })
        }
    }
}
