import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import AccountContext
import WallpaperBackgroundNode
import ChatMessageItemImpl
import ChatMessageItemView
import ChatMessageBubbleItemNode
import TemporaryCachedPeerDataManager
import ChatMessageTextBubbleContentNode
import InvisibleInkDustNode

// Telepath: the shot. renders a run of real messages the way the chat would draw them, standalone, and hands back a
// UIImage of the result.
//
// The node is built out of the same `makeChatMessagePreviewItem` items the theme and rank previews
// use, so bubble merging, name colors, replies, albums and custom emoji all come for free. Two
// things differ from those previews and both are load-bearing:
//
//  * The items are built with `backgroundNode: nil`. A bubble that is handed a wallpaper node draws
//    its backdrop through a `PortalView`, and portal views are invisible to `drawHierarchy` and to
//    `CALayer.render(in:)` — they would come out of the exported image as holes. The wallpaper is
//    drawn here instead, as a plain sibling behind the bubbles.
//  * The theme is a private copy carrying `forceSync` (text has to be on screen before we snapshot,
//    not one runloop later) and, when the date is hidden, `telepathHideMessageStatus`.
//
// The node sizes itself to its content: `update` returns the size and the caller is expected to set
// the frame to it, the same contract an `asyncLayout` node has with its list.
public final class MessageShotRenderNode: ASDisplayNode {
    public struct Parameters {
        public var theme: PresentationTheme
        public var wallpaper: TelegramWallpaper
        public var strings: PresentationStrings
        public var fontSize: PresentationFontSize
        public var chatBubbleCorners: PresentationChatBubbleCorners
        public var dateTimeFormat: PresentationDateTimeFormat
        public var nameDisplayOrder: PresentationPersonNameOrder
        /// What the shot shows (telepath ▸ messages ▸ shot).
        public var options: TelepathShotSettings

        public init(
            theme: PresentationTheme,
            wallpaper: TelegramWallpaper,
            strings: PresentationStrings,
            fontSize: PresentationFontSize,
            chatBubbleCorners: PresentationChatBubbleCorners,
            dateTimeFormat: PresentationDateTimeFormat,
            nameDisplayOrder: PresentationPersonNameOrder,
            options: TelepathShotSettings
        ) {
            self.theme = theme
            self.wallpaper = wallpaper
            self.strings = strings
            self.fontSize = fontSize
            self.chatBubbleCorners = chatBubbleCorners
            self.dateTimeFormat = dateTimeFormat
            self.nameDisplayOrder = nameDisplayOrder
            self.options = options
        }
    }

    private static let verticalPadding: CGFloat = 10.0
    private static let horizontalPadding: CGFloat = 10.0

    private let context: AccountContext
    private let messageGroups: [[EngineRawMessage]]

    public var hasOwnMessages: Bool {
        return self.visibleMessageGroups.contains { group in
            group.contains { $0.author?.id == self.context.account.peerId }
        }
    }


    private let containerNode: ASDisplayNode
    private var backgroundNode: WallpaperBackgroundNode?
    private var goldenFrameNode: MessageShotFrameNode?

    private var messageNodes: [ListViewItemNode] = []
    private var hiddenReplyMessageIds: Set<EngineMessage.Id> = []

    /// Messages swiped out of the shot. An album goes as a whole: any of its ids takes its group out.
    private var removedMessageIds: Set<EngineMessage.Id> = []
    /// Text hidden in the shot under a spoiler, as UTF-16 ranges of each message's text. Only the shot's copy of
    /// the message carries the spoiler; the message itself is never changed.
    private var hiddenTextRanges: [EngineMessage.Id: [Range<Int>]] = [:]

    /// What the items were last built from, so one message can be built again without a full rebuild.
    private var currentParameters: Parameters?
    private var currentItemTheme: PresentationTheme?
    /// The first message id of each node's group, in `messageNodes` order.
    private var messageNodeGroupKeys: [EngineMessage.Id] = []

    private static let changeAnimationDuration: Double = 0.4

    /// Presents the text selection menu (the sheet's global overlay).
    public var presentController: ((ViewController, Any?) -> Void)?
    /// The node the text selection menu positions itself against.
    public var menuRootNode: (() -> ASDisplayNode?)?

    private lazy var shotHooks: ChatMessageShotItemHooks = ChatMessageShotItemHooks(
        rootNode: { [weak self] in
            return self?.menuRootNode?()
        },
        present: { [weak self] controller, arguments in
            self?.presentController?(controller, arguments)
        },
        toggleHiddenTextTitle: { [weak self] messageId, range in
            guard let self else {
                return nil
            }
            let strings = TelepathStrings(self.context.sharedContext.currentPresentationData.with { $0 }.strings)
            if self.hiddenTextRanges[messageId]?.contains(where: { $0.overlaps(range) }) ?? false {
                return strings.shotShowText
            }
            if self.hideableRange(messageId: messageId, range: range) == nil {
                return nil
            }
            return strings.shotHideText
        },
        toggleHiddenText: { [weak self] messageId, range in
            self?.toggleHiddenText(messageId: messageId, range: range)
        },
        removeMessage: { [weak self] messageId in
            self?.removeMessage(messageId: messageId)
        }
    )

    /// The groups still in the shot, oldest first.
    private var visibleMessageGroups: [[EngineRawMessage]] {
        if self.removedMessageIds.isEmpty {
            return self.messageGroups
        }
        return self.messageGroups.filter { group in
            return !group.contains(where: { self.removedMessageIds.contains($0.id) })
        }
    }

    /// Hides the selected text, or shows it again when the selection runs over text that is already hidden.
    private func toggleHiddenText(messageId: EngineMessage.Id, range: Range<Int>) {
        guard !range.isEmpty else {
            return
        }
        var ranges = self.hiddenTextRanges[messageId] ?? []
        if ranges.contains(where: { $0.overlaps(range) }) {
            ranges.removeAll(where: { $0.overlaps(range) })
        } else if let hideableRange = self.hideableRange(messageId: messageId, range: range) {
            ranges.append(hideableRange)
        } else {
            return
        }
        self.hiddenTextRanges[messageId] = ranges.isEmpty ? nil : ranges
        self.updateMessagesInPlace(crossfadingMessageIds: [messageId])
    }

    /// The selection without the spaces at its ends, or nil when nothing else is selected: a spoiler over blank
    /// space hides nothing.
    private func hideableRange(messageId: EngineMessage.Id, range: Range<Int>) -> Range<Int>? {
        guard let message = self.messageGroups.lazy.flatMap({ $0 }).first(where: { $0.id == messageId }) else {
            return nil
        }
        let text = message.text as NSString
        var lower = max(0, min(range.lowerBound, text.length))
        var upper = max(lower, min(range.upperBound, text.length))
        func isBlank(_ index: Int) -> Bool {
            let unit = text.character(at: index)
            if unit == 0x200B || unit == 0x200C || unit == 0x200D || unit == 0x2060 || unit == 0xFEFF {
                return true
            }
            guard let scalar = UnicodeScalar(unit) else {
                return false
            }
            return CharacterSet.whitespacesAndNewlines.contains(scalar)
        }
        while lower < upper, isBlank(lower) {
            lower += 1
        }
        while upper > lower, isBlank(upper - 1) {
            upper -= 1
        }
        return lower < upper ? lower ..< upper : nil
    }

    /// Takes a message (its whole album) out of the shot. The last one stays: a shot of nothing has nothing to send.
    private func removeMessage(messageId: EngineMessage.Id) {
        guard let group = self.messageGroups.first(where: { $0.contains(where: { $0.id == messageId }) }) else {
            return
        }
        if self.visibleMessageGroups.count <= 1 {
            return
        }
        for message in group {
            self.removedMessageIds.insert(message.id)
        }
        self.updateMessagesInPlace(crossfadingMessageIds: [])
    }

    /// The messages changed: build the bubbles again on the owner's next pass.
    private func invalidateMessages() {
        self.currentLayout = nil
        self.contentInvalidated?(false)
    }

    /// Applies a hidden-text or removal change to the nodes already on screen rather than building them all again,
    /// which reloaded every avatar and emoji and made the whole preview blink. Changed bubbles cross-fade, a removed
    /// one fades out, and the rest slide into place (the sheet follows with the same spring).
    private func updateMessagesInPlace(crossfadingMessageIds: Set<EngineMessage.Id>) {
        guard self.currentLayout != nil, let parameters = self.currentParameters, let theme = self.currentItemTheme, self.messageNodes.count == self.items.count, self.messageNodeGroupKeys.count == self.messageNodes.count else {
            self.invalidateMessages()
            return
        }
        let oldKeys = self.messageNodeGroupKeys
        var nodesByKey: [EngineMessage.Id: ListViewItemNode] = [:]
        for (key, node) in zip(oldKeys, self.messageNodes) {
            nodesByKey[key] = node
        }

        var nodes: [ListViewItemNode] = []
        var keys: [EngineMessage.Id] = []
        var items: [ListViewItem] = []
        var crossfadeKeys = Set<EngineMessage.Id>()
        for group in self.visibleMessageGroups.reversed() {
            guard let key = group.first?.id, let node = nodesByKey.removeValue(forKey: key) else {
                self.invalidateMessages()
                return
            }
            if group.contains(where: { crossfadingMessageIds.contains($0.id) }) {
                crossfadeKeys.insert(key)
            }
            nodes.append(node)
            keys.append(key)
            items.append(self.makeItem(group: group, parameters: parameters, theme: theme))
        }
        // A bubble whose neighbours changed merges differently (corners, tail, name), so it cross-fades too.
        for (index, key) in keys.enumerated() {
            guard let oldIndex = oldKeys.firstIndex(of: key) else {
                continue
            }
            let previous = index > 0 ? keys[index - 1] : nil
            let next = index < keys.count - 1 ? keys[index + 1] : nil
            let oldPrevious = oldIndex > 0 ? oldKeys[oldIndex - 1] : nil
            let oldNext = oldIndex < oldKeys.count - 1 ? oldKeys[oldIndex + 1] : nil
            if previous != oldPrevious || next != oldNext {
                crossfadeKeys.insert(key)
            }
        }

        for (key, node) in zip(keys, nodes) where crossfadeKeys.contains(key) {
            MessageShotRenderNode.crossfade(node)
        }

        // The swipe springs the bubble back into place; fading it out as it does reads as the swipe taking it away.
        for node in nodesByKey.values {
            if let itemView = node as? ChatMessageItemView {
                itemView.updateAttachedAvatarNodeOffset(offset: 0.0, transition: .animated(duration: 0.3, curve: .spring))
            }
            node.setAttachedHeaderNodes([])
            node.isUserInteractionEnabled = false
            node.layer.animateAlpha(from: CGFloat(node.alpha), to: 0.0, duration: 0.2, removeOnCompletion: false, completion: { [weak node] _ in
                node?.removeFromSupernode()
            })
        }

        self.items = items
        self.messageNodes = nodes
        self.messageNodeGroupKeys = keys
        self.applyItemsToNodes()
        self.updateReplyDimming()
        self.activateTextSelection()
        self.positionNodes(width: self.layoutWidth, animated: true)
        self.contentInvalidated?(true)
    }

    /// Covers the node with a picture of how it looked and fades that away, so the change underneath appears softly.
    private static func crossfade(_ node: ListViewItemNode) {
        guard let snapshotView = node.view.snapshotView(afterScreenUpdates: false) else {
            return
        }
        snapshotView.isUserInteractionEnabled = false
        snapshotView.frame = CGRect(origin: node.bounds.origin, size: node.bounds.size)
        node.view.addSubview(snapshotView)
        snapshotView.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.25, removeOnCompletion: false, completion: { [weak snapshotView] _ in
            snapshotView?.removeFromSuperview()
        })
    }

    private func makeItem(group: [EngineRawMessage], parameters: Parameters, theme: PresentationTheme) -> ListViewItem {
        let options = parameters.options
        let groupRank = self.rank(for: group)
        // A preview item like the theme and rank previews (`makeChatMessagePreviewItem`), with the text drawn
        // rather than as placeholder bars, plus the sheet's editing: text selection hides text in the shot and
        // the reply swipe takes the message out of it.
        return self.context.sharedContext.makeChatMessageShotItem(
            context: self.context,
            messages: group.map { message in
                return EngineMessage(telepathShotMessage(self.applyingHiddenText(messageForShot(message, options: options)), accountPeerId: self.context.account.peerId, showOwnMessagesAsIncoming: options.ownMessagesAsIncoming, showUserpics: options.showUserpics, showDate: options.showDate))
            },
            theme: theme,
            strings: parameters.strings,
            wallpaper: parameters.wallpaper,
            fontSize: parameters.fontSize,
            chatBubbleCorners: parameters.chatBubbleCorners,
            dateTimeFormat: parameters.dateTimeFormat,
            nameOrder: parameters.nameDisplayOrder,
            availableReactions: self.availableReactions,
            rank: groupRank?.rank,
            rankRole: groupRank?.role,
            unreadMessageIds: self.unreadMessageIds,
            hooks: self.shotHooks
        )
    }

    /// Lays each node out again from its item (the same item or a new one for the same messages).
    private func applyItemsToNodes() {
        let itemParams = MessageShotRenderNode.layoutParams(width: self.layoutWidth)
        for i in 0 ..< self.items.count {
            let itemNode = self.messageNodes[i]
            self.items[i].updateNode(async: { $0() }, node: {
                return itemNode
            }, params: itemParams, neighbors: ListViewItemNeighbors(previous: i == 0 ? nil : self.items[i - 1].neighborDescriptor, next: i == self.items.count - 1 ? nil : self.items[i + 1].neighborDescriptor), animation: .None, completion: { layout, apply in
                itemNode.contentSize = layout.contentSize
                itemNode.insets = layout.insets
                itemNode.frame = CGRect(origin: itemNode.frame.origin, size: CGSize(width: itemParams.width, height: layout.size.height))

                apply(ListViewItemApply())
            })
        }
    }

    /// The shot's copy of a message, with the hidden text under spoilers.
    private func applyingHiddenText(_ message: EngineRawMessage) -> EngineRawMessage {
        guard let ranges = self.hiddenTextRanges[message.id], !ranges.isEmpty else {
            return message
        }
        let length = (message.text as NSString).length
        var entities: [MessageTextEntity] = []
        for attribute in message.attributes {
            if let attribute = attribute as? TextEntitiesMessageAttribute {
                entities = attribute.entities
            }
        }
        for range in ranges {
            let clamped = max(0, min(range.lowerBound, length)) ..< max(0, min(range.upperBound, length))
            if !clamped.isEmpty {
                entities.append(MessageTextEntity(range: clamped, type: .Spoiler))
            }
        }
        var attributes = message.attributes.filter { !($0 is TextEntitiesMessageAttribute) }
        attributes.append(TextEntitiesMessageAttribute(entities: entities))
        return message.withUpdatedAttributes(attributes)
    }

    /// Text bubbles make their selection layer only while extracted to a context menu, as in the chat. In the sheet
    /// it stays on, so a long press on any text starts a selection.
    private func activateTextSelection() {
        self.forEachTextContentNode { $0.updateIsExtractedToContextPreview(true) }
    }

    private func forEachTextContentNode(_ f: (ChatMessageTextBubbleContentNode) -> Void) {
        for case let node as ChatMessageBubbleItemNode in self.messageNodes {
            for contentNode in node.contentNodes {
                if let textNode = contentNode as? ChatMessageTextBubbleContentNode {
                    f(textNode)
                }
            }
        }
    }

    /// Spoiler dust is an animated emitter that `CALayer.render(in:)` does not capture; draw it still on top, or
    /// hidden text would leave an empty gap in the picture.
    private func drawSpoilerDust(in context: CGContext) {
        var dustNodes: [InvisibleInkDustNode] = []
        func collect(_ view: UIView) {
            if view.isHidden || view.alpha <= 0.01 {
                return
            }
            if let dustNode = view.asyncdisplaykit_node as? InvisibleInkDustNode {
                dustNodes.append(dustNode)
                return
            }
            for subview in view.subviews {
                collect(subview)
            }
        }
        collect(self.view)

        for dustNode in dustNodes {
            // The container's and the items' rotations cancel out on the way, so the converted rect keeps the
            // node's own orientation.
            let frame = dustNode.view.convert(dustNode.view.bounds, to: self.view)
            if !frame.intersects(self.view.bounds) {
                continue
            }
            context.saveGState()
            context.translateBy(x: frame.minX, y: frame.minY)
            dustNode.drawStaticDust(in: context)
            context.restoreGState()
        }
    }

    @discardableResult
    public func toggleReply(at point: CGPoint) -> Bool {
        for case let node as ChatMessageBubbleItemNode in self.messageNodes {
            guard let id = node.item?.message.id, let frame = node.snapshotReplyFrame else { continue }
            let localPoint = self.view.convert(point, to: node.view)
            if frame.contains(localPoint) {
                if !self.hiddenReplyMessageIds.insert(id).inserted {
                    self.hiddenReplyMessageIds.remove(id)
                }
                node.setSnapshotReplyDimmed(self.hiddenReplyMessageIds.contains(id))
                return true
            }
        }
        return false
    }

    private func updateReplyDimming() {
        for case let node as ChatMessageBubbleItemNode in self.messageNodes {
            if let id = node.item?.message.id {
                node.setSnapshotReplyDimmed(self.hiddenReplyMessageIds.contains(id))
            }
        }
    }

    private var headerNodes: [ListViewItemHeaderNode] = []

    /// Kept so the nodes can be laid out again in place. Rebuilding them instead would throw away
    /// whatever the bubbles hold that is not in the message — a rich message's expanded blocks, for
    /// one, which would snap shut the moment the sheet re-measured.
    private var items: [ListViewItem] = []
    private var currentLayout: (width: CGFloat, configurationId: Int)?

    private var renderedSize = CGSize()
    /// Avatars are left out of the image when the options say so; the crop then closes the gap.
    private var showsUserpics = true
    private var exportScale: CGFloat = MessageShotImageQuality.renderScale
    /// The width the messages are laid out at: the chat's, or wider for small messages.
    private var layoutWidth: CGFloat = 0.0
    /// Whether the picture is cropped to the bubbles (large messages) or keeps the whole width.
    private var cropsToContent = false
    /// The density the golden frame's pieces were snapped to, which the export must then use as
    /// is (see `MessageShotFrameNode.update`). Nil without a frame.
    private var framedExportScale: CGFloat?
    /// What to paint behind the bubbles when the destination cannot carry an alpha channel.
    private var flattenedBackgroundColor: UIColor?

    /// The chat fills each entry's rank from the peer's admin ranks; a preview item is handed raw
    /// messages and has none, so an owner's or admin's tag fell back to the plain `rank` message
    /// attribute — which carries the text but not whether it belongs to an owner or an admin, and
    /// the bubble colours the tag (and draws its pill) only for those two. Read from the same
    /// source the chat reads, so the shot tags a peer exactly the way the chat above it does.
    private var adminRanks: [EnginePeer.Id: CachedChannelAdminRank] = [:]
    private var adminRanksDisposable: Disposable?

    /// The standard reactions' icons. A reaction names its emoji only by value; the bubble looks the icon up in this
    /// list, which a preview item is not handed, so a shot drew each standard reaction as an empty pill with only the
    /// reactors' avatars. Custom-emoji reactions carry their own file and never needed it.
    private var availableReactions: AvailableReactions?
    private var availableReactionsDisposable: Disposable?

    /// Something the layout depends on arrived after the node was built. The owner re-runs `update`
    /// (the cached layout has already been dropped, so it rebuilds rather than returning the size).
    /// The flag says whether the change should animate (an edit in the sheet) or land at once.
    public var contentInvalidated: ((Bool) -> Void)?

    private let expandedAudioTranscriptionMessageIds: Set<EngineMessage.Id>
    /// The messages the chat draws unread (one tick). A preview item is not handed the chat's read state, so without
    /// these every outgoing message showed two ticks in the shot whether the peer had read it or not.
    private let unreadMessageIds: Set<EngineMessage.Id>

    public init(context: AccountContext, messages: [EngineRawMessage], expandedAudioTranscriptionMessageIds: Set<EngineMessage.Id>, unreadMessageIds: Set<EngineMessage.Id> = []) {
        self.context = context
        self.expandedAudioTranscriptionMessageIds = expandedAudioTranscriptionMessageIds
        self.unreadMessageIds = unreadMessageIds
        self.messageGroups = groupMessagesForShot(messages)

        self.containerNode = ASDisplayNode()
        // The chat list is bottom-up, so every message item node draws itself upside down. Undoing
        // that on the container lets the items be stacked in plain top-down order below.
        self.containerNode.subnodeTransform = CATransform3DMakeRotation(CGFloat.pi, 0.0, 0.0, 1.0)

        super.init()

        // Rounded in the sheet, square in the file: the preview reads as a card, while an exported
        // corner would only be a rounded rectangle sitting on whatever background the viewer has.
        // `renderImage` drops the radius for the duration of the export.
        self.cornerRadius = 10.0
        self.clipsToBounds = true

        self.addSubnode(self.containerNode)

        if let peerId = messages.first?.id.peerId {
            self.subscribeToAdminRanks(peerId: peerId)
        }

        self.availableReactionsDisposable = (context.engine.stickers.availableReactions()
        |> deliverOnMainQueue).startStrict(next: { [weak self] availableReactions in
            guard let self, self.availableReactions != availableReactions else {
                return
            }
            self.availableReactions = availableReactions
            // Drop the cached layout so the next pass rebuilds the items with the icons in place.
            self.currentLayout = nil
            self.contentInvalidated?(false)
        })
    }

    deinit {
        self.adminRanksDisposable?.dispose()
        self.availableReactionsDisposable?.dispose()
    }

    private func subscribeToAdminRanks(peerId: EnginePeer.Id) {
        let ranks: Signal<[EnginePeer.Id: CachedChannelAdminRank], NoError>
        switch peerId.namespace {
        case Namespaces.Peer.CloudChannel:
            // The very cache entry the chat subscribes to; a shot taken from an open supergroup
            // finds it already filled.
            let entryId = cachedChannelAdminRanksEntryId(peerId: peerId)
            ranks = self.context.engine.data.subscribe(
                TelegramEngine.EngineData.Item.ItemCache.Item(collectionId: entryId.collectionId, id: entryId.key)
            )
            |> map { entry -> [EnginePeer.Id: CachedChannelAdminRank] in
                return entry?.get(CachedChannelAdminRanks.self)?.ranks ?? [:]
            }
        case Namespaces.Peer.CloudGroup:
            ranks = self.context.engine.data.subscribe(
                TelegramEngine.EngineData.Item.Peer.LegacyGroupParticipants(id: peerId)
            )
            |> map { participants -> [EnginePeer.Id: CachedChannelAdminRank] in
                guard case let .known(participants) = participants else {
                    return [:]
                }
                var result: [EnginePeer.Id: CachedChannelAdminRank] = [:]
                for participant in participants {
                    switch participant {
                    case let .member(id, _, _, rank):
                        result[id] = .member(rank)
                    case let .creator(id, rank):
                        result[id] = .creator(rank)
                    case let .admin(id, _, _, rank):
                        result[id] = .admin(rank)
                    }
                }
                return result
            }
        default:
            return
        }

        self.adminRanksDisposable = (ranks
        |> deliverOnMainQueue).startStrict(next: { [weak self] ranks in
            guard let self, self.adminRanks != ranks else {
                return
            }
            self.adminRanks = ranks
            // Drop the cached layout so the next pass rebuilds the items with the ranks in place.
            self.currentLayout = nil
            self.contentInvalidated?(false)
        })
    }

    /// The rank the chat would put on this group's author, in the shape the preview item takes it.
    private func rank(for messages: [EngineRawMessage]) -> (rank: String, role: ChatRankInfoScreenRole)? {
        guard let authorId = messages.first?.author?.id, let rank = self.adminRanks[authorId] else {
            return nil
        }
        switch rank {
        case let .creator(rank):
            // An empty string still selects the role; the bubble substitutes "owner"/"admin" for it.
            return (rank ?? "", .creator)
        case let .admin(rank):
            return (rank ?? "", .admin)
        case let .member(rank):
            guard let rank, !rank.isEmpty else {
                return nil
            }
            return (rank, .member)
        }
    }

    /// Lays the messages out for a chat `width` points wide and returns the size of the resulting
    /// image — narrower than `width` whenever the bubbles do not fill the row.
    ///
    /// `configurationId` identifies the parameters, which are not comparable. Repeating a width and
    /// a configuration returns the size already laid out instead of building the messages again: the
    /// sheet re-measures on every layout pass, and a rebuild there would drop the bubbles' own
    /// state along with anything the user had expanded.
    @discardableResult
    public func update(width: CGFloat, configurationId: Int, parameters: Parameters) -> CGSize {
        if let currentLayout = self.currentLayout, currentLayout.width == width, currentLayout.configurationId == configurationId {
            return self.renderedSize
        }
        self.currentLayout = (width, configurationId)

        let options = parameters.options
        let theme = shotTheme(from: parameters.theme, options: options)
        self.currentParameters = parameters
        self.currentItemTheme = theme
        self.flattenedBackgroundColor = parameters.theme.list.plainBackgroundColor
        self.showsUserpics = options.showUserpics
        self.exportScale = MessageShotImageQuality.renderScale
        // A picture cropped to a short bubble is shown as wide as any other picture, which blows
        // its text up far past the chat's. Keeping the chat's width shows the messages at the size
        // they have in the chat; a wider canvas shows them smaller still.
        let messageSize = TelepathShotSettings.clampedMessageSize(options.messageSize)
        self.cropsToContent = messageSize >= 3
        let canvasWidth = messageSize <= 1 ? floor(width * 1.5) : width
        self.layoutWidth = canvasWidth

        if options.goldenFrame {
            if self.goldenFrameNode == nil, let image = UIImage(bundleImageName: "MessageShotGoldenFrame"), let node = MessageShotFrameNode(image: image) {
                self.goldenFrameNode = node
                self.addSubnode(node)
            }
        } else if let node = self.goldenFrameNode {
            node.removeFromSupernode()
            self.goldenFrameNode = nil
        }
        self.cornerRadius = self.goldenFrameNode == nil ? 10.0 : 0.0

        for node in self.messageNodes {
            node.removeFromSupernode()
        }
        self.messageNodes.removeAll()
        for node in self.headerNodes {
            node.removeFromSupernode()
        }
        self.headerNodes.removeAll()

        // The wallpaper always styles the bubbles, whether or not it is drawn, so that hiding the
        // background does not also change how the bubbles themselves look.
        if options.showBackground {
            let backgroundNode: WallpaperBackgroundNode
            if let current = self.backgroundNode {
                backgroundNode = current
            } else {
                backgroundNode = createWallpaperBackgroundNode(context: self.context, forChatDisplay: false)
                self.backgroundNode = backgroundNode
                self.insertSubnode(backgroundNode, at: 0)
            }
            backgroundNode.update(wallpaper: parameters.wallpaper, animated: false)
            backgroundNode.updateBubbleTheme(bubbleTheme: theme, bubbleCorners: parameters.chatBubbleCorners)
        } else if let backgroundNode = self.backgroundNode {
            backgroundNode.removeFromSupernode()
            self.backgroundNode = nil
        }

        // The list feeds itself newest-first, so the groups go in reversed and the container
        // rotation puts them back in reading order.
        let groups = Array(self.visibleMessageGroups.reversed())
        let items: [ListViewItem] = groups.map { self.makeItem(group: $0, parameters: parameters, theme: theme) }

        let itemParams = MessageShotRenderNode.layoutParams(width: canvasWidth)

        var nodes: [ListViewItemNode] = []
        var nodeGroupKeys: [EngineMessage.Id] = []
        for i in 0 ..< items.count {
            var itemNode: ListViewItemNode?
            items[i].nodeConfiguredForParams(async: { $0() }, params: itemParams, synchronousLoads: true, neighbors: ListViewItemNeighbors(previous: i == 0 ? nil : items[i - 1].neighborDescriptor, next: i == items.count - 1 ? nil : items[i + 1].neighborDescriptor), completion: { node, apply in
                itemNode = node
                apply().1(ListViewItemApply())
            })
            guard let itemNode else {
                continue
            }
            // A node built outside a list is never told it is on screen, and the bubbles gate
            // their animated content on that. These are on screen — the sheet shows them — so say
            // so, and animated emoji play in the preview rather than sitting on a first frame.
            itemNode.visibility = .visible(1.0, CGRect())
            nodes.append(itemNode)
            if let key = groups[i].first?.id {
                nodeGroupKeys.append(key)
            }
        }
        self.messageNodes = nodes
        self.messageNodeGroupKeys = nodeGroupKeys
        self.updateReplyDimming()
        self.items = items
        self.activateTextSelection()

        var restoredTranscription = false
        for node in nodes {
            if let bubbleNode = node as? ChatMessageBubbleItemNode,
               let messageId = bubbleNode.item?.message.id,
               self.expandedAudioTranscriptionMessageIds.contains(messageId) {
                bubbleNode.expandAudioTranscriptionForSnapshot()
                restoredTranscription = true
            }
        }
        // Expanded text changes the bubble height (and turns a round video into its expanded
        // presentation). Measure it before positioning/cropping both the preview and export.
        if restoredTranscription {
            self.relayoutContent()
            return self.renderedSize
        }
        return self.positionNodes(width: canvasWidth)
    }

    private static func layoutParams(width: CGFloat) -> ListViewItemLayoutParams {
        return ListViewItemLayoutParams(width: width, leftInset: 0.0, rightInset: 0.0, availableHeight: 10000.0, isStandalone: true)
    }

    /// Stacks the already laid-out message nodes, positions the avatar column and returns the size
    /// of the image they add up to.
    @discardableResult
    private func positionNodes(width: CGFloat, animated: Bool = false) -> CGSize {
        let nodes = self.messageNodes
        let duration = MessageShotRenderNode.changeAnimationDuration
        let transition: ContainedViewLayoutTransition = animated ? .animated(duration: duration, curve: .spring) : .immediate

        // Avatars are kept and moved rather than made again: a new header node loads its photo asynchronously and
        // blinks. A run that lost its newest message hands its avatar to the next one, which slides it down.
        var reusableHeaderNodes: [ListViewItemNode.HeaderId: [ListViewItemHeaderNode]] = [:]
        for node in self.headerNodes {
            if let id = node.item?.id {
                reusableHeaderNodes[id, default: []].append(node)
            } else {
                node.removeFromSupernode()
            }
        }
        self.headerNodes.removeAll()

        var layoutHeight = MessageShotRenderNode.verticalPadding * 2.0
        for node in nodes {
            layoutHeight += node.frame.height
        }
        let layoutSize = CGSize(width: width, height: layoutHeight)

        var contentMinX = width
        var contentMaxX: CGFloat = 0.0
        /// The avatar header carried by the node before this one, so a run can be told from a
        /// return to the same author later on. Nil for a message that carries none at all.
        var previousHeaderId: ListViewItemNode.HeaderId?

        var topOffset = MessageShotRenderNode.verticalPadding
        for node in nodes {
            let previousPosition: CGPoint? = node.supernode === self.containerNode ? node.layer.position : nil
            self.containerNode.addSubnode(node)
            node.updateFrame(CGRect(origin: CGPoint(x: 0.0, y: topOffset), size: node.frame.size), within: layoutSize)
            if animated, let previousPosition, previousPosition != node.layer.position {
                node.layer.animatePosition(from: previousPosition, to: node.layer.position, duration: duration, timingFunction: kCAMediaTimingFunctionSpring)
            }

            // The container's rotation and the item's own rotation cancel out horizontally, so a
            // bubble's frame inside its item node is already its position in the final image.
            let bubbleFrame = (node as? ChatMessageItemView)?.contentFrame() ?? node.bounds
            contentMinX = min(contentMinX, bubbleFrame.minX)
            contentMaxX = max(contentMaxX, bubbleFrame.maxX)

            // One avatar per *run* of consecutive messages from the same author, on the last of
            // them -- what the chat does, because a run shares a single header there and the list
            // draws it against the run's newest message. Nodes are stacked newest first (the
            // container's rotation puts them back in reading order), so a run is a stretch of
            // neighbouring nodes with the same header id and the first of them is its newest
            // message. Comparing against the previous node rather than everything seen so far is
            // what makes a later run by the same author get an avatar of its own.
            let header = self.showsUserpics ? node.headers()?.first(where: { $0 is ChatMessageAvatarHeader }) : nil
            let startsNewRun = header != nil && header?.id != previousHeaderId
            previousHeaderId = header?.id
            var attachedHeaderNodes: [ListViewItemHeaderNode] = []
            if let header, startsNewRun {
                let headerNode: ListViewItemHeaderNode
                var previousHeaderPosition: CGPoint?
                if var pool = reusableHeaderNodes[header.id], !pool.isEmpty {
                    headerNode = pool.removeFirst()
                    reusableHeaderNodes[header.id] = pool
                    previousHeaderPosition = headerNode.layer.position
                } else {
                    headerNode = header.node(synchronousLoad: true)
                }
                if headerNode.item !== header {
                    header.updateNode(headerNode, previous: nil, next: nil)
                    headerNode.item = header
                }
                let headerFrame = CGRect(origin: CGPoint(x: 0.0, y: 3.0 + node.frame.minY), size: CGSize(width: width, height: header.height))
                headerNode.frame = headerFrame
                headerNode.updateLayoutInternal(size: headerFrame.size, leftInset: 0.0, rightInset: 0.0, transition: .immediate)
                headerNode.updateStickDistanceFactor(0.0, distance: 0.0, transition: .immediate)
                self.containerNode.addSubnode(headerNode)
                self.headerNodes.append(headerNode)
                if animated {
                    if let previousHeaderPosition {
                        if previousHeaderPosition != headerNode.layer.position {
                            headerNode.layer.animatePosition(from: previousHeaderPosition, to: headerNode.layer.position, duration: duration, timingFunction: kCAMediaTimingFunctionSpring)
                        }
                    } else {
                        headerNode.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.2)
                    }
                }
                // Attached to the bubble beside it, so swiping that bubble carries the avatar along, as in the chat.
                attachedHeaderNodes = [headerNode]

                // The avatar column hangs off the left of every bubble it belongs to.
                contentMinX = 0.0
            }

            node.setAttachedHeaderNodes(attachedHeaderNodes)

            topOffset += node.frame.height
        }

        for headerNode in reusableHeaderNodes.values.joined() {
            if animated {
                headerNode.layer.animateAlpha(from: CGFloat(headerNode.alpha), to: 0.0, duration: 0.2, removeOnCompletion: false, completion: { [weak headerNode] _ in
                    headerNode?.removeFromSupernode()
                })
            } else {
                headerNode.removeFromSupernode()
            }
        }

        if contentMinX > contentMaxX || !self.cropsToContent {
            contentMinX = 0.0
            contentMaxX = width
        }
        let cropMinX = max(0.0, contentMinX - MessageShotRenderNode.horizontalPadding)
        let cropMaxX = min(width, contentMaxX + MessageShotRenderNode.horizontalPadding)
        let contentSize = CGSize(width: max(1.0, cropMaxX - cropMinX), height: layoutHeight)
        // Measured on the largest the framed shot can be, so the export never exceeds its pixel
        // budget at this density once the frame's actual size is known.
        let framedExportScale = MessageShotImageQuality.exportScale(requested: self.exportScale, size: CGSize(width: contentSize.width + MessageShotFrameNode.maximumInsets.width, height: contentSize.height + MessageShotFrameNode.maximumInsets.height))
        let framedLayout = self.goldenFrameNode?.update(contentSize: contentSize, pixelScale: framedExportScale)
        self.framedExportScale = framedLayout == nil ? nil : framedExportScale
        let contentOrigin = framedLayout?.origin ?? .zero
        self.renderedSize = framedLayout?.size ?? contentSize

        transition.updateFrame(node: self.containerNode, frame: CGRect(origin: CGPoint(x: contentOrigin.x - cropMinX, y: contentOrigin.y), size: layoutSize))

        if let backgroundNode = self.backgroundNode {
            transition.updateFrame(node: backgroundNode, frame: CGRect(origin: .zero, size: self.renderedSize))
            backgroundNode.updateLayout(size: self.renderedSize, displayMode: .aspectFill, transition: transition)
        }

        return self.renderedSize
    }

    /// Lays the existing message nodes out again, keeping the nodes themselves. A bubble that
    /// re-measures taller or shorter than before — a rich message whose collapsed block the user
    /// just opened — only takes effect once this has run.
    ///
    /// Returns true when the resulting image changed size, which is the caller's cue to re-measure
    /// around it.
    @discardableResult
    public func relayoutContent() -> Bool {
        guard self.currentLayout != nil, !self.items.isEmpty, self.messageNodes.count == self.items.count else {
            return false
        }
        self.applyItemsToNodes()

        self.updateReplyDimming()
        let previousSize = self.renderedSize
        let updatedSize = self.positionNodes(width: self.layoutWidth)
        return updatedSize != previousSize
    }

    /// Forces every asynchronously drawn layer to have content — snapshotting before this point
    /// yields half-drawn bubbles.
    public func ensureDisplayed() {
        self.recursivelyEnsureDisplaySynchronously(true)
    }

    /// A file-backed wallpaper is decoded off the main thread; the exported image is only faithful
    /// once this reports true.
    public var backgroundIsReady: Signal<Bool, NoError> {
        guard let backgroundNode = self.backgroundNode else {
            return .single(true)
        }
        return backgroundNode.isReady
    }

    /// `flattened` returns an opaque rectangle — the theme's chat background painted behind the
    /// bubbles and the rounding dropped — for destinations that cannot carry an alpha channel. A
    /// photo message is one of them, and a rounded corner there would only arrive as black.
    public func renderImage(flattened: Bool = false) -> UIImage? {
        let hiddenNodes = self.messageNodes.compactMap { $0 as? ChatMessageBubbleItemNode }.filter { node in
            node.item.map { self.hiddenReplyMessageIds.contains($0.message.id) } ?? false
        }
        let previewBounds = self.bounds
        for node in hiddenNodes { node.hideReplyForSnapshot = true }
        if !hiddenNodes.isEmpty {
            self.relayoutContent()
            self.bounds = CGRect(origin: .zero, size: self.renderedSize)
        }
        defer {
            for node in hiddenNodes { node.hideReplyForSnapshot = false }
            if !hiddenNodes.isEmpty {
                self.relayoutContent()
                self.bounds = previewBounds
                self.ensureDisplayed()
            }
        }
        let size = self.renderedSize
        guard size.width.isFinite, size.height.isFinite, size.width >= 1.0, size.height >= 1.0 else {
            return nil
        }

        let exportScale = self.framedExportScale ?? MessageShotImageQuality.exportScale(requested: self.exportScale, size: size)
        // A larger destination alone only enlarges the existing screen-resolution text bitmaps.
        // Redraw the nodes at the export density, then restore each node's own preview density.
        var previewScales: [(node: ASDisplayNode, drawing: CGFloat, contents: CGFloat)] = []
        func prepareForExport(_ layer: CALayer) {
            // Interactive text attaches its drawing nodes as layers, outside ASDisplayNode.subnodes.
            if let node = ASLayerToDisplayNode(layer) {
                previewScales.append((node, node.contentsScaleForDisplay, node.contentsScale))
                node.setNeedsDisplayAtScale(exportScale)
                // This AsyncDisplayKit fork keeps drawing and layer scales separate. Synchronize
                // text only; static image nodes can return an original bitmap at a different scale.
                if node is TextNode {
                    node.contentsScale = exportScale
                }
            }
            for child in layer.sublayers ?? [] {
                prepareForExport(child)
            }
        }
        // A selection in progress (its highlight, knobs and menu) is not part of the picture.
        self.forEachTextContentNode { $0.cancelTextSelection() }
        prepareForExport(self.layer)
        let canCapturePreview = self.isFullyOnScreen
        let previewTransform = self.view.transform
        self.view.transform = .identity
        defer {
            self.view.transform = previewTransform
            for previous in previewScales {
                previous.node.setNeedsDisplayAtScale(previous.drawing)
                previous.node.contentsScale = previous.contents
            }
            self.ensureDisplayed()
        }

        // The exported image is square-edged whatever it is going into; the radius is the preview's.
        let cornerRadius = self.cornerRadius
        self.cornerRadius = 0.0
        defer {
            self.cornerRadius = cornerRadius
        }

        self.ensureDisplayed()

        let videoSnapshot = MessageShotVideoSnapshot(rootLayer: self.layer)
        defer { videoSnapshot.restore() }

        let format = UIGraphicsImageRendererFormat()
        format.scale = exportScale
        format.opaque = flattened
        format.preferredRange = .standard

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            let bounds = CGRect(origin: CGPoint(), size: size)
            if flattened {
                // An opaque renderer does not promise a cleared buffer, and a custom theme's list
                // background can be translucent: filled normally, it blended with whatever bytes were
                // there, which showed as streaks around the bubbles and through translucent ones. The
                // fill replaces every pixel (`.copy`) with a colour that is opaque whatever the theme.
                context.cgContext.setBlendMode(.copy)
                context.cgContext.setFillColor(messageShotOpaqueColor(self.flattenedBackgroundColor ?? .black).cgColor)
                context.cgContext.fill(bounds)
                context.cgContext.setBlendMode(.normal)
            } else {
                // Transparent export: start from nothing rather than from the renderer's own clearing.
                context.cgContext.clear(bounds)
            }
            // Older iOS cannot copy AVSampleBufferDisplayLayer's pixels. Preserve its existing
            // on-screen capture path only when such a surface could not be replaced with a bitmap.
            var captured = false
            if videoSnapshot.hasUncapturedVideo, canCapturePreview {
                self.view.transform = previewTransform
                captured = self.view.drawHierarchy(in: bounds, afterScreenUpdates: true)
                self.view.transform = .identity
            }
            if !captured {
                // Normal exports use the original layers. drawHierarchy snapshots the fitted preview,
                // including its reduced resolution, and clips long shots to the visible scroll region.
                // Video surfaces have already been replaced with their displayed pixel buffers above.
                context.cgContext.interpolationQuality = .high
                self.view.layer.render(in: context.cgContext)
            }
            self.drawSpoilerDust(in: context.cgContext)
        }
    }

    private var isFullyOnScreen: Bool {
        guard let window = self.view.window else { return false }
        var rect = self.view.bounds
        var current = self.view
        while let superview = current.superview {
            rect = current.convert(rect, to: superview)
            if superview.clipsToBounds, !superview.bounds.contains(rect) { return false }
            current = superview
        }
        return window.bounds.contains(rect)
    }
}

/// The colour a shot without an alpha channel is painted on: the theme's own, with any transparency
/// dropped. Painting a translucent colour into an opaque bitmap shows what was in its memory.
func messageShotOpaqueColor(_ color: UIColor) -> UIColor {
    return color.cgColor.alpha < 1.0 ? color.withAlphaComponent(1.0) : color
}

/// Takes out of a message what the shot's options leave out. The theme flags only let a preview
/// draw an extra it otherwise skips; what is stripped here is gone from every place that could draw it.
///
/// Reactions, when left out, lose both attributes: `ReactionsMessageAttribute` is what the server has,
/// and `PendingReactionsMessageAttribute` is a reaction this device has just added and not yet had
/// confirmed — which is why an own reaction still showed up with only the first one removed.
private func messageForShot(_ message: EngineRawMessage, options: TelepathShotSettings) -> EngineRawMessage {
    var result = message
    // Spoilers off uncovers text and media, but not a message with paid media that has not been
    // bought: there is nothing behind that cover, and its caption stays as the chat shows it.
    let revealsSpoilers = !options.showSpoilers && !messageHasUnboughtPaidMedia(message)
    let attributes = message.attributes.filter { attribute in
        if !options.showReactions && (attribute is ReactionsMessageAttribute || attribute is PendingReactionsMessageAttribute) {
            return false
        }
        if !options.showReplies && (attribute is ReplyMessageAttribute || attribute is QuotedReplyMessageAttribute || attribute is ReplyStoryAttribute) {
            return false
        }
        if !options.showButtons && attribute is ReplyMarkupMessageAttribute {
            return false
        }
        if !options.showComments && attribute is ReplyThreadMessageAttribute {
            return false
        }
        if !options.showViews && attribute is ViewCountMessageAttribute {
            return false
        }
        // "via @bot" next to the author comes from this attribute alone.
        if !options.showVia && attribute is InlineBotMessageAttribute {
            return false
        }
        if revealsSpoilers && attribute is MediaSpoilerMessageAttribute {
            return false
        }
        return true
    }.map { attribute -> EngineMessage.Attribute in
        // Text spoilers go too. The ones the sheet adds itself ("Hide in Shot") are put on after this,
        // so they stay.
        if revealsSpoilers, let attribute = attribute as? TextEntitiesMessageAttribute, attribute.entities.contains(where: { $0.type == .Spoiler }) {
            return TextEntitiesMessageAttribute(entities: attribute.entities.filter { $0.type != .Spoiler })
        }
        return attribute
    }
    if attributes.count != message.attributes.count || revealsSpoilers {
        result = result.withUpdatedAttributes(attributes)
    }
    if !options.showForwards && message.forwardInfo != nil {
        result = result.withUpdatedForwardInfo(nil)
    }
    if !options.showLinkPreviews && message.media.contains(where: { $0 is TelegramMediaWebpage }) {
        result = result.withUpdatedMedia(message.media.filter { !($0 is TelegramMediaWebpage) })
    }
    return result
}

/// Paid media (a paid post or an invoice's media) still behind its paywall.
private func messageHasUnboughtPaidMedia(_ message: EngineRawMessage) -> Bool {
    for media in message.media {
        if let paidContent = media as? TelegramMediaPaidContent, paidContent.extendedMedia.contains(where: { if case .preview = $0 { return true } else { return false } }) {
            return true
        }
        if let invoice = media as? TelegramMediaInvoice, let extendedMedia = invoice.extendedMedia, case .preview = extendedMedia {
            return true
        }
    }
    return false
}

/// Albums arrive as several messages that the chat draws as one bubble; everything else is its own.
private func groupMessagesForShot(_ messages: [EngineRawMessage]) -> [[EngineRawMessage]] {
    let sorted = messages.sorted(by: { $0.index < $1.index })

    var result: [[EngineRawMessage]] = []
    for message in sorted {
        if let groupingKey = message.groupingKey, let last = result.last, last.first?.groupingKey == groupingKey {
            result[result.count - 1].append(message)
        } else {
            result.append([message])
        }
    }
    return result
}

/// A private instance of the theme, so the per-render flags below never reach the running app.
private func shotTheme(from theme: PresentationTheme, options: TelepathShotSettings) -> PresentationTheme {
    // `PresentationTheme` has no chat-level updater, so the copy is spelled out. Everything but the
    // chat colours is carried over as it was.
    let result = PresentationTheme(
        name: theme.name,
        index: theme.index,
        referenceTheme: theme.referenceTheme,
        overallDarkAppearance: theme.overallDarkAppearance,
        intro: theme.intro,
        passcode: theme.passcode,
        rootController: theme.rootController,
        list: theme.list,
        chatList: theme.chatList,
        chat: telepathFlattenedBubbleChat(theme.chat),
        actionSheet: theme.actionSheet,
        contextMenu: theme.contextMenu,
        inAppNotification: theme.inAppNotification,
        chart: theme.chart,
        preview: theme.preview
    )
    result.forceSync = true
    result.telepathHideMessageStatus = !options.showTime
    result.telepathShotHidesReadMarks = !options.showReadMarks
    result.telepathForceMessageAuthorInfo = true
    result.telepathIsMessageShot = true
    result.telepathShotHidesAuthorNames = !options.showNames
    result.telepathShotShowsViews = options.showViews
    result.telepathShotShowsReactions = options.showReactions
    result.telepathShotShowsButtons = options.showButtons
    result.telepathShotShowsComments = options.showComments
    result.telepathShotRevealsSpoilers = !options.showSpoilers
    return result
}

/// Collapses gradient bubble fills to a single colour.
///
/// A theme whose bubble fill is a gradient — Day and Monochrome among them, and every custom theme
/// with a two-colour bubble — does not draw that gradient in the bubble at all. The bubble image is
/// generated as a knockout, a hole the shape of the bubble, and the colour comes from a gradient the
/// wallpaper background node paints behind it. A shot has no such node on purpose (the portal views
/// it uses export as holes), so the knockout was all that was left: no fill under the text, and on a
/// light theme white text on a light wallpaper, which is to say no text either.
///
/// One colour means no knockout, so the bubble is drawn as an ordinary filled shape.
private func telepathFlattenedBubbleChat(_ chat: PresentationThemeChat) -> PresentationThemeChat {
    // The darkest end of the gradient, not the first: on Monochrome the gradient runs light, and the
    // lighter end left the bubble barely separated from the wallpaper behind it.
    func flattenedFill(_ fill: [UIColor]) -> [UIColor]? {
        guard !fill.isEmpty else {
            return nil
        }
        let darkest = fill.min(by: { lhs, rhs in
            var lhsBrightness: CGFloat = 0.0
            var rhsBrightness: CGFloat = 0.0
            lhs.getHue(nil, saturation: nil, brightness: &lhsBrightness, alpha: nil)
            rhs.getHue(nil, saturation: nil, brightness: &rhsBrightness, alpha: nil)
            return lhsBrightness < rhsBrightness
        })
        return darkest.flatMap { [$0] }
    }

    func flattened(_ bubble: PresentationThemeBubbleColor) -> PresentationThemeBubbleColor {
        return bubble.withUpdated(
            withWallpaper: bubble.withWallpaper.withUpdated(fill: flattenedFill(bubble.withWallpaper.fill)),
            withoutWallpaper: bubble.withoutWallpaper.withUpdated(fill: flattenedFill(bubble.withoutWallpaper.fill))
        )
    }

    let message = chat.message.withUpdated(
        incoming: chat.message.incoming.withUpdated(bubble: flattened(chat.message.incoming.bubble)),
        outgoing: chat.message.outgoing.withUpdated(bubble: flattened(chat.message.outgoing.bubble))
    )
    return chat.withUpdated(message: message)
}
