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
import WallpaperBackgroundNode
import ComponentFlow
import EmojiStatusComponent
import EmojiStatusSelectionComponent
import EntityKeyboard

// Telepath: the quick reactions of telepath's appearance settings (`TelepathFlags.quickReactions`), shown the way a
// message's context menu draws them: the reaction bar above an incoming message, on the chat wallpaper. a tap on a
// reaction opens the picker to replace it, a long press drags it to another place.
// laid out on the main queue as telegram's `ReactionChatPreviewItem` is.

public final class TelepathQuickReactionsPreviewItem: ListViewItem, ItemListItem {
    let context: AccountContext
    let presentationData: PresentationData
    let systemStyle: ItemListSystemStyle
    let author: TelegramUser
    let chatTitle: String
    let messageText: String
    let reactions: [MessageReaction.Reaction]
    let availableReactions: AvailableReactions?
    let selectReaction: (Int, UIView) -> Void
    let moveReaction: (Int, Int) -> Void
    public let sectionId: ItemListSectionId

    public init(context: AccountContext, presentationData: PresentationData, systemStyle: ItemListSystemStyle = .glass, author: TelegramUser, chatTitle: String, messageText: String, reactions: [MessageReaction.Reaction], availableReactions: AvailableReactions?, selectReaction: @escaping (Int, UIView) -> Void, moveReaction: @escaping (Int, Int) -> Void, sectionId: ItemListSectionId) {
        self.context = context
        self.presentationData = presentationData
        self.systemStyle = systemStyle
        self.author = author
        self.chatTitle = chatTitle
        self.messageText = messageText
        self.reactions = reactions
        self.availableReactions = availableReactions
        self.selectReaction = selectReaction
        self.moveReaction = moveReaction
        self.sectionId = sectionId
    }

    public func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        // the wallpaper and the message nodes are main-thread-only, so the whole layout runs there.
        Queue.mainQueue().async {
            let node = TelepathQuickReactionsPreviewItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))

            node.contentSize = layout.contentSize
            node.insets = layout.insets

            completion(node, {
                return (nil, { _ in apply() })
            })
        }
    }

    public func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            if let nodeValue = node() as? TelepathQuickReactionsPreviewItemNode {
                let makeLayout = nodeValue.asyncLayout()
                let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                completion(layout, { _ in
                    apply()
                })
            }
        }
    }
}

private final class TelepathQuickReactionsPreviewItemNode: ListViewItemNode {
    private let topStripeNode: ASDisplayNode
    private let bottomStripeNode: ASDisplayNode
    private let maskNode: ASImageNode

    private var backgroundNode: WallpaperBackgroundNode?
    private let messagesContainerNode: ASDisplayNode
    private let barBackgroundNode: ASDisplayNode
    // made on first use (always on the main thread) and attached in `didLoad`.
    private lazy var barContainerView = UIView()
    private var reactionViews: [ComponentHostView<Empty>] = []
    private let chevronNode: ASImageNode
    private var chevronTheme: PresentationTheme?

    private var messageNode: ListViewItemNode?
    private var avatarHeaderNode: ListViewItemHeaderNode?

    private var item: TelepathQuickReactionsPreviewItem?

    // where the icons sit in the bar, so a drag can lay them out without a whole layout pass.
    private var barGeometry: (iconWidth: CGFloat, spacing: CGFloat, sideInset: CGFloat)?
    // the icon being dragged and the place it would land on. `visualOrder` maps a place in the bar to an index in
    // `reactionViews`, so the others make room without their identities moving.
    private var draggingIndex: Int?
    private var draggingTargetIndex: Int?
    private var visualOrder: [Int] = []

    init() {
        self.topStripeNode = ASDisplayNode()
        self.topStripeNode.isLayerBacked = true
        self.bottomStripeNode = ASDisplayNode()
        self.bottomStripeNode.isLayerBacked = true
        self.maskNode = ASImageNode()

        self.messagesContainerNode = ASDisplayNode()
        self.messagesContainerNode.clipsToBounds = true
        self.messagesContainerNode.transform = CATransform3DMakeScale(1.0, -1.0, 1.0)

        self.barBackgroundNode = ASDisplayNode()
        self.barBackgroundNode.isLayerBacked = true
        self.chevronNode = ASImageNode()
        self.chevronNode.displaysAsynchronously = false

        super.init(layerBacked: false)

        self.clipsToBounds = true
        self.addSubnode(self.messagesContainerNode)
        self.addSubnode(self.barBackgroundNode)
        self.addSubnode(self.chevronNode)
    }

    override func didLoad() {
        super.didLoad()

        self.view.addSubview(self.barContainerView)

        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(self.barTapped(_:)))
        self.barContainerView.addGestureRecognizer(tapRecognizer)

        let longPressRecognizer = UILongPressGestureRecognizer(target: self, action: #selector(self.barLongPressed(_:)))
        longPressRecognizer.minimumPressDuration = 0.25
        self.barContainerView.addGestureRecognizer(longPressRecognizer)
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }

    private func reactionIndex(at location: CGPoint) -> Int? {
        for i in 0 ..< self.reactionViews.count {
            // generous vertically, exact horizontally: the gaps between the icons are the only place a touch means
            // nothing.
            var hitFrame = self.reactionViews[i].frame
            hitFrame.origin.y = 0.0
            hitFrame.size.height = self.barContainerView.bounds.height
            if hitFrame.contains(location) {
                return i
            }
        }
        return nil
    }

    private func iconX(position: Int) -> CGFloat {
        guard let geometry = self.barGeometry else {
            return 0.0
        }
        return geometry.sideInset + CGFloat(position) * (geometry.iconWidth + geometry.spacing)
    }

    // puts every icon but the dragged one where its current place calls for.
    private func layoutIconsForDrag() {
        for position in 0 ..< self.visualOrder.count {
            let index = self.visualOrder[position]
            if index == self.draggingIndex || index >= self.reactionViews.count {
                continue
            }
            let view = self.reactionViews[index]
            let frame = CGRect(origin: CGPoint(x: self.iconX(position: position), y: view.frame.origin.y), size: view.frame.size)
            UIView.animate(withDuration: 0.2, delay: 0.0, options: [.curveEaseOut], animations: {
                view.frame = frame
            }, completion: nil)
        }
    }

    @objc private func barLongPressed(_ recognizer: UILongPressGestureRecognizer) {
        guard let item = self.item, let geometry = self.barGeometry else {
            return
        }
        let location = recognizer.location(in: self.barContainerView)

        switch recognizer.state {
        case .began:
            guard let index = self.reactionIndex(at: location) else {
                return
            }
            self.draggingIndex = index
            self.draggingTargetIndex = index
            self.visualOrder = Array(0 ..< self.reactionViews.count)
            let view = self.reactionViews[index]
            self.barContainerView.bringSubviewToFront(view)
            UIView.animate(withDuration: 0.15, animations: {
                // the lift is the only sign the icon is carried rather than tapped.
                view.transform = CGAffineTransform(scaleX: 1.25, y: 1.25)
            })
        case .changed:
            guard let draggingIndex = self.draggingIndex, draggingIndex < self.reactionViews.count else {
                return
            }
            let view = self.reactionViews[draggingIndex]
            // `center` rather than `frame`: the lifted icon carries a scale transform.
            view.center = CGPoint(x: location.x, y: self.barContainerView.bounds.height / 2.0)

            let step = max(1.0, geometry.iconWidth + geometry.spacing)
            let rawPosition = (location.x - geometry.sideInset - geometry.iconWidth / 2.0) / step
            let target = max(0, min(self.visualOrder.count - 1, Int(rawPosition.rounded())))
            if target != self.draggingTargetIndex {
                self.draggingTargetIndex = target
                var order = self.visualOrder
                if let currentPosition = order.firstIndex(of: draggingIndex) {
                    order.remove(at: currentPosition)
                }
                order.insert(draggingIndex, at: min(target, order.count))
                self.visualOrder = order
                self.layoutIconsForDrag()
            }
        case .ended, .cancelled, .failed:
            guard let draggingIndex = self.draggingIndex, draggingIndex < self.reactionViews.count else {
                self.draggingIndex = nil
                self.draggingTargetIndex = nil
                return
            }
            let view = self.reactionViews[draggingIndex]
            let target = self.draggingTargetIndex ?? draggingIndex
            let targetX = self.iconX(position: target)
            UIView.animate(withDuration: 0.2, animations: {
                view.transform = .identity
                view.frame = CGRect(origin: CGPoint(x: targetX, y: view.frame.origin.y), size: view.frame.size)
            })
            self.draggingIndex = nil
            self.draggingTargetIndex = nil
            if target != draggingIndex {
                // the stored order comes back as a fresh item with the icons in this order; the animation above
                // bridges the two.
                item.moveReaction(draggingIndex, target)
            }
        default:
            break
        }
    }

    @objc private func barTapped(_ recognizer: UITapGestureRecognizer) {
        guard let item = self.item, case .ended = recognizer.state else {
            return
        }
        let location = recognizer.location(in: self.barContainerView)
        if let index = self.reactionIndex(at: location) {
            item.selectReaction(index, self.reactionViews[index])
        }
    }

    func asyncLayout() -> (_ item: TelepathQuickReactionsPreviewItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        let currentMessageNode = self.messageNode
        var currentBackgroundNode = self.backgroundNode

        return { [weak self] item, params, neighbors in
            let presentationData = item.presentationData
            let theme = presentationData.theme

            if currentBackgroundNode == nil {
                currentBackgroundNode = createWallpaperBackgroundNode(context: item.context, forChatDisplay: false)
            }
            currentBackgroundNode?.update(wallpaper: presentationData.chatWallpaper, animated: false)
            currentBackgroundNode?.updateBubbleTheme(bubbleTheme: theme, bubbleCorners: presentationData.chatBubbleCorners)

            // a group chat, so the message lays out with the author's avatar and name, as the context menu shows it.
            let groupPeerId = EnginePeer.Id(namespace: Namespaces.Peer.CloudGroup, id: EnginePeer.Id.Id._internalFromInt64Value(1))
            let authorPeer = item.author

            var peers = EngineSimpleDictionary<EnginePeer.Id, EngineRawPeer>()
            peers[groupPeerId] = TelegramGroup(id: groupPeerId, title: item.chatTitle, photo: [], participantCount: 2, role: .member, membership: .Member, flags: [], defaultBannedRights: nil, migrationReference: nil, creationDate: 0, version: 0)
            peers[authorPeer.id] = authorPeer
            let messages = EngineSimpleDictionary<EngineMessage.Id, EngineRawMessage>()

            let message = EngineRawMessage(stableId: 1, stableVersion: 0, id: EngineMessage.Id(peerId: groupPeerId, namespace: 0, id: 1), globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: nil, timestamp: telepathQuickReactionsPreviewTimestamp(), flags: [.Incoming], tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: nil, author: authorPeer, text: item.messageText, attributes: [], media: [], peers: peers, associatedMessages: messages, associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:])

            let messageItem = item.context.sharedContext.makeChatMessagePreviewItem(context: item.context, messages: [EngineMessage(message)], theme: theme, strings: presentationData.strings, wallpaper: presentationData.chatWallpaper, fontSize: presentationData.chatFontSize, chatBubbleCorners: presentationData.chatBubbleCorners, dateTimeFormat: presentationData.dateTimeFormat, nameOrder: presentationData.nameDisplayOrder, forcedResourceStatus: nil, tapMessage: nil, clickThroughMessage: nil, backgroundNode: currentBackgroundNode, availableReactions: nil, accountPeer: nil, isCentered: false, isPreview: true, isStandalone: false, rank: nil, rankRole: nil, isGiftMessageComposerPreview: false, activateGiftMessageInput: nil)
            let headerItem = item.context.sharedContext.makeChatMessageAvatarHeaderItem(context: item.context, timestamp: telepathQuickReactionsPreviewTimestamp(), peer: EnginePeer(authorPeer), message: EngineMessage(message), theme: theme, strings: presentationData.strings, wallpaper: presentationData.chatWallpaper, fontSize: presentationData.chatFontSize, chatBubbleCorners: presentationData.chatBubbleCorners, dateTimeFormat: presentationData.dateTimeFormat, nameOrder: presentationData.nameDisplayOrder)

            let messageParams = ListViewItemLayoutParams(width: params.width, leftInset: params.leftInset, rightInset: params.rightInset, availableHeight: params.availableHeight)

            var messageNode: ListViewItemNode?
            if let currentMessageNode {
                messageNode = currentMessageNode
                messageItem.updateNode(async: { $0() }, node: { return currentMessageNode }, params: messageParams, neighbors: .none, animation: .None, completion: { layout, apply in
                    currentMessageNode.contentSize = layout.contentSize
                    currentMessageNode.insets = layout.insets
                    currentMessageNode.frame = CGRect(origin: currentMessageNode.frame.origin, size: CGSize(width: messageParams.width, height: layout.size.height))
                    apply(ListViewItemApply())
                })
            } else {
                messageItem.nodeConfiguredForParams(async: { $0() }, params: messageParams, synchronousLoads: false, neighbors: .none, completion: { node, apply in
                    messageNode = node
                    apply().1(ListViewItemApply())
                })
                messageNode?.subnodeTransform = CATransform3DMakeScale(-1.0, 1.0, 1.0)
            }
            messageNode?.isUserInteractionEnabled = false

            let messageHeight: CGFloat = messageNode.map { max($0.frame.height, $0.contentSize.height) } ?? 0.0

            let barHeight: CGFloat = 44.0
            let barTopInset: CGFloat = 12.0
            let barBottomSpacing: CGFloat = 10.0
            let iconSize = CGSize(width: 28.0, height: 28.0)
            let iconSpacing: CGFloat = 6.0
            let barSideInset: CGFloat = 10.0
            let chevronDiameter: CGFloat = 30.0
            let bottomInset: CGFloat = 6.0

            let visibleReactions = Array(item.reactions.prefix(TelepathFlags.quickReactionsVisibleCount))
            var barContentWidth = barSideInset * 2.0 + CGFloat(visibleReactions.count) * iconSize.width
            barContentWidth += CGFloat(max(0, visibleReactions.count - 1)) * iconSpacing
            if !visibleReactions.isEmpty {
                barContentWidth += iconSpacing + chevronDiameter
            }
            let barWidth = min(params.width - params.leftInset - params.rightInset - 32.0, barContentWidth)

            let contentSize = CGSize(width: params.width, height: barTopInset + barHeight + barBottomSpacing + messageHeight + bottomInset)
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let separatorHeight = UIScreenPixel
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)
            let layoutSize = layout.size
            // immutable copies for the apply block (no mutable local captured next to a weak one).
            let resultMessageNode = messageNode
            let resultBackgroundNode = currentBackgroundNode

            return (layout, { [weak self] in
                guard let self else {
                    return
                }
                self.item = item
                self.messagesContainerNode.frame = CGRect(origin: CGPoint(), size: contentSize)

                // the container is flipped vertically, so a node at y shows at (height - y - its height).
                let messageTop = barTopInset + barHeight + barBottomSpacing
                if let messageNode = resultMessageNode {
                    self.messageNode = messageNode
                    if messageNode.supernode == nil {
                        self.messagesContainerNode.addSubnode(messageNode)
                    }
                    let flippedY = contentSize.height - messageTop - messageHeight
                    messageNode.frame = CGRect(origin: CGPoint(x: 0.0, y: flippedY), size: CGSize(width: params.width, height: messageHeight))
                    messageNode.updateFrame(messageNode.frame, within: contentSize)
                }

                let headerNode: ListViewItemHeaderNode
                if let current = self.avatarHeaderNode {
                    headerNode = current
                    headerItem.updateNode(headerNode, previous: nil, next: headerItem)
                } else {
                    headerNode = headerItem.node(synchronousLoad: true)
                    headerNode.subnodeTransform = CATransform3DMakeScale(-1.0, 1.0, 1.0)
                    self.messagesContainerNode.addSubnode(headerNode)
                    self.avatarHeaderNode = headerNode
                }
                let headerHeight: CGFloat = 34.0
                let visualHeaderTop = messageTop + messageHeight - headerHeight - 4.0
                let headerFlippedY = contentSize.height - visualHeaderTop - headerHeight
                headerNode.frame = CGRect(origin: CGPoint(x: 0.0, y: headerFlippedY), size: CGSize(width: params.width, height: headerHeight))
                headerNode.updateLayout(size: contentSize, leftInset: params.leftInset, rightInset: params.rightInset, transition: .immediate)

                // the bar sits where the context menu puts it: above the message, on the bubble's side.
                let barFrame = CGRect(origin: CGPoint(x: params.leftInset + 16.0, y: barTopInset), size: CGSize(width: max(0.0, barWidth), height: barHeight))
                self.barBackgroundNode.frame = barFrame
                self.barBackgroundNode.backgroundColor = theme.contextMenu.backgroundColor
                self.barBackgroundNode.cornerRadius = barHeight / 2.0
                self.barContainerView.frame = barFrame

                while self.reactionViews.count > visibleReactions.count {
                    self.reactionViews.removeLast().removeFromSuperview()
                }
                while self.reactionViews.count < visibleReactions.count {
                    let view = ComponentHostView<Empty>()
                    view.isUserInteractionEnabled = false
                    self.barContainerView.addSubview(view)
                    self.reactionViews.append(view)
                }

                self.barGeometry = (iconWidth: iconSize.width, spacing: iconSpacing, sideInset: barSideInset)
                self.visualOrder = Array(0 ..< visibleReactions.count)

                for index in 0 ..< visibleReactions.count {
                    let reaction = visibleReactions[index]
                    var animationContent: EmojiStatusComponent.AnimationContent?
                    switch reaction {
                    case .builtin, .stars:
                        if let availableReactions = item.availableReactions {
                            if let available = availableReactions.reactions.first(where: { $0.value == reaction }) {
                                animationContent = .file(file: available.selectAnimation._parse())
                            }
                        }
                    case let .custom(fileId):
                        animationContent = .customEmoji(fileId: fileId)
                    }

                    let view = self.reactionViews[index]
                    view.transform = .identity
                    let iconFrame = CGRect(origin: CGPoint(x: barSideInset + CGFloat(index) * (iconSize.width + iconSpacing), y: floorToScreenPixels((barHeight - iconSize.height) / 2.0)), size: iconSize)
                    if let animationContent {
                        let _ = view.update(
                            transition: .immediate,
                            component: AnyComponent(EmojiStatusComponent(
                                context: item.context,
                                animationCache: item.context.animationCache,
                                animationRenderer: item.context.animationRenderer,
                                content: .animation(content: animationContent, size: iconSize, placeholderColor: theme.list.mediaPlaceholderColor, themeColor: theme.list.itemAccentColor, loopMode: .forever),
                                isVisibleForAnimations: true,
                                action: nil
                            )),
                            environment: {},
                            containerSize: iconSize
                        )
                    }
                    view.frame = iconFrame
                }

                // the chevron stands for the menu's "show every reaction" control; it is not a control here.
                if self.chevronTheme !== theme {
                    self.chevronTheme = theme
                    self.chevronNode.image = generateImage(CGSize(width: chevronDiameter, height: chevronDiameter), rotatedContext: { size, context in
                        context.clear(CGRect(origin: CGPoint(), size: size))
                        context.setFillColor(theme.contextMenu.secondaryColor.withMultipliedAlpha(0.2).cgColor)
                        context.fillEllipse(in: CGRect(origin: CGPoint(), size: size))
                        context.setStrokeColor(theme.contextMenu.primaryColor.cgColor)
                        context.setLineWidth(1.66)
                        context.setLineCap(.round)
                        context.setLineJoin(.round)
                        context.move(to: CGPoint(x: size.width / 2.0 - 4.5, y: size.height / 2.0 - 2.0))
                        context.addLine(to: CGPoint(x: size.width / 2.0, y: size.height / 2.0 + 2.5))
                        context.addLine(to: CGPoint(x: size.width / 2.0 + 4.5, y: size.height / 2.0 - 2.0))
                        context.strokePath()
                    })
                }
                self.chevronNode.isHidden = visibleReactions.isEmpty
                self.chevronNode.frame = CGRect(origin: CGPoint(x: barFrame.maxX - barSideInset - chevronDiameter, y: barFrame.minY + floorToScreenPixels((barHeight - chevronDiameter) / 2.0)), size: CGSize(width: chevronDiameter, height: chevronDiameter))

                if let currentBackgroundNode = resultBackgroundNode, self.backgroundNode !== currentBackgroundNode {
                    self.backgroundNode = currentBackgroundNode
                    self.insertSubnode(currentBackgroundNode, at: 0)
                }
                if let backgroundNode = self.backgroundNode {
                    backgroundNode.frame = CGRect(origin: CGPoint(), size: contentSize)
                    backgroundNode.updateLayout(size: contentSize, displayMode: .aspectFill, transition: .immediate)
                }

                self.topStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor
                self.bottomStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor
                if self.topStripeNode.supernode == nil {
                    self.insertSubnode(self.topStripeNode, at: 1)
                }
                if self.bottomStripeNode.supernode == nil {
                    self.insertSubnode(self.bottomStripeNode, at: 2)
                }
                if self.maskNode.supernode == nil {
                    self.insertSubnode(self.maskNode, at: 3)
                }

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
                self.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(theme, top: hasTopCorners, bottom: hasBottomCorners, glass: item.systemStyle == .glass) : nil

                self.topStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: layoutSize.width, height: separatorHeight))
                self.bottomStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: contentSize.height - separatorHeight), size: CGSize(width: layoutSize.width, height: separatorHeight))
                self.maskNode.frame = CGRect(origin: CGPoint(x: params.leftInset, y: 0.0), size: CGSize(width: params.width - params.leftInset - params.rightInset, height: contentSize.height))
            })
        }
    }
}

/// Telepath: opens the reaction picker over the tapped quick reaction and puts the chosen one in its place. `reactions`
/// is the list the preview shows; the first edit writes it all down, since from then on the stored list is what the
/// menu follows.
public func telepathPresentQuickReactionPicker(context: AccountContext, reactions: [MessageReaction.Reaction], availableReactions: AvailableReactions?, index: Int, sourceView: UIView) {
    if index < 0 || index >= reactions.count {
        return
    }

    var selectedItems = Set<EngineMedia.Id>()
    switch reactions[index] {
    case let .custom(fileId):
        selectedItems.insert(EngineMedia.Id(namespace: Namespaces.Media.CloudFile, id: fileId))
    case .builtin, .stars:
        if let availableReactions, let available = availableReactions.reactions.first(where: { $0.value == reactions[index] }) {
            selectedItems.insert(available.selectAnimation.fileId)
        }
    }

    let controller = EmojiStatusSelectionController(
        context: context,
        mode: .telepathReactionSelection(completion: { reaction in
            guard let reaction else {
                return
            }
            var updated = reactions
            if let existingIndex = updated.firstIndex(of: reaction), existingIndex != index {
                // the bar cannot offer one reaction twice, so the replaced one takes the duplicate's place.
                updated[existingIndex] = updated[index]
            }
            updated[index] = reaction
            TelepathFlags.quickReactions = updated.compactMap(TelepathFlags.formatQuickReaction)
        }),
        sourceView: sourceView,
        emojiContent: EmojiPagerContentComponent.emojiInputData(
            context: context,
            animationCache: context.animationCache,
            animationRenderer: context.animationRenderer,
            isStandalone: false,
            subject: .quickReaction,
            hasTrending: false,
            topReactionItems: [],
            areUnicodeEmojiEnabled: false,
            areCustomEmojiEnabled: true,
            chatPeerId: context.account.peerId,
            selectedItems: selectedItems
        ),
        currentSelection: nil,
        destinationItemView: { [weak sourceView] in
            return sourceView
        }
    )
    context.sharedContext.presentGlobalController(controller, nil)
}

/// Telepath: moves one quick reaction to another place. as with an edit, the first move writes the whole list down.
public func telepathMoveQuickReaction(reactions: [MessageReaction.Reaction], fromIndex: Int, toIndex: Int) {
    if fromIndex < 0 || fromIndex >= reactions.count || toIndex < 0 || toIndex >= reactions.count || fromIndex == toIndex {
        return
    }
    var updated = reactions
    let reaction = updated.remove(at: fromIndex)
    updated.insert(reaction, at: toIndex)
    TelepathFlags.quickReactions = updated.compactMap(TelepathFlags.formatQuickReaction)
}

/// the preview message's time: 7:40 am on the device's clock, which the message draws as the chat draws any time
/// (12 or 24 hours, as the app's time format is). a preview bubble formats its time as a full date unless the timestamp
/// is at most 100000 (`stringForMessageTimestampStatus`), so the time is taken within the first day of 1970: the local
/// 7:40 folded into 0..<86400, with the zone's offset read at that very moment.
private func telepathQuickReactionsPreviewTimestamp() -> Int32 {
    let localTime: Int32 = 7 * 60 * 60 + 40 * 60
    let day: Int32 = 24 * 60 * 60
    var timestamp = localTime
    for _ in 0 ..< 2 {
        let offset = Int32(TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: Double(timestamp))))
        timestamp = ((localTime - offset) % day + day) % day
    }
    return timestamp
}
