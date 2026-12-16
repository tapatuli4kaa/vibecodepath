import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import ComponentFlow
import EmojiStatusComponent
import LocalizedPeerData

// Telepath: the "my badges" page (settings ▸ telepath ▸ appearance ▸ badges). the account's own badges in a live
// rendition of a profile's title row: the name with its badges on both sides, and a shelf of hidden ones below. the
// badges are the controls: a long press lifts one, a drag takes it across the name, among the others or down onto the
// shelf; a lifted badge held still hides; a tap on a hidden one brings it back. a choice below picks the badge whose
// title the profile shows. the page loads the arrangement from the badge server (`TelepathOwnBadges`), saves every
// change there (the server then serves it to everyone) and re-renders from the answer; it shows the edit while the
// save is on its way.

private let telepathMyBadgeChipSide: CGFloat = 30.0
private let telepathMyBadgeChipSpacing: CGFloat = 8.0

// MARK: - preview item

final class TelepathMyBadgesPreviewItem: ListViewItem, ItemListItem {
    let context: AccountContext
    let presentationData: ItemListPresentationData
    let name: String
    let arrangement: TelepathOwnBadgeArrangement
    let hiddenTitle: String
    let hiddenPlaceholder: String
    let update: (TelepathOwnBadgeArrangement) -> Void
    let sectionId: ItemListSectionId

    init(context: AccountContext, presentationData: ItemListPresentationData, name: String, arrangement: TelepathOwnBadgeArrangement, hiddenTitle: String, hiddenPlaceholder: String, update: @escaping (TelepathOwnBadgeArrangement) -> Void, sectionId: ItemListSectionId) {
        self.context = context
        self.presentationData = presentationData
        self.name = name
        self.arrangement = arrangement
        self.hiddenTitle = hiddenTitle
        self.hiddenPlaceholder = hiddenPlaceholder
        self.update = update
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        // the badges' views are main-thread-only, so the whole layout runs there.
        Queue.mainQueue().async {
            let node = TelepathMyBadgesPreviewItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, {
                return (nil, { _ in apply() })
            })
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            if let nodeValue = node() as? TelepathMyBadgesPreviewItemNode {
                let (layout, apply) = nodeValue.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                completion(layout, { _ in
                    apply()
                })
            }
        }
    }
}

/// one badge of the preview: the custom emoji as the profile draws a badge, with the collectible particles when they are on.
private final class TelepathMyBadgeChipView: UIView {
    let fileId: Int64
    private let iconView = ComponentHostView<Empty>()

    init(fileId: Int64) {
        self.fileId = fileId
        super.init(frame: CGRect(origin: CGPoint(), size: CGSize(width: telepathMyBadgeChipSide, height: telepathMyBadgeChipSide)))
        self.isUserInteractionEnabled = false
        self.iconView.isUserInteractionEnabled = false
        self.addSubview(self.iconView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(context: AccountContext, theme: PresentationTheme) {
        let containerSize = CGSize(width: telepathMyBadgeChipSide, height: telepathMyBadgeChipSide)
        let iconSize = self.iconView.update(
            transition: .immediate,
            component: AnyComponent(EmojiStatusComponent(
                context: context,
                animationCache: context.animationCache,
                animationRenderer: context.animationRenderer,
                content: .animation(content: .customEmoji(fileId: self.fileId), size: CGSize(width: 80.0, height: 80.0), placeholderColor: theme.list.mediaPlaceholderColor, themeColor: theme.list.itemAccentColor, loopMode: .forever),
                particleColor: TelepathFlags.badgeParticles ? theme.list.itemAccentColor : nil,
                isVisibleForAnimations: true,
                useSharedAnimation: true,
                action: nil
            )),
            environment: {},
            containerSize: containerSize
        )
        self.iconView.frame = CGRect(origin: CGPoint(x: floor((containerSize.width - iconSize.width) / 2.0), y: floor((containerSize.height - iconSize.height) / 2.0)), size: iconSize)
    }
}

private final class TelepathMyBadgesPreviewItemNode: ListViewItemNode {
    private enum Side {
        case left
        case right
        case hidden
    }

    /// where everything goes for one arrangement: the chips' centres by file id, the name's frame and the shelf's.
    private struct ContentLayout {
        var centers: [Int64: CGPoint] = [:]
        var nameFrame = CGRect()
        var shelfFrame = CGRect()
    }

    private let backgroundNode: ASDisplayNode
    private let topStripeNode: ASDisplayNode
    private let bottomStripeNode: ASDisplayNode
    private let maskNode: ASImageNode
    private let nameNode: ImmediateTextNode
    private let shelfTitleNode: ImmediateTextNode
    private let shelfPlaceholderNode: ImmediateTextNode
    // made on first use (always on the main thread) and attached in `didLoad`.
    private lazy var shelfView = UIView()
    private lazy var chipsContainerView = UIView()
    private var chipViews: [Int64: TelepathMyBadgeChipView] = [:]

    private var item: TelepathMyBadgesPreviewItem?
    private var params: ListViewItemLayoutParams?
    private var contentHeight: CGFloat = 0.0

    // the drag: the badge carried, the arrangement it would leave behind if dropped now, where the press started and
    // whether it moved since, and the timer that hides a badge held still.
    private var draggedId: Int64?
    private var workingArrangement: TelepathOwnBadgeArrangement?
    private var dragStartLocation = CGPoint()
    private var dragDidMove = false
    private var holdTimer: SwiftSignalKit.Timer?
    private let hapticFeedback = HapticFeedback()
    // the latest edit made here, until the item carrying it arrives: a second edit right after the first starts from it,
    // not from the item before it (which put the first one back). and what the chips are laid out for now.
    private var localArrangement: TelepathOwnBadgeArrangement?
    private var laidOutArrangement: TelepathOwnBadgeArrangement?

    init() {
        self.backgroundNode = ASDisplayNode()
        self.backgroundNode.isLayerBacked = true
        self.topStripeNode = ASDisplayNode()
        self.topStripeNode.isLayerBacked = true
        self.bottomStripeNode = ASDisplayNode()
        self.bottomStripeNode.isLayerBacked = true
        self.maskNode = ASImageNode()
        self.nameNode = ImmediateTextNode()
        self.nameNode.displaysAsynchronously = false
        self.nameNode.maximumNumberOfLines = 1
        self.shelfTitleNode = ImmediateTextNode()
        self.shelfTitleNode.displaysAsynchronously = false
        self.shelfTitleNode.maximumNumberOfLines = 1
        self.shelfPlaceholderNode = ImmediateTextNode()
        self.shelfPlaceholderNode.displaysAsynchronously = false
        self.shelfPlaceholderNode.maximumNumberOfLines = 1

        super.init(layerBacked: false)

        self.clipsToBounds = true
        self.addSubnode(self.backgroundNode)
        self.addSubnode(self.nameNode)
        self.addSubnode(self.shelfTitleNode)
    }

    override func didLoad() {
        super.didLoad()

        self.shelfView.isUserInteractionEnabled = false
        self.shelfView.layer.cornerRadius = 12.0
        self.view.addSubview(self.shelfView)
        self.shelfView.addSubview(self.shelfPlaceholderNode.view)
        self.view.addSubview(self.chipsContainerView)
        self.chipsContainerView.isUserInteractionEnabled = false

        let longPressRecognizer = UILongPressGestureRecognizer(target: self, action: #selector(self.longPressed(_:)))
        longPressRecognizer.minimumPressDuration = 0.3
        self.view.addGestureRecognizer(longPressRecognizer)

        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(self.tapped(_:)))
        self.view.addGestureRecognizer(tapRecognizer)
    }

    deinit {
        self.holdTimer?.invalidate()
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }

    // MARK: layout

    /// lays `arrangement` out without touching any view; `excluding` is left out entirely (its neighbours close up).
    private func computeLayout(arrangement: TelepathOwnBadgeArrangement, excluding: Int64?) -> ContentLayout {
        var result = ContentLayout()
        guard let params = self.params else {
            return result
        }
        let step = telepathMyBadgeChipSide + telepathMyBadgeChipSpacing
        let contentMinX = params.leftInset
        let contentWidth = params.width - params.leftInset - params.rightInset
        let left = arrangement.left.filter { $0 != excluding }
        let right = arrangement.right.filter { $0 != excluding }
        let hidden = arrangement.hidden.filter { $0 != excluding }

        let rowCenterY: CGFloat = 36.0
        let nameMaxWidth = max(40.0, contentWidth - 32.0 - CGFloat(left.count + right.count) * step)
        let nameSize = self.nameNode.updateLayout(CGSize(width: nameMaxWidth, height: 40.0))
        let totalWidth = CGFloat(left.count) * step + nameSize.width + CGFloat(right.count) * step
        var x = contentMinX + floor((contentWidth - totalWidth) / 2.0)
        for id in left {
            result.centers[id] = CGPoint(x: x + telepathMyBadgeChipSide / 2.0, y: rowCenterY)
            x += step
        }
        result.nameFrame = CGRect(origin: CGPoint(x: x, y: floor(rowCenterY - nameSize.height / 2.0)), size: nameSize)
        x += nameSize.width
        for id in right {
            x += telepathMyBadgeChipSpacing
            result.centers[id] = CGPoint(x: x + telepathMyBadgeChipSide / 2.0, y: rowCenterY)
            x += telepathMyBadgeChipSide
        }

        let shelfFrame = CGRect(origin: CGPoint(x: contentMinX + 16.0, y: 98.0), size: CGSize(width: max(0.0, contentWidth - 32.0), height: telepathMyBadgeChipSide + 20.0))
        result.shelfFrame = shelfFrame
        var shelfX = shelfFrame.minX + 10.0
        for id in hidden {
            result.centers[id] = CGPoint(x: shelfX + telepathMyBadgeChipSide / 2.0, y: shelfFrame.midY)
            shelfX += step
        }
        return result
    }

    /// puts every chip but the carried one where `arrangement` wants it, and the name and the shelf's placeholder with them.
    private func applyLayout(arrangement: TelepathOwnBadgeArrangement, animated: Bool) {
        let layout = self.computeLayout(arrangement: arrangement, excluding: nil)
        let hiddenShown = arrangement.hidden.filter({ $0 != self.draggedId })
        self.laidOutArrangement = arrangement
        let apply = {
            for (id, center) in layout.centers {
                if id == self.draggedId {
                    continue
                }
                if let chipView = self.chipViews[id] {
                    chipView.center = center
                    chipView.transform = arrangement.hidden.contains(id) ? CGAffineTransform(scaleX: 0.85, y: 0.85) : .identity
                    chipView.alpha = arrangement.hidden.contains(id) ? 0.55 : 1.0
                }
            }
            self.nameNode.frame = layout.nameFrame
            self.shelfPlaceholderNode.alpha = hiddenShown.isEmpty ? 1.0 : 0.0
        }
        if animated {
            UIView.animate(withDuration: 0.22, delay: 0.0, options: [.curveEaseOut, .allowUserInteraction], animations: apply, completion: nil)
        } else {
            apply()
        }
    }

    func asyncLayout() -> (_ item: TelepathMyBadgesPreviewItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            let contentSize = CGSize(width: params.width, height: 164.0)
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)
            let layoutSize = layout.size
            let separatorHeight = UIScreenPixel

            return (layout, { [weak self] in
                guard let self else {
                    return
                }
                let theme = item.presentationData.theme
                self.item = item
                self.params = params
                self.contentHeight = contentSize.height

                self.backgroundNode.backgroundColor = theme.list.itemBlocksBackgroundColor
                self.backgroundNode.frame = CGRect(origin: CGPoint(), size: contentSize)

                self.nameNode.attributedText = NSAttributedString(string: item.name, font: Font.semibold(20.0), textColor: theme.list.itemPrimaryTextColor)
                self.shelfTitleNode.attributedText = NSAttributedString(string: item.hiddenTitle, font: Font.regular(13.0), textColor: theme.list.itemSecondaryTextColor)
                self.shelfPlaceholderNode.attributedText = NSAttributedString(string: item.hiddenPlaceholder, font: Font.regular(13.0), textColor: theme.list.itemSecondaryTextColor)
                self.shelfView.backgroundColor = theme.list.itemBlocksSeparatorColor.withAlphaComponent(0.3)

                // the chips: one per badge, kept by file id so a move animates rather than re-creates it.
                let allIds = item.arrangement.left + item.arrangement.right + item.arrangement.hidden
                for (id, chipView) in self.chipViews where !allIds.contains(id) {
                    chipView.removeFromSuperview()
                    self.chipViews[id] = nil
                }
                var addedChip = false
                for id in allIds {
                    let chipView: TelepathMyBadgeChipView
                    if let current = self.chipViews[id] {
                        chipView = current
                    } else {
                        chipView = TelepathMyBadgeChipView(fileId: id)
                        self.chipViews[id] = chipView
                        self.chipsContainerView.addSubview(chipView)
                        addedChip = true
                    }
                    chipView.update(context: item.context, theme: theme)
                }
                self.chipsContainerView.frame = CGRect(origin: CGPoint(), size: contentSize)

                let contentLayout = self.computeLayout(arrangement: item.arrangement, excluding: nil)
                self.shelfView.frame = contentLayout.shelfFrame
                let shelfTitleSize = self.shelfTitleNode.updateLayout(CGSize(width: contentLayout.shelfFrame.width, height: 20.0))
                self.shelfTitleNode.frame = CGRect(origin: CGPoint(x: contentLayout.shelfFrame.minX + 4.0, y: contentLayout.shelfFrame.minY - shelfTitleSize.height - 6.0), size: shelfTitleSize)
                let placeholderSize = self.shelfPlaceholderNode.updateLayout(CGSize(width: max(0.0, contentLayout.shelfFrame.width - 20.0), height: 20.0))
                self.shelfPlaceholderNode.frame = CGRect(origin: CGPoint(x: floor((contentLayout.shelfFrame.width - placeholderSize.width) / 2.0), y: floor((contentLayout.shelfFrame.height - placeholderSize.height) / 2.0)), size: placeholderSize)

                // a drag in progress keeps its own arrangement until it ends; the item's comes back then. an arrangement
                // other than the one on screen (the server's answer differing from the edit) moves the chips there.
                self.localArrangement = nil
                if self.draggedId == nil {
                    self.workingArrangement = nil
                    let animated = !addedChip && self.laidOutArrangement != nil && self.laidOutArrangement != item.arrangement
                    self.applyLayout(arrangement: item.arrangement, animated: animated)
                }

                if self.topStripeNode.supernode == nil {
                    self.insertSubnode(self.topStripeNode, at: 1)
                }
                if self.bottomStripeNode.supernode == nil {
                    self.insertSubnode(self.bottomStripeNode, at: 2)
                }
                if self.maskNode.supernode == nil {
                    self.insertSubnode(self.maskNode, at: 3)
                }
                self.topStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor
                self.bottomStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor

                let hasCorners = itemListHasRoundedBlockLayout(params)
                var hasTopCorners = false
                var hasBottomCorners = false
                switch neighbors.top {
                case .sameSection(false):
                    self.topStripeNode.isHidden = true
                default:
                    hasTopCorners = true
                    self.topStripeNode.isHidden = hasCorners
                }
                switch neighbors.bottom {
                case .sameSection(false):
                    self.bottomStripeNode.isHidden = false
                default:
                    hasBottomCorners = true
                    self.bottomStripeNode.isHidden = hasCorners
                }
                self.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(theme, top: hasTopCorners, bottom: hasBottomCorners, glass: true) : nil

                self.topStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: layoutSize.width, height: separatorHeight))
                self.bottomStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: contentSize.height - separatorHeight), size: CGSize(width: layoutSize.width, height: separatorHeight))
                self.maskNode.frame = CGRect(origin: CGPoint(x: params.leftInset, y: 0.0), size: CGSize(width: params.width - params.leftInset - params.rightInset, height: contentSize.height))
            })
        }
    }

    // MARK: gestures

    private func chipId(at location: CGPoint, in ids: [Int64]) -> Int64? {
        for id in ids {
            if let chipView = self.chipViews[id], chipView.frame.insetBy(dx: -6.0, dy: -8.0).contains(location) {
                return id
            }
        }
        return nil
    }

    /// `arrangement` with `id` taken out of every list.
    private static func removing(_ id: Int64, from arrangement: TelepathOwnBadgeArrangement) -> TelepathOwnBadgeArrangement {
        var result = arrangement
        result.left.removeAll(where: { $0 == id })
        result.right.removeAll(where: { $0 == id })
        result.hidden.removeAll(where: { $0 == id })
        return result
    }

    /// where a badge carried to `location` would land: the shelf when the finger is near it, else the side of the name the
    /// finger is on, before the first badge of that side whose centre is right of the finger.
    private func dropTarget(location: CGPoint, id: Int64, base: TelepathOwnBadgeArrangement) -> TelepathOwnBadgeArrangement {
        var result = TelepathMyBadgesPreviewItemNode.removing(id, from: base)
        let layout = self.computeLayout(arrangement: result, excluding: nil)
        if location.y > layout.shelfFrame.minY - 16.0 {
            result.hidden.append(id)
            return result
        }
        let side: Side = location.x < layout.nameFrame.midX ? .left : .right
        switch side {
        case .left:
            let index = result.left.filter({ (layout.centers[$0]?.x ?? 0.0) < location.x }).count
            result.left.insert(id, at: min(index, result.left.count))
        case .right, .hidden:
            let index = result.right.filter({ (layout.centers[$0]?.x ?? 0.0) < location.x }).count
            result.right.insert(id, at: min(index, result.right.count))
        }
        return result
    }

    private func finishDrag(commit arrangement: TelepathOwnBadgeArrangement?) {
        self.holdTimer?.invalidate()
        self.holdTimer = nil
        let draggedId = self.draggedId
        self.draggedId = nil
        guard let item = self.item else {
            return
        }
        let base = self.localArrangement ?? item.arrangement
        let final = arrangement ?? base
        self.workingArrangement = nil
        if let draggedId, let chipView = self.chipViews[draggedId] {
            let layout = self.computeLayout(arrangement: final, excluding: nil)
            let isHidden = final.hidden.contains(draggedId)
            UIView.animate(withDuration: 0.22, delay: 0.0, options: [.curveEaseOut], animations: {
                if let center = layout.centers[draggedId] {
                    chipView.center = center
                }
                chipView.transform = isHidden ? CGAffineTransform(scaleX: 0.85, y: 0.85) : .identity
                chipView.alpha = isHidden ? 0.55 : 1.0
            }, completion: nil)
        }
        self.applyLayout(arrangement: final, animated: true)
        if let arrangement, arrangement != base {
            // the saved arrangement comes back as a fresh item laid out the same; the animation above bridges the two.
            self.localArrangement = arrangement
            item.update(arrangement)
        }
    }

    @objc private func longPressed(_ recognizer: UILongPressGestureRecognizer) {
        let location = recognizer.location(in: self.view)
        switch recognizer.state {
        case .began:
            guard let item = self.item else {
                return
            }
            let base = self.localArrangement ?? item.arrangement
            guard let id = self.chipId(at: location, in: base.left + base.right), let chipView = self.chipViews[id] else {
                return
            }
            self.draggedId = id
            self.workingArrangement = base
            self.dragStartLocation = location
            self.dragDidMove = false
            self.chipsContainerView.bringSubviewToFront(chipView)
            self.hapticFeedback.impact(.light)
            UIView.animate(withDuration: 0.15, animations: {
                chipView.transform = CGAffineTransform(scaleX: 1.3, y: 1.3)
            })
            // held still, the lifted badge hides where it is.
            let holdTimer = SwiftSignalKit.Timer(timeout: 0.9, repeat: false, completion: { [weak self] in
                guard let self, let draggedId = self.draggedId, !self.dragDidMove, let base = self.workingArrangement else {
                    return
                }
                var hidden = TelepathMyBadgesPreviewItemNode.removing(draggedId, from: base)
                hidden.hidden.append(draggedId)
                self.hapticFeedback.impact(.medium)
                self.finishDrag(commit: hidden)
            }, queue: Queue.mainQueue())
            self.holdTimer = holdTimer
            holdTimer.start()
        case .changed:
            guard let draggedId = self.draggedId, let chipView = self.chipViews[draggedId], let item = self.item else {
                return
            }
            if !self.dragDidMove {
                let dx = location.x - self.dragStartLocation.x
                let dy = location.y - self.dragStartLocation.y
                if dx * dx + dy * dy > 64.0 {
                    self.dragDidMove = true
                    self.holdTimer?.invalidate()
                    self.holdTimer = nil
                }
            }
            chipView.center = location
            let target = self.dropTarget(location: location, id: draggedId, base: self.localArrangement ?? item.arrangement)
            if target != self.workingArrangement {
                self.workingArrangement = target
                self.hapticFeedback.tap()
                self.applyLayout(arrangement: target, animated: true)
            }
        case .ended:
            guard self.draggedId != nil else {
                return
            }
            self.finishDrag(commit: self.workingArrangement)
        case .cancelled, .failed:
            guard self.draggedId != nil else {
                return
            }
            self.finishDrag(commit: nil)
        default:
            break
        }
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard case .ended = recognizer.state, self.draggedId == nil, let item = self.item else {
            return
        }
        let location = recognizer.location(in: self.view)
        // a hidden badge comes back at the end of the row, after the name.
        let base = self.localArrangement ?? item.arrangement
        guard let id = self.chipId(at: location, in: base.hidden) else {
            return
        }
        var arrangement = TelepathMyBadgesPreviewItemNode.removing(id, from: base)
        arrangement.right.append(id)
        self.hapticFeedback.tap()
        self.applyLayout(arrangement: arrangement, animated: true)
        self.localArrangement = arrangement
        item.update(arrangement)
    }
}

// MARK: - page

private enum TelepathMyBadgesRow: Equatable {
    case header(String)
    case action(String, enabled: Bool)
    case info(String)
    case preview(name: String, arrangement: TelepathOwnBadgeArrangement)
    case description(fileId: Int64, title: String, isSelected: Bool)
}

private struct TelepathMyBadgesEntry: ItemListNodeEntry {
    let id: Int32
    let sectionId: Int32
    let row: TelepathMyBadgesRow

    var section: ItemListSectionId {
        return self.sectionId
    }

    var stableId: Int32 {
        return self.id
    }

    static func <(lhs: TelepathMyBadgesEntry, rhs: TelepathMyBadgesEntry) -> Bool {
        return lhs.id < rhs.id
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathMyBadgesArguments
        let strings = TelepathStrings(presentationData.strings)
        switch self.row {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .action(title, enabled):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: enabled ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                if enabled {
                    arguments.retry()
                }
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .preview(name, arrangement):
            return TelepathMyBadgesPreviewItem(context: arguments.context, presentationData: presentationData, name: name, arrangement: arrangement, hiddenTitle: strings.myBadgesHiddenTitle, hiddenPlaceholder: strings.myBadgesHiddenPlaceholder, update: { arrangement in
                arguments.update(arrangement)
            }, sectionId: self.section)
        case let .description(fileId, title, isSelected):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: title, style: .left, checked: isSelected, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.selectDescription(fileId)
            })
        }
    }
}

private final class TelepathMyBadgesArguments {
    let context: AccountContext
    let retry: () -> Void
    let update: (TelepathOwnBadgeArrangement) -> Void
    let selectDescription: (Int64) -> Void

    init(context: AccountContext, retry: @escaping () -> Void, update: @escaping (TelepathOwnBadgeArrangement) -> Void, selectDescription: @escaping (Int64) -> Void) {
        self.context = context
        self.retry = retry
        self.update = update
        self.selectDescription = selectDescription
    }
}

private enum TelepathMyBadgesError: Equatable {
    case loadFailed
    case saveFailed
    case otherDevice
}

private struct TelepathMyBadgesState: Equatable {
    /// the server's last answer, and what the page shows (an edit on its way, or the answer).
    var serverArrangement: TelepathOwnBadgeArrangement?
    var shownArrangement: TelepathOwnBadgeArrangement?
    /// every badge granted to the account, from the server's last answer: titles, hidden ones included.
    var granted: [TelepathBadge] = []
    var isLoading = false
    var loadFailed = false
    /// set when the last answer refused the edit or the load.
    var error: TelepathMyBadgesError?
}

/// what the page's callbacks share (on the main queue). saves go one at a time, in order: the server keeps whichever
/// reaches it last, so two on their way at once could land the wrong way round. an edit made while one is on its way
/// waits for it, and only the latest such edit goes. `edits` counts the edits, so that a load asked before one does not
/// put the page back to what the server had then.
private final class TelepathMyBadgesSession {
    var isSaving = false
    var queued: TelepathOwnBadgeArrangement?
    var edits = 0
}

/// `arrangement` with the granted badges it does not name yet at the end of their sides.
private func telepathMyBadgesMerged(_ arrangement: TelepathOwnBadgeArrangement, granted: [TelepathBadge]) -> TelepathOwnBadgeArrangement {
    var result = arrangement
    let named = Set(arrangement.left + arrangement.right + arrangement.hidden)
    for badge in granted where !named.contains(badge.customEmojiFileId) {
        switch badge.placement {
        case .left:
            result.left.append(badge.customEmojiFileId)
        case .right:
            result.right.append(badge.customEmojiFileId)
        }
    }
    return result
}

private func telepathMyBadgesEntries(strings: TelepathStrings, state: TelepathMyBadgesState, name: String) -> [TelepathMyBadgesEntry] {
    var entries: [TelepathMyBadgesEntry] = []

    guard let arrangement = state.shownArrangement else {
        if state.loadFailed {
            entries.append(TelepathMyBadgesEntry(id: 1, sectionId: 0, row: .action(strings.myBadgesRetry, enabled: !state.isLoading)))
            let text = state.error == .otherDevice ? strings.myBadgesOtherDevice : strings.myBadgesLoadFailed
            entries.append(TelepathMyBadgesEntry(id: 2, sectionId: 0, row: .info(text)))
        }
        return entries
    }
    if arrangement.left.isEmpty && arrangement.right.isEmpty && arrangement.hidden.isEmpty {
        entries.append(TelepathMyBadgesEntry(id: 3, sectionId: 0, row: .info(strings.myBadgesNone)))
        return entries
    }

    entries.append(TelepathMyBadgesEntry(id: 100, sectionId: 1, row: .header(strings.myBadgesHeader)))
    entries.append(TelepathMyBadgesEntry(id: 101, sectionId: 1, row: .preview(name: name, arrangement: arrangement)))
    var info = strings.myBadgesInfo
    if let error = state.error {
        switch error {
        case .loadFailed:
            info = strings.myBadgesLoadFailed + "\n\n" + info
        case .saveFailed:
            info = strings.myBadgesSaveFailed + "\n\n" + info
        case .otherDevice:
            info = strings.myBadgesOtherDevice + "\n\n" + info
        }
    } else if state.loadFailed {
        info = strings.myBadgesLoadFailed + "\n\n" + info
    }
    entries.append(TelepathMyBadgesEntry(id: 102, sectionId: 1, row: .info(info)))
    // the badges as this device knows them stay on the page when the server could not be asked; it can be asked again.
    if state.loadFailed {
        entries.append(TelepathMyBadgesEntry(id: 103, sectionId: 1, row: .action(strings.myBadgesRetry, enabled: !state.isLoading)))
    }

    // the choice of description, among the shown badges that have a title; only when there is a choice.
    var titled: [(fileId: Int64, title: String)] = []
    for fileId in arrangement.left + arrangement.right {
        if let title = state.granted.first(where: { $0.customEmojiFileId == fileId })?.title, !title.isEmpty {
            titled.append((fileId, title))
        }
    }
    if titled.count >= 2 {
        let selectedFileId = titled.contains(where: { $0.fileId == arrangement.descriptionFileId }) ? arrangement.descriptionFileId : titled.first?.fileId
        entries.append(TelepathMyBadgesEntry(id: 200, sectionId: 2, row: .header(strings.myBadgesDescriptionHeader)))
        for (index, entry) in titled.enumerated() {
            entries.append(TelepathMyBadgesEntry(id: 201 + Int32(index), sectionId: 2, row: .description(fileId: entry.fileId, title: entry.title, isSelected: entry.fileId == selectedFileId)))
        }
        entries.append(TelepathMyBadgesEntry(id: 299, sectionId: 2, row: .info(strings.myBadgesDescriptionInfo)))
    }
    return entries
}

func telepathMyBadgesController(context: AccountContext) -> ViewController {
    let ownUserId = context.account.peerId.id._internalGetInt64Value()
    var initialState = TelepathMyBadgesState()
    // until the server answers, the badges as this device knows them: every granted one from the server's last answer
    // about them (hidden ones included), else the signed lookup's; laid out by this device's copy of the arrangement.
    let initialCopy = TelepathBadgeStore.shared.ownArrangement(userId: ownUserId)
    let lookupBadges = TelepathBadgeStore.shared.serverBadges(userId: ownUserId)
    if let known = TelepathBadgeStore.shared.ownGrantedBadges(userId: ownUserId) ?? lookupBadges {
        initialState.granted = known
        let copy = initialCopy ?? TelepathOwnBadgeArrangement(badges: known)
        initialState.shownArrangement = telepathMyBadgesMerged(copy, granted: known)
    }
    let initialShownArrangement = initialState.shownArrangement
    let statePromise = ValuePromise(initialState, ignoreRepeated: true)
    let stateValue = Atomic(value: initialState)
    let updateState: ((TelepathMyBadgesState) -> TelepathMyBadgesState) -> Void = { f in
        statePromise.set(stateValue.modify { f($0) })
    }
    let session = TelepathMyBadgesSession()

    let load: () -> Void = {
        let edits = session.edits
        updateState { state in
            var state = state
            state.isLoading = true
            state.loadFailed = false
            return state
        }
        TelepathOwnBadges.shared.load(account: context.account, completion: { result in
            Queue.mainQueue().async {
                switch result {
                case let .success(arrangement, granted):
                    let merged = telepathMyBadgesMerged(arrangement, granted: granted)
                    // an edit made since the load was asked is newer than this answer: its own save's answer replaces it.
                    let isCurrent = edits == session.edits && !session.isSaving
                    updateState { state in
                        var state = state
                        state.isLoading = false
                        state.granted = granted
                        state.serverArrangement = merged
                        if isCurrent {
                            state.error = nil
                            state.shownArrangement = merged
                        } else if state.error == .loadFailed || state.error == .otherDevice {
                            state.error = nil
                        }
                        return state
                    }
                    if isCurrent {
                        TelepathBadgeStore.shared.setOwnArrangement(merged, userId: ownUserId)
                    }
                case .failed, .otherDevice:
                    let isOtherDevice: Bool
                    if case .otherDevice = result {
                        isOtherDevice = true
                    } else {
                        isOtherDevice = false
                    }
                    updateState { state in
                        var state = state
                        state.isLoading = false
                        state.loadFailed = true
                        // the badges already on the page stay (emptying it took every badge off the page mid-edit);
                        // without any, the page shows the error and a retry.
                        state.error = isOtherDevice ? .otherDevice : .loadFailed
                        return state
                    }
                }
            }
        })
    }

    // one save on its way at a time (`TelepathMyBadgesSession`); called on the main queue.
    func send(_ arrangement: TelepathOwnBadgeArrangement) {
        session.isSaving = true
        TelepathOwnBadges.shared.save(account: context.account, arrangement, completion: { result in
            Queue.mainQueue().async {
                session.isSaving = false
                let queued = session.queued
                session.queued = nil
                switch result {
                case let .success(saved, granted):
                    let merged = telepathMyBadgesMerged(saved, granted: granted)
                    updateState { state in
                        var state = state
                        state.serverArrangement = merged
                        state.granted = granted
                        state.loadFailed = false
                        // a newer edit waiting to go stays on the page; its own answer comes next.
                        if queued == nil {
                            state.shownArrangement = merged
                            state.error = nil
                        }
                        return state
                    }
                    if queued == nil {
                        TelepathBadgeStore.shared.setOwnArrangement(merged, userId: ownUserId)
                        // the signed answers now carry the arrangement: ask for them again (after any lookup already
                        // on its way, whose answer may predate the save).
                        TelepathBadgeStore.shared.reload(userId: ownUserId)
                    }
                case .failed, .otherDevice:
                    if queued == nil {
                        let error: TelepathMyBadgesError
                        if case .otherDevice = result {
                            error = .otherDevice
                        } else {
                            error = .saveFailed
                        }
                        // back to what the server is known to keep, else to what the page opened with; never to nothing
                        // (a failure before the server's first answer used to empty the page and the profile's badges).
                        let serverArrangement = stateValue.with { $0.serverArrangement }
                        updateState { state in
                            var state = state
                            if let fallback = serverArrangement ?? initialShownArrangement {
                                state.shownArrangement = fallback
                            }
                            state.error = error
                            return state
                        }
                        TelepathBadgeStore.shared.setOwnArrangement(serverArrangement ?? initialCopy, userId: ownUserId)
                    }
                }
                if let queued {
                    send(queued)
                }
            }
        })
    }

    let save: (TelepathOwnBadgeArrangement) -> Void = { arrangement in
        session.edits += 1
        updateState { state in
            var state = state
            state.shownArrangement = arrangement
            state.error = nil
            return state
        }
        // shown at once everywhere this account's badges are drawn, before the server answers.
        TelepathBadgeStore.shared.setOwnArrangement(arrangement, userId: ownUserId)
        if session.isSaving {
            session.queued = arrangement
        } else {
            send(arrangement)
        }
    }

    let arguments = TelepathMyBadgesArguments(context: context, retry: {
        load()
    }, update: { arrangement in
        save(arrangement)
    }, selectDescription: { fileId in
        guard var arrangement = stateValue.with({ $0.shownArrangement }), arrangement.descriptionFileId != fileId else {
            return
        }
        arrangement.descriptionFileId = fileId
        save(arrangement)
    })

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)
    let accountPeer = context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, statePromise.get(), accountPeer, flagsUpdated)
    |> map { presentationData, state, accountPeer, _ -> (ItemListControllerState, (ItemListNodeState, TelepathMyBadgesArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let name = accountPeer?.compactDisplayTitle ?? ""
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.myBadges), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: telepathMyBadgesEntries(strings: strings, state: state, name: name), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    load()

    return ItemListController(context: context, state: signal)
}
