import Foundation
import UIKit
import Photos
import AsyncDisplayKit
import Display
import TelegramCore
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import TelegramUIPreferences
import PresentationDataUtils
import ComponentFlow
import ViewControllerComponent
import SheetComponent
import MultilineTextComponent
import BundleIconComponent
import ButtonComponent
import GlassBarButtonComponent
import ListSectionComponent
import ListActionItemComponent
import ContextUI
import UndoUI
import ImageCompression
import Markdown

/// Shows a forwarding confirmation naming the recipients.
private func presentMessageShotSentOverlay(context: AccountContext, peerIds: [EnginePeer.Id], present: @escaping (ViewController) -> Void) {
    guard !peerIds.isEmpty else {
        return
    }
    let _ = (context.engine.data.get(EngineDataList(peerIds.map(TelegramEngine.EngineData.Item.Peer.RenderedPeer.init)))
    |> deliverOnMainQueue).startStandalone(next: { peerList in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let savedMessages = peerIds.count == 1 && peerIds.first == context.account.peerId
        let names = zip(peerIds, peerList).compactMap { peerId, renderedPeer -> String? in
            guard let peer = renderedPeer?.chatOrMonoforumMainPeer else {
                return nil
            }
            return peerId == context.account.peerId ? presentationData.strings.DialogList_SavedMessages : peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        }
        guard !names.isEmpty else {
            return
        }
        let text: String
        if peerIds.count == 1 {
            text = presentationData.strings.Conversation_ForwardTooltip_Chat_One(names[0]).string
        } else if names.count == 2, peerIds.count == 2 {
            text = presentationData.strings.Conversation_ForwardTooltip_TwoChats_One(names[0], names[1]).string
        } else {
            text = presentationData.strings.Conversation_ForwardTooltip_ManyChats_One(names[0], "\(peerIds.count - 1)").string
        }
        present(UndoOverlayController(presentationData: presentationData, content: .forward(savedMessages: savedMessages, text: text), elevatedLayout: false, position: .bottom, action: { _ in return false }))
    })
}

// Telepath: the shot turns a selection of messages into a shareable image. The sheet shows a live preview of exactly
// what will be exported, with theme, wallpaper, timestamp and frame controls. The rendering itself lives in
// `MessageShotRenderNode`.

private extension TelepathShotSettings.Theme {
    func title(strings: PresentationStrings) -> String {
        switch self {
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

    func resolve(presentationData: PresentationData) -> (theme: PresentationTheme, wallpaper: TelegramWallpaper) {
        let reference: PresentationBuiltinThemeReference
        switch self {
        case .current:
            return (presentationData.theme, presentationData.chatWallpaper)
        case .dayClassic:
            reference = .dayClassic
        case .day:
            reference = .day
        case .nightAccent:
            reference = .nightAccent
        case .night:
            reference = .night
        }
        let theme = makeDefaultPresentationTheme(reference: reference, serviceBackgroundColor: defaultServiceBackgroundColor)
        return (theme, theme.chat.defaultWallpaper)
    }
}

private final class MessageShotPreviewComponent: Component {
    typealias EnvironmentType = Empty

    let renderNode: MessageShotRenderNode
    let renderWidth: CGFloat
    let maximumHeight: CGFloat
    let parameters: MessageShotRenderNode.Parameters
    /// Bumped whenever `parameters` change — the parameters themselves are not comparable.
    let configurationId: Int
    /// Bumped whenever the shot changed height on its own — a block the user expanded. Without it
    /// the component compares equal to the one before, the view is never asked to lay out again,
    /// and the render node stays in its old frame, which clips away everything it just grew by.
    let contentVersion: Int
    /// Called when the shot changed how tall it is; the flag animates the sheet along (an edit in the preview).
    let contentSizeChanged: (Bool) -> Void

    init(
        renderNode: MessageShotRenderNode,
        renderWidth: CGFloat,
        maximumHeight: CGFloat,
        parameters: MessageShotRenderNode.Parameters,
        configurationId: Int,
        contentVersion: Int,
        contentSizeChanged: @escaping (Bool) -> Void
    ) {
        self.renderNode = renderNode
        self.renderWidth = renderWidth
        self.maximumHeight = maximumHeight
        self.parameters = parameters
        self.configurationId = configurationId
        self.contentVersion = contentVersion
        self.contentSizeChanged = contentSizeChanged
    }

    static func ==(lhs: MessageShotPreviewComponent, rhs: MessageShotPreviewComponent) -> Bool {
        if lhs.renderNode !== rhs.renderNode {
            return false
        }
        if lhs.renderWidth != rhs.renderWidth {
            return false
        }
        if lhs.maximumHeight != rhs.maximumHeight {
            return false
        }
        if lhs.configurationId != rhs.configurationId {
            return false
        }
        if lhs.contentVersion != rhs.contentVersion {
            return false
        }
        return true
    }

    final class View: UIView, UIGestureRecognizerDelegate {
        private var component: MessageShotPreviewComponent?
        private let scrollView = UIScrollView()

        override init(frame: CGRect) {
            super.init(frame: frame)

            // A long message is shown at a size it can be read at and scrolled through, rather than
            // shrunk until the whole of it fits — which for a long post means shrunk past legible.
            self.scrollView.showsVerticalScrollIndicator = true
            self.scrollView.showsHorizontalScrollIndicator = false
            self.scrollView.alwaysBounceVertical = false
            self.scrollView.contentInsetAdjustmentBehavior = .never
            // Taps have to reach the bubbles without being held back until the scroll view has
            // decided they are not a drag.
            self.scrollView.delaysContentTouches = false
            self.addSubview(self.scrollView)

            // The bubbles handle their own taps -- a rich message opens and closes its collapsed
            // blocks that way. This recogniser only watches for those taps: it claims nothing,
            // cancels nothing, and runs alongside whatever the bubble does, so that the layout can
            // be caught up afterwards.
            let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(self.previewTapped(_:)))
            tapRecognizer.cancelsTouchesInView = false
            tapRecognizer.delaysTouchesEnded = false
            tapRecognizer.delegate = self
            self.addGestureRecognizer(tapRecognizer)
        }

        required init?(coder: NSCoder) {
            preconditionFailure()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return true
        }

        @objc private func previewTapped(_ recognizer: UITapGestureRecognizer) {
            guard let component = self.component else {
                return
            }
            if component.renderNode.toggleReply(at: recognizer.location(in: component.renderNode.view)) {
                return
            }
            // The bubble mutates its own state on the same tap; the re-layout has to come after it,
            // hence the hop to the next runloop.
            Queue.mainQueue().justDispatch {
                if component.renderNode.relayoutContent() {
                    component.contentSizeChanged(false)
                }
            }
        }

        func update(component: MessageShotPreviewComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
            self.component = component

            // Only the closure is captured, not the component, so the node does not keep the
            // component that owns it alive. It already holds the state weakly.
            let contentSizeChanged = component.contentSizeChanged
            component.renderNode.contentInvalidated = { animated in
                contentSizeChanged(animated)
            }

            let contentSize = component.renderNode.update(width: component.renderWidth, configurationId: component.configurationId, parameters: component.parameters)

            let renderView = component.renderNode.view
            if renderView.superview !== self.scrollView {
                self.scrollView.addSubview(renderView)
            }

            let verticalInset: CGFloat = 12.0
            let horizontalInset: CGFloat = 12.0
            let availableWidth = max(1.0, availableSize.width - horizontalInset * 2.0)

            // Only the width is fitted. Fitting the height as well is what made a long message
            // unreadable: the shot is as tall as the whole post, and squeezing that into the sheet
            // leaves the text a few pixels high. Height is handled by scrolling instead.
            let scale = min(1.0, availableWidth / contentSize.width)
            let displaySize = CGSize(width: contentSize.width * scale, height: contentSize.height * scale)
            // maximumHeight is the entire preview, including its top and bottom padding.
            let visibleHeight = min(displaySize.height, max(0.0, component.maximumHeight - verticalInset * 2.0))

            // The render node keeps its full-resolution frame and is only shrunk by a transform, so
            // that the exported image is not limited by however much room the sheet has.
            renderView.transform = CGAffineTransform(scaleX: scale, y: scale)
            transition.setBounds(view: renderView, bounds: CGRect(origin: CGPoint(), size: contentSize))
            transition.setPosition(view: renderView, position: CGPoint(x: availableSize.width / 2.0, y: displaySize.height / 2.0))

            transition.setFrame(view: self.scrollView, frame: CGRect(origin: CGPoint(x: 0.0, y: verticalInset), size: CGSize(width: availableSize.width, height: visibleHeight)))
            self.scrollView.contentSize = CGSize(width: availableSize.width, height: displaySize.height)
            self.scrollView.isScrollEnabled = displaySize.height > visibleHeight

            return CGSize(width: availableSize.width, height: visibleHeight + verticalInset * 2.0)
        }
    }

    func makeView() -> View {
        return View(frame: CGRect())
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}

private final class MessageShotSheetContent: CombinedComponent {
    typealias EnvironmentType = ViewControllerComponentContainer.Environment

    let context: AccountContext
    let renderNode: MessageShotRenderNode
    let canSendToChat: Bool
    let canOpenSettings: Bool
    /// The height the sheet itself was offered. The content is measured against an unbounded height,
    /// so this is the only honest answer to "how much room is there", and every attempt to derive it
    /// from insets here has been wrong: the sheet's own safe-area top is zero by convention.
    let availableHeight: CGFloat
    let dismiss: () -> Void

    init(
        context: AccountContext,
        renderNode: MessageShotRenderNode,
        canSendToChat: Bool,
        canOpenSettings: Bool,
        availableHeight: CGFloat,
        dismiss: @escaping () -> Void
    ) {
        self.context = context
        self.renderNode = renderNode
        self.canSendToChat = canSendToChat
        self.canOpenSettings = canOpenSettings
        self.availableHeight = availableHeight
        self.dismiss = dismiss
    }

    static func ==(lhs: MessageShotSheetContent, rhs: MessageShotSheetContent) -> Bool {
        if lhs.context !== rhs.context {
            return false
        }
        if lhs.renderNode !== rhs.renderNode {
            return false
        }
        if lhs.canSendToChat != rhs.canSendToChat {
            return false
        }
        if lhs.canOpenSettings != rhs.canOpenSettings {
            return false
        }
        if lhs.availableHeight != rhs.availableHeight {
            return false
        }
        return true
    }

    final class State: ComponentState {
        private let context: AccountContext
        /// The shot's options (telepath ▸ messages ▸ shot). The sheet edits the stored ones, so a switch flipped here
        /// is where the next shot starts, and a change made on the settings page opened from here shows up in the
        /// preview at once.
        private(set) var options: TelepathShotSettings
        private var settingsDisposable: Disposable?
        private(set) var configurationId = 0
        private(set) var contentVersion = 0

        init(context: AccountContext) {
            self.context = context
            self.options = TelepathFlags.shotSettings

            super.init()

            self.settingsDisposable = (TelepathFlags.updated
            |> map { _ -> TelepathShotSettings in
                return TelepathFlags.shotSettings
            }
            |> distinctUntilChanged
            |> deliverOnMainQueue).startStrict(next: { [weak self] options in
                self?.apply(options)
            })
        }

        deinit {
            self.settingsDisposable?.dispose()
        }

        private func apply(_ options: TelepathShotSettings) {
            guard self.options != options else {
                return
            }
            self.options = options
            self.configurationId += 1
            self.updated(transition: .immediate)
        }

        func update(_ f: @escaping (TelepathShotSettings) -> TelepathShotSettings) {
            self.apply(f(self.options))
            TelepathFlags.shotSettings = f(TelepathFlags.shotSettings)
        }

        /// The shot changed height without the parameters changing — a block the user expanded.
        func noteContentSizeChanged(animated: Bool) {
            self.contentVersion += 1
            self.updated(transition: animated ? .spring(duration: 0.4) : .immediate)
        }

        func parameters(presentationData: PresentationData) -> MessageShotRenderNode.Parameters {
            let resolved = self.options.theme.resolve(presentationData: presentationData)
            return MessageShotRenderNode.Parameters(
                theme: resolved.theme,
                wallpaper: resolved.wallpaper,
                strings: presentationData.strings,
                fontSize: presentationData.chatFontSize,
                chatBubbleCorners: presentationData.chatBubbleCorners,
                dateTimeFormat: presentationData.dateTimeFormat,
                nameDisplayOrder: presentationData.nameDisplayOrder,
                options: self.options
            )
        }
    }

    func makeState() -> State {
        return State(context: self.context)
    }

    static var body: Body {
        let closeButton = Child(GlassBarButtonComponent.self)
        let title = Child(MultilineTextComponent.self)
        let previewSection = Child(ListSectionComponent.self)
        let preferencesSection = Child(ListSectionComponent.self)
        let copyButton = Child(ButtonComponent.self)
        let saveButton = Child(ButtonComponent.self)
        let sendButton = Child(ButtonComponent.self)

        return { context in
            let environment = context.environment[ViewControllerComponentContainer.Environment.self].value
            let state = context.state
            let component = context.component
            let controller = environment.controller

            let theme = environment.theme
            let strings = environment.strings
            let telepathStrings = TelepathStrings(strings)

            let presentationData = component.context.sharedContext.currentPresentationData.with { $0 }
            let sideInset: CGFloat = 16.0 + environment.safeInsets.left
            let contentWidth = context.availableSize.width - sideInset * 2.0

            var contentSize = CGSize(width: context.availableSize.width, height: 0.0)

            let title = title.update(
                component: MultilineTextComponent(
                    text: .plain(NSAttributedString(string: telepathStrings.shotTitle, font: Font.semibold(17.0), textColor: theme.list.itemPrimaryTextColor)),
                    horizontalAlignment: .center,
                    maximumNumberOfLines: 1
                ),
                availableSize: CGSize(width: contentWidth - 88.0, height: 44.0),
                transition: .immediate
            )
            context.add(title
                .position(CGPoint(x: context.availableSize.width / 2.0, y: 16.0 + 22.0))
            )

            let closeButton = closeButton.update(
                component: GlassBarButtonComponent(
                    size: CGSize(width: 44.0, height: 44.0),
                    backgroundColor: nil,
                    isDark: theme.overallDarkAppearance,
                    state: .glass,
                    component: AnyComponentWithIdentity(id: "close", component: AnyComponent(
                        BundleIconComponent(
                            name: "Navigation/Close",
                            tintColor: theme.chat.inputPanel.panelControlColor
                        )
                    )),
                    action: { _ in
                        component.dismiss()
                    }
                ),
                availableSize: CGSize(width: 44.0, height: 44.0),
                transition: .immediate
            )
            context.add(closeButton
                .position(CGPoint(x: context.availableSize.width - 16.0 - closeButton.size.width / 2.0, y: 16.0 + closeButton.size.height / 2.0))
            )

            contentSize.height += 16.0 + 44.0 + 8.0

            let screenHeight = component.availableHeight

            // The message size, which every shot has to settle, then the switches the settings page
            // put in this sheet (`TelepathShotSettings.quickAccess`), then a way to the rest.
            var preferencesItems: [AnyComponentWithIdentity<Empty>] = []
            func leftIcon(_ name: String) -> ListActionItemComponent.LeftIcon {
                return .custom(AnyComponentWithIdentity(id: name, component: AnyComponent(BundleIconComponent(
                    name: name,
                    tintColor: theme.list.itemPrimaryTextColor,
                    // The spoiler glyph is a 30 pt text-tool icon; the rest are 24 pt menu icons.
                    maxSize: name == "RichText/ToolSpoiler" ? CGSize(width: 24.0, height: 24.0) : nil
                ))), false)
            }
            func valueLabel(_ id: String, _ text: String) -> ListActionItemComponent.Icon {
                return ListActionItemComponent.Icon(component: AnyComponentWithIdentity(
                    id: id + text,
                    component: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(string: text, font: Font.regular(17.0), textColor: theme.list.itemSecondaryTextColor)),
                        maximumNumberOfLines: 1
                    ))
                ))
            }
            func itemTitle(_ text: String) -> AnyComponent<Empty> {
                return AnyComponent(MultilineTextComponent(
                    text: .plain(NSAttributedString(string: text, font: Font.regular(17.0), textColor: theme.list.itemPrimaryTextColor)),
                    maximumNumberOfLines: 0
                ))
            }
            preferencesItems.append(AnyComponentWithIdentity(id: "messageSize", component: AnyComponent(ListActionItemComponent(
                theme: theme,
                style: .glass,
                title: itemTitle(telepathStrings.shotOptionTitle(.quality)),
                leftIcon: leftIcon(shotOptionIconName(.quality)),
                icon: valueLabel("messageSize", telepathStrings.shotMessageSizeTitle(state.options.messageSize)),
                accessory: .arrow,
                action: { [weak state] sourceView in
                    guard let state, let controller = controller() as? MessageShotScreen else {
                        return
                    }
                    controller.presentMessageSizeSelection(sourceView: sourceView, selected: state.options.messageSize, select: { [weak state] value in
                        state?.update { options in
                            var options = options
                            options.messageSize = value
                            return options
                        }
                    })
                }
            ))))
            for option in state.options.quickAccess {
                switch option {
                case .quality:
                    // Always listed first, above.
                    continue
                case .theme:
                    preferencesItems.append(AnyComponentWithIdentity(id: option.rawValue, component: AnyComponent(ListActionItemComponent(
                        theme: theme,
                        style: .glass,
                        title: itemTitle(telepathStrings.shotOptionTitle(option)),
                        leftIcon: leftIcon(shotOptionIconName(option)),
                        icon: valueLabel(option.rawValue, state.options.theme.title(strings: strings)),
                        accessory: .arrow,
                        action: { [weak state] sourceView in
                            guard let state, let controller = controller() as? MessageShotScreen else {
                                return
                            }
                            controller.presentThemeSelection(sourceView: sourceView, selected: state.options.theme, select: { [weak state] value in
                                state?.update { options in
                                    var options = options
                                    options.theme = value
                                    return options
                                }
                            })
                        }
                    ))))
                case .time:
                    preferencesItems.append(AnyComponentWithIdentity(id: option.rawValue, component: AnyComponent(ListActionItemComponent(
                        theme: theme,
                        style: .glass,
                        title: itemTitle(telepathStrings.shotOptionTitle(option)),
                        leftIcon: leftIcon(shotOptionIconName(option)),
                        icon: valueLabel(option.rawValue, telepathStrings.shotTimeValue(state.options)),
                        accessory: .arrow,
                        action: { [weak state] _ in
                            guard let state, let controller = controller() as? MessageShotScreen else {
                                return
                            }
                            controller.presentTimeSelection(settings: state.options, select: { [weak state] showTime, showDate in
                                state?.update { options in
                                    var options = options
                                    options.showTime = showTime
                                    options.showDate = showDate
                                    return options
                                }
                            })
                        }
                    ))))
                default:
                    // Only meaningful when the shot has messages of the account's own.
                    if (option == .incoming || option == .readMarks) && !component.renderNode.hasOwnMessages {
                        continue
                    }
                    guard let isOn = state.options.isOn(option) else {
                        continue
                    }
                    preferencesItems.append(AnyComponentWithIdentity(id: option.rawValue, component: AnyComponent(ListActionItemComponent(
                        theme: theme,
                        style: .glass,
                        title: itemTitle(telepathStrings.shotOptionTitle(option)),
                        leftIcon: leftIcon(shotOptionIconName(option)),
                        accessory: .toggle(ListActionItemComponent.Toggle(style: .regular, isOn: isOn, action: { [weak state] value in
                            state?.update { $0.withOption(option, on: value) }
                        })),
                        action: nil
                    ))))
                }
            }
            if component.canOpenSettings {
                preferencesItems.append(AnyComponentWithIdentity(id: "allSettings", component: AnyComponent(ListActionItemComponent(
                    theme: theme,
                    style: .glass,
                    title: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(string: telepathStrings.shotAllSettings, font: Font.regular(17.0), textColor: theme.list.itemAccentColor)),
                        maximumNumberOfLines: 1
                    )),
                    leftIcon: .custom(AnyComponentWithIdentity(id: "allSettings", component: AnyComponent(BundleIconComponent(
                        name: "Chat/Context Menu/Settings",
                        tintColor: theme.list.itemAccentColor
                    ))), false),
                    accessory: .arrow,
                    action: { _ in
                        (controller() as? MessageShotScreen)?.openSettings()
                    }
                ))))
            }

            // Nothing in quick access and no settings to open: no section at all.
            let preferencesSection = preferencesItems.isEmpty ? nil : preferencesSection.update(
                component: ListSectionComponent(
                    theme: theme,
                    style: .glass,
                    header: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(
                            string: telepathStrings.shotPreferences,
                            font: Font.regular(presentationData.listsFontSize.itemListBaseHeaderFontSize),
                            textColor: theme.list.freeTextColor
                        )),
                        maximumNumberOfLines: 0
                    )),
                    footer: nil,
                    items: preferencesItems
                ),
                availableSize: CGSize(width: contentWidth, height: screenHeight),
                transition: context.transition
            )

            let buttonSpacing: CGFloat = 8.0
            let buttonFont = Font.semibold(presentationData.listsFontSize.itemListBaseFontSize)
            let secondaryButtonHeight: CGFloat = max(50.0, ceil(buttonFont.lineHeight) + 24.0)
            let halfButtonWidth = floor((contentWidth - buttonSpacing) / 2.0)
            let secondaryTitles = [telepathStrings.shotShare, telepathStrings.shotSaveToPhotos]
            let stackSecondaryButtons = secondaryTitles.contains { title in
                ceil((title as NSString).size(withAttributes: [.font: buttonFont]).width) > halfButtonWidth - secondaryButtonHeight / 2.0
            }
            let secondaryButtonWidth = stackSecondaryButtons ? contentWidth : halfButtonWidth
            let secondaryButtonsHeight = stackSecondaryButtons ? secondaryButtonHeight * 2.0 + buttonSpacing : secondaryButtonHeight
            // A `.glass` background is a flat fill; `.actualGlass` with a fully transparent color is
            // the real Liquid Glass material, which is what a secondary action wants here. Left
            // untinted the material takes its brightness from whatever is behind the sheet, and the
            // label -- the theme's primary text colour -- ended up on a fill of nearly its own
            // brightness. The tint pushes the fill away from the label: darker under light text,
            // lighter under dark.
            let secondaryFill = theme.overallDarkAppearance
                ? UIColor(white: 0.0, alpha: 0.28)
                : UIColor(white: 1.0, alpha: 0.45)
            let secondaryBackground = ButtonComponent.Background(
                style: .actualGlass,
                color: secondaryFill,
                foreground: theme.list.itemPrimaryTextColor,
                pressedColor: secondaryFill.withMultipliedAlpha(1.4),
                cornerRadius: secondaryButtonHeight / 2.0
            )

            let primaryButtonHeight: CGFloat = max(52.0, ceil(buttonFont.lineHeight) + 24.0)
            let buttonInsets = UIEdgeInsets(top: 0.0, left: sideInset, bottom: max(environment.safeInsets.bottom, sideInset), right: sideInset)

            // A tablet window may contain several columns. Render at the sheet's width so
            // the export and preview do not inherit a whole window of empty wallpaper.
            // Never wider than a phone's chat either. On unfolded iPhone Duo or an iPad
            // the sheet spans 700pt and more, and "as in chat" kept all of it: a long strip of
            // wallpaper with the bubbles at one end, which "small" then widened by half again.
            let renderWidth = messageShotRenderWidth(windowWidth: controller()?.view.window?.bounds.width, availableWidth: context.availableSize.width)

            // Everything except the preview has a height of its own that the sheet has to fit, so
            // the preview gets what is left of the screen rather than a fixed share of it. Bounding
            // it against the screen alone still overflowed: the preferences and the buttons were
            // then added on top of an already screen-tall sheet, and the top of it -- the title and
            // the close button -- ended up behind the notch.
            let previewHeaderHeight = ceil((telepathStrings.shotPreview as NSString).size(withAttributes: [
                .font: Font.regular(presentationData.listsFontSize.itemListBaseHeaderFontSize)
            ]).height)
            // How to edit the preview, which nothing on it shows.
            let previewFooterText = telepathStrings.shotPreviewInfo
            let previewFooterFont = Font.regular(presentationData.listsFontSize.itemListBaseHeaderFontSize)
            let previewFooterHeight = ceil((previewFooterText as NSString).boundingRect(with: CGSize(width: max(1.0, contentWidth - 32.0), height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: [.font: previewFooterFont], context: nil).height)
            // The section puts 7 points between its header and its content, and as many above its footer.
            let previewSectionChrome = previewHeaderHeight + 7.0 + previewFooterHeight + 7.0
            let buttonsBlockHeight = secondaryButtonsHeight + (component.canSendToChat ? buttonSpacing + primaryButtonHeight : 0.0) + buttonInsets.bottom
            // What has to stay clear above the sheet. The status bar height is the notch or the
            // island; the floor covers the case where the environment reports none.
            let topReserve = max(environment.statusBarHeight, environment.safeInsets.top, 44.0) + 10.0
            let allowedContentHeight = screenHeight - topReserve
            let previewMaximumHeight = max(
                0.0,
                allowedContentHeight - contentSize.height - previewSectionChrome - 24.0 - (preferencesSection.map { $0.size.height + 24.0 } ?? 0.0) - buttonsBlockHeight
            )

            let previewSection = previewSection.update(
                component: ListSectionComponent(
                    theme: theme,
                    style: .glass,
                    header: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(
                            string: telepathStrings.shotPreview,
                            font: Font.regular(presentationData.listsFontSize.itemListBaseHeaderFontSize),
                            textColor: theme.list.freeTextColor
                        )),
                        maximumNumberOfLines: 0
                    )),
                    footer: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(
                            string: previewFooterText,
                            font: previewFooterFont,
                            textColor: theme.list.freeTextColor
                        )),
                        maximumNumberOfLines: 0
                    )),
                    items: [
                        AnyComponentWithIdentity(id: 0, component: AnyComponent(MessageShotPreviewComponent(
                            renderNode: component.renderNode,
                            renderWidth: renderWidth,
                            maximumHeight: previewMaximumHeight,
                            parameters: state.parameters(presentationData: presentationData),
                            configurationId: state.configurationId,
                            contentVersion: state.contentVersion,
                            contentSizeChanged: { [weak state] animated in
                                state?.noteContentSizeChanged(animated: animated)
                            }
                        )))
                    ],
                    displaySeparators: false
                ),
                availableSize: CGSize(width: contentWidth, height: screenHeight),
                transition: context.transition
            )
            context.add(previewSection
                .position(CGPoint(x: context.availableSize.width / 2.0, y: contentSize.height + previewSection.size.height / 2.0))
            )
            contentSize.height += previewSection.size.height
            contentSize.height += 24.0

            if let preferencesSection {
                context.add(preferencesSection
                    .position(CGPoint(x: context.availableSize.width / 2.0, y: contentSize.height + preferencesSection.size.height / 2.0))
                )
                contentSize.height += preferencesSection.size.height
                contentSize.height += 24.0
            }

            let copyButton = copyButton.update(
                component: ButtonComponent(
                    background: secondaryBackground,
                    content: AnyComponentWithIdentity(id: "share", component: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(string: telepathStrings.shotShare, font: buttonFont, textColor: theme.list.itemPrimaryTextColor)),
                        horizontalAlignment: .center,
                        maximumNumberOfLines: 1
                    ))),
                    isEnabled: true,
                    displaysProgress: false,
                    action: {
                        (controller() as? MessageShotScreen)?.shareImage()
                    }
                ),
                availableSize: CGSize(width: secondaryButtonWidth, height: secondaryButtonHeight),
                transition: .immediate
            )
            context.add(copyButton
                .position(CGPoint(x: sideInset + secondaryButtonWidth / 2.0, y: contentSize.height + copyButton.size.height / 2.0))
            )

            if stackSecondaryButtons {
                contentSize.height += secondaryButtonHeight + buttonSpacing
            }
            let saveButton = saveButton.update(
                component: ButtonComponent(
                    background: secondaryBackground,
                    content: AnyComponentWithIdentity(id: "save", component: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(string: telepathStrings.shotSaveToPhotos, font: buttonFont, textColor: theme.list.itemPrimaryTextColor)),
                        horizontalAlignment: .center,
                        maximumNumberOfLines: 1
                    ))),
                    isEnabled: true,
                    displaysProgress: false,
                    action: {
                        (controller() as? MessageShotScreen)?.saveImage()
                    }
                ),
                availableSize: CGSize(width: secondaryButtonWidth, height: secondaryButtonHeight),
                transition: .immediate
            )
            context.add(saveButton
                .position(CGPoint(x: context.availableSize.width - sideInset - secondaryButtonWidth / 2.0, y: contentSize.height + saveButton.size.height / 2.0))
            )
            contentSize.height += secondaryButtonHeight

            if component.canSendToChat {
                contentSize.height += buttonSpacing

                let sendButton = sendButton.update(
                    component: ButtonComponent(
                        background: ButtonComponent.Background(
                            style: .glass,
                            color: theme.list.itemCheckColors.fillColor,
                            foreground: theme.list.itemCheckColors.foregroundColor,
                            pressedColor: theme.list.itemCheckColors.fillColor.withMultipliedAlpha(0.9),
                            cornerRadius: primaryButtonHeight / 2.0
                        ),
                        content: AnyComponentWithIdentity(id: "send", component: AnyComponent(MultilineTextComponent(
                            text: .plain(NSAttributedString(string: telepathStrings.shotSendToChat, font: buttonFont, textColor: theme.list.itemCheckColors.foregroundColor)),
                            horizontalAlignment: .center,
                            maximumNumberOfLines: 1
                        ))),
                        isEnabled: true,
                        displaysProgress: false,
                        action: {
                            (controller() as? MessageShotScreen)?.sendImageToChat()
                        }
                    ),
                    availableSize: CGSize(width: context.availableSize.width - buttonInsets.left - buttonInsets.right, height: primaryButtonHeight),
                    transition: .immediate
                )
                context.add(sendButton
                    .position(CGPoint(x: context.availableSize.width / 2.0, y: contentSize.height + sendButton.size.height / 2.0))
                )
                contentSize.height += sendButton.size.height
            }
            contentSize.height += buttonInsets.bottom

            return contentSize
        }
    }
}

private final class MessageShotSheetComponent: CombinedComponent {
    typealias EnvironmentType = ViewControllerComponentContainer.Environment

    let context: AccountContext
    let renderNode: MessageShotRenderNode
    let canSendToChat: Bool
    let canOpenSettings: Bool

    init(context: AccountContext, renderNode: MessageShotRenderNode, canSendToChat: Bool, canOpenSettings: Bool) {
        self.context = context
        self.renderNode = renderNode
        self.canSendToChat = canSendToChat
        self.canOpenSettings = canOpenSettings
    }

    static func ==(lhs: MessageShotSheetComponent, rhs: MessageShotSheetComponent) -> Bool {
        if lhs.context !== rhs.context {
            return false
        }
        if lhs.renderNode !== rhs.renderNode {
            return false
        }
        if lhs.canSendToChat != rhs.canSendToChat {
            return false
        }
        if lhs.canOpenSettings != rhs.canOpenSettings {
            return false
        }
        return true
    }

    static var body: Body {
        let sheet = Child(SheetComponent<EnvironmentType>.self)
        let animateOut = StoredActionSlot(Action<Void>.self)

        let sheetExternalState = SheetComponent<EnvironmentType>.ExternalState()

        return { context in
            let environment = context.environment[EnvironmentType.self]
            let controller = environment.controller

            let dismiss: (Bool) -> Void = { animated in
                guard let controller = controller() as? MessageShotScreen else {
                    return
                }
                if animated {
                    animateOut.invoke(Action { _ in
                        controller.dismiss(completion: nil)
                    })
                } else {
                    controller.dismiss(completion: nil)
                }
            }

            let sheet = sheet.update(
                component: SheetComponent<EnvironmentType>(
                    content: AnyComponent<EnvironmentType>(MessageShotSheetContent(
                        context: context.component.context,
                        renderNode: context.component.renderNode,
                        canSendToChat: context.component.canSendToChat,
                        canOpenSettings: context.component.canOpenSettings,
                        availableHeight: context.availableSize.height,
                        dismiss: {
                            dismiss(true)
                        }
                    )),
                    style: .glass,
                    backgroundColor: .color(environment.theme.actionSheet.opaqueItemBackgroundColor),
                    followContentSizeChanges: true,
                    clipsContent: true,
                    autoAnimateOut: false,
                    externalState: sheetExternalState,
                    animateOut: animateOut,
                    onPan: {},
                    willDismiss: {}
                ),
                environment: {
                    environment
                    SheetComponentEnvironment(
                        metrics: environment.metrics,
                        deviceMetrics: environment.deviceMetrics,
                        isDisplaying: environment.value.isVisible,
                        isCentered: environment.metrics.widthClass == .regular,
                        hasInputHeight: !environment.inputHeight.isZero,
                        regularMetricsSize: CGSize(width: 430.0, height: 900.0),
                        dismiss: { animated in
                            dismiss(animated)
                        }
                    )
                },
                availableSize: context.availableSize,
                transition: context.transition
            )

            context.add(sheet
                .position(CGPoint(x: context.availableSize.width / 2.0, y: context.availableSize.height / 2.0))
            )

            if let controller = controller(), !controller.automaticallyControlPresentationContextLayout {
                var sideInset: CGFloat = 0.0
                var bottomInset: CGFloat = max(environment.safeInsets.bottom, sheetExternalState.contentHeight)
                if case .regular = environment.metrics.widthClass {
                    sideInset = floor((context.availableSize.width - 430.0) / 2.0) - 12.0
                    bottomInset = (context.availableSize.height - sheetExternalState.contentHeight) / 2.0 + sheetExternalState.contentHeight
                }

                let layout = ContainerViewLayout(
                    size: context.availableSize,
                    metrics: environment.metrics,
                    deviceMetrics: environment.deviceMetrics,
                    intrinsicInsets: UIEdgeInsets(top: 0.0, left: 0.0, bottom: bottomInset, right: 0.0),
                    safeInsets: UIEdgeInsets(top: 0.0, left: max(sideInset, environment.safeInsets.left), bottom: 0.0, right: max(sideInset, environment.safeInsets.right)),
                    reservedCorners: environment.reservedCorners,
                    division: nil,
                    additionalInsets: .zero,
                    statusBarHeight: environment.statusBarHeight,
                    inputHeight: nil,
                    inputHeightIsInteractivellyChanging: false,
                    inVoiceOver: false,
                    presentedInFormSheet: false
                )
                controller.presentationContext.containerLayoutUpdated(layout, transition: context.transition.containedViewLayoutTransition)
            }

            return context.availableSize
        }
    }
}

public final class MessageShotScreen: ViewControllerComponentContainer {
    private let context: AccountContext
    private let renderNode: MessageShotRenderNode
    private let sendToChat: ((UIImage) -> Void)?
    private let openSettingsImpl: (() -> Void)?
    // Set while a share is being encoded in the background, so a second tap does not start another.
    private var isPreparingExport = false

    /// `sendToChat` is what turns the primary button into "Send to chat"; a surface that has no
    /// chat to send into leaves it nil and the sheet falls back to Save to Photos. `openSettings`
    /// opens telepath ▸ messages ▸ shot, which this module cannot build itself.
    public init(context: AccountContext, messages: [EngineRawMessage], expandedAudioTranscriptionMessageIds: Set<EngineMessage.Id> = [], unreadMessageIds: Set<EngineMessage.Id> = [], sendToChat: ((UIImage) -> Void)?, openSettings: (() -> Void)? = nil) {
        self.context = context
        self.renderNode = MessageShotRenderNode(context: context, messages: messages, expandedAudioTranscriptionMessageIds: expandedAudioTranscriptionMessageIds, unreadMessageIds: unreadMessageIds)
        self.sendToChat = sendToChat
        self.openSettingsImpl = openSettings

        super.init(
            context: context,
            component: MessageShotSheetComponent(context: context, renderNode: self.renderNode, canSendToChat: sendToChat != nil, canOpenSettings: openSettings != nil),
            navigationBarAppearance: .none,
            statusBarStyle: .ignore,
            theme: .default
        )

        self.navigationPresentation = .flatModal
        self.automaticallyControlPresentationContextLayout = false

        // The preview's text selection menu ("Hide in Shot") opens over the sheet, positioned against its view.
        self.renderNode.presentController = { [weak self] controller, arguments in
            self?.presentInGlobalOverlay(controller, with: arguments)
        }
        self.renderNode.menuRootNode = { [weak self] in
            guard let self, self.isNodeLoaded else {
                return nil
            }
            return self.displayNode
        }
    }

    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()

        self.view.disablesInteractiveModalDismiss = true
    }

    public func dismissAnimated() {
        if let view = self.node.hostView.findTaggedView(tag: SheetComponent<ViewControllerComponentContainer.Environment>.View.Tag()) as? SheetComponent<ViewControllerComponentContainer.Environment>.View {
            view.dismissAnimated()
        }
    }

    fileprivate func openSettings() {
        self.openSettingsImpl?()
    }

    fileprivate func presentThemeSelection(sourceView: UIView, selected: TelepathShotSettings.Theme, select: @escaping (TelepathShotSettings.Theme) -> Void) {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        self.presentSelection(sourceView: sourceView, options: TelepathShotSettings.Theme.allCases.map { option in
            return (option.title(strings: presentationData.strings), option == selected, { select(option) })
        })
    }

    fileprivate func presentMessageSizeSelection(sourceView: UIView, selected: Int32, select: @escaping (Int32) -> Void) {
        let strings = TelepathStrings(self.context.sharedContext.currentPresentationData.with { $0 }.strings)
        self.presentSelection(sourceView: sourceView, options: TelepathShotSettings.messageSizeRange.map { size in
            return (strings.shotMessageSizeTitle(size), size == selected, { select(size) })
        })
    }

    fileprivate func presentTimeSelection(settings: TelepathShotSettings, select: @escaping (Bool, Bool) -> Void) {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        self.present(telepathShotTimeSheet(presentationData: presentationData, settings: settings, select: select), in: .window(.root))
    }

    private func presentSelection(sourceView: UIView, options: [(title: String, isSelected: Bool, action: () -> Void)]) {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }

        var items: [ContextMenuItem] = []
        for option in options {
            let isSelected = option.isSelected
            let action = option.action
            items.append(.action(ContextMenuActionItem(
                text: option.title,
                icon: { theme in
                    // An empty image, not none, keeps every title where the checked one is.
                    guard isSelected else {
                        return UIImage()
                    }
                    return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Check"), color: theme.contextMenu.primaryColor)
                },
                action: { c, _ in
                    c?.dismiss(completion: {
                        action()
                    })
                }
            )))
        }

        let contextController = makeContextController(
            presentationData: presentationData,
            source: .reference(MessageShotContextReferenceContentSource(controller: self, sourceView: sourceView)),
            items: .single(ContextController.Items(content: .list(items))),
            gesture: nil
        )
        self.presentInGlobalOverlay(contextController)
    }

    private func makeImage() -> UIImage? {
        return self.renderNode.renderImage()
    }

    fileprivate func shareImage() {
        // The app's share sheet ("Send to" peer list + the system share row), through `makeShareScreen`. The subject is an
        // image resource, and sending a photo flattens it to an opaque JPEG, so the transparent
        // variant would arrive with black where the background should be — render flattened, same
        // as the send-to-chat path.
        guard !self.isPreparingExport, let image = self.renderNode.renderImage(flattened: true) else {
            return
        }
        // Only the render needs the main thread (layer rendering). Scaling, encoding and writing a
        // picture of up to 24 Mpx froze the sheet for a noticeable moment, so they run in the
        // background and the share sheet is presented when they are done. The resources are still
        // stored synchronously there, before anything can be enqueued.
        self.isPreparingExport = true
        let context = self.context
        Queue.concurrentDefaultQueue().async { [weak self] in
            let subject = messageShotShareSubject(image: image, context: context)
            Queue.mainQueue().async { [weak self] in
                guard let self else {
                    return
                }
                self.isPreparingExport = false
                guard let subject else {
                    return
                }
                let shareController = self.context.sharedContext.makeShareScreen(context: self.context, params: ShareControllerParams(
                    subject: subject,
                    externalShare: true,
                    enqueued: { [weak self] peerIds, _ in
                        self?.presentSentOverlay(peerIds: peerIds)
                    }
                ))
                self.present(shareController, in: .window(.root))
            }
        }
    }

    private func presentSentOverlay(peerIds: [EnginePeer.Id]) {
        presentMessageShotSentOverlay(context: self.context, peerIds: peerIds, present: { [weak self] controller in
            self?.present(controller, in: .window(.root))
        })
    }

    fileprivate func sendImageToChat() {
        // A photo send always lands as an opaque JPEG, so the transparent variant would arrive with
        // black where the background should be — render this one flattened instead.
        guard let sendToChat = self.sendToChat, let image = self.renderNode.renderImage(flattened: true) else {
            return
        }
        self.dismissAnimated()
        sendToChat(image)
    }

    fileprivate func saveImage() {
        guard let image = self.makeImage() else {
            return
        }
        let context = self.context
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }

        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            Queue.mainQueue().async {
                guard let self else {
                    return
                }
                guard status == .authorized || status == .limited else {
                    self.present(textAlertController(
                        context: context,
                        title: presentationData.strings.AccessDenied_Title,
                        text: presentationData.strings.AccessDenied_SaveMedia,
                        actions: [
                            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                            TextAlertAction(type: .defaultAction, title: presentationData.strings.AccessDenied_Settings, action: {
                                context.sharedContext.applicationBindings.openSettings()
                            })
                        ]
                    ), in: .window(.root))
                    return
                }

                // PNG-encoding a shot of up to 24 Mpx is the slow part, so it happens off the main
                // thread, and only once access is granted.
                PHPhotoLibrary.shared().performChanges({
                    guard let data = image.pngData() else {
                        return
                    }
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }, completionHandler: { [weak self] success, _ in
                    Queue.mainQueue().async {
                        guard let self, success else {
                            return
                        }
                        self.present(UndoOverlayController(presentationData: presentationData, content: .mediaSaved(text: presentationData.strings.Gallery_ImageSaved), elevatedLayout: false, action: { _ in return false }), in: .window(.root))
                    }
                })
            }
        }
    }
}

private final class MessageShotContextReferenceContentSource: ContextReferenceContentSource {
    let controller: ViewController
    let sourceView: UIView

    init(controller: ViewController, sourceView: UIView) {
        self.controller = controller
        self.sourceView = sourceView
    }

    /// The menu hangs off the row's trailing edge, under the value it changes, rather than the
    /// middle of the row — the settings pages' pull-downs do the same.
    func transitionInfo() -> ContextControllerReferenceViewInfo? {
        let insets = UIEdgeInsets(top: -4.0, left: max(0.0, self.sourceView.bounds.width - 32.0), bottom: -4.0, right: 16.0)
        return ContextControllerReferenceViewInfo(referenceView: self.sourceView, contentAreaInScreenSpace: UIScreen.main.bounds, insets: insets)
    }
}

/// A small, complete thumbnail representation to sit in front of a shot's full-size one.
///
/// Without it a shot is a photo with exactly one representation and no `immediateThumbnailData`, so
/// every preview surface — the chat list row above all — has nothing to show but the full file, and
/// on the sending device that file is a local resource still being copied into the media box. What
/// it draws is whatever had been copied by the time it looked: the top of the picture, and
/// placeholder grey under it. Only the sender sees it, because only the sender has a resource being
/// copied rather than downloaded; and only the small surfaces do, because the bubble is seeded with
/// the complete bytes before the message is enqueued.
///
/// A separate small file ends that: it is complete the moment it is stored, it is what
/// `smallestImageRepresentation` and `tryAdditionalRepresentations` reach for, and it is small
/// enough that no surface ever waits on it.
/// Encodes a rendered shot for the share sheet and stores it as a local resource. Runs off the main
/// thread: everything here is CPU or file work, and the result is only read once it returns.
private func messageShotShareSubject(image: UIImage, context: AccountContext) -> ShareControllerSubject? {
    // The photo pipeline caps a picture at 2560 on its longest side. For a shot of a long
    // message that side is the height, so the cap lands on the width and takes the text with it,
    // and a picture sent past the cap arrives half-drawn on some clients. Past the point where
    // fitting would cost more than half the width, share the shot as a file instead -- the same
    // rule the send-to-chat path uses.
    let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    let fittedSize = pixelSize.aspectFittedOrSmaller(CGSize(width: 2560.0, height: 2560.0))
    if fittedSize.width < pixelSize.width * 0.5 {
        return messageShotShareFileSubject(image: image, pixelSize: pixelSize, context: context)
    }

    // A scale-1 bitmap of exactly the size the representation will declare, encoded the same way
    // the send-to-chat path encodes it. A representation whose dimensions disagree with its bytes
    // leaves the bubble laid out for one size and painted at another -- the picture drawn across
    // part of the bubble and placeholder grey over the rest, on this device only, because every
    // other client reads the file's own header.
    let targetSize = CGSize(width: max(1.0, floor(fittedSize.width)), height: max(1.0, floor(fittedSize.height)))
    guard let scaledImage = generateScaledImage(image: image, size: targetSize, opaque: true, scale: 1.0) else {
        return nil
    }
    // Quality raised, as on the send-to-chat path.
    let scratchFile = EngineTempBox.shared.tempFile(fileName: "file")
    let data = (compressImageToProgressiveJPEG(scaledImage, quality: 95, disableChromaSubsampling: true, tempFilePath: scratchFile.path) ?? compressImageToJPEG(scaledImage, quality: 0.95, tempFilePath: scratchFile.path))
    EngineTempBox.shared.dispose(scratchFile)
    guard let data else {
        return nil
    }
    // From the encoded bytes, not from the bitmap they came out of: a bubble laid out for
    // dimensions the file does not have paints the picture over part of itself and placeholder
    // grey over the rest.
    let encodedSize = (UIImage(data: data)?.size).flatMap { size -> CGSize? in
        return size.width >= 1.0 && size.height >= 1.0 ? size : nil
    } ?? targetSize
    let randomId = Int64.random(in: Int64.min ... Int64.max)
    let filePath = NSTemporaryDirectory() + "\(randomId).jpeg"
    do {
        try data.write(to: URL(fileURLWithPath: filePath))
    } catch {
        return nil
    }
    let resource = LocalFileReferenceMediaResource(localFilePath: filePath, randomId: randomId)
    // Seed the media box synchronously — sharing into a chat enqueues a message whose bubble
    // reads the resource straight away, and the asynchronous copy behind a local-file resource
    // would hand it a half-written file. See the same note in ChatControllerLoadDisplayNode.
    context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data, synchronous: true)
    let representation = TelegramMediaImageRepresentation(
        dimensions: PixelDimensions(encodedSize),
        resource: resource,
        progressiveSizes: [],
        immediateThumbnailData: nil,
        hasVideo: false,
        isPersonal: false
    )
    var representations: [ImageRepresentationWithReference] = []
    if let thumbnail = telepathShotThumbnailRepresentation(image: scaledImage, context: context) {
        representations.append(ImageRepresentationWithReference(representation: thumbnail, reference: .standalone(resource: thumbnail.resource)))
    }
    representations.append(ImageRepresentationWithReference(representation: representation, reference: .standalone(resource: resource)))
    return .image(representations)
}

/// Shares the shot as a lossless PNG document at its rendered resolution.
/// For a shot of a long message this is the only way it stays legible.
private func messageShotShareFileSubject(image: UIImage, pixelSize: CGSize, context: AccountContext) -> ShareControllerSubject? {
    guard let data = image.pngData() else {
        return nil
    }
    let randomId = Int64.random(in: Int64.min ... Int64.max)
    let filePath = NSTemporaryDirectory() + "\(randomId).png"
    do {
        try data.write(to: URL(fileURLWithPath: filePath))
    } catch {
        return nil
    }
    let resource = LocalFileReferenceMediaResource(localFilePath: filePath, randomId: randomId)
    context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data, synchronous: true)

    let file = TelegramMediaFile(
        fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: randomId),
        partialReference: nil,
        resource: resource,
        previewRepresentations: [],
        videoThumbnails: [],
        immediateThumbnailData: nil,
        mimeType: "image/png",
        size: Int64(data.count),
        attributes: [
            .FileName(fileName: "shot.png"),
            .ImageSize(size: PixelDimensions(pixelSize))
        ],
        alternativeRepresentations: []
    )
    return .media(.standalone(media: file), nil)
}

public func telepathShotThumbnailRepresentation(image: UIImage, context: AccountContext) -> TelegramMediaImageRepresentation? {
    let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    guard pixelSize.width >= 1.0, pixelSize.height >= 1.0 else {
        return nil
    }
    // 320 on the longest side, as the picker's own thumbnail does. A shot is tall, so this is a
    // narrow strip — which is all a 36-point row can use anyway.
    let thumbnailSize = pixelSize.aspectFitted(CGSize(width: 320.0, height: 320.0))
    let targetSize = CGSize(width: max(1.0, floor(thumbnailSize.width)), height: max(1.0, floor(thumbnailSize.height)))
    guard let thumbnailImage = generateScaledImage(image: image, size: targetSize, opaque: true, scale: 1.0) else {
        return nil
    }
    guard let data = thumbnailImage.jpegData(compressionQuality: 0.6) else {
        return nil
    }
    // Declared from the bytes, for the same reason the full-size representation is: a preview laid
    // out for dimensions the file does not have paints part of itself and leaves the rest grey.
    let encodedSize = (UIImage(data: data)?.size).flatMap { size -> CGSize? in
        return size.width >= 1.0 && size.height >= 1.0 ? size : nil
    } ?? targetSize
    let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
    // Synchronously, like the full-size one: the row that reads it is built in the same run loop
    // turn as the message it belongs to.
    context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data, synchronous: true)
    return TelegramMediaImageRepresentation(
        dimensions: PixelDimensions(encodedSize),
        resource: resource,
        progressiveSizes: [],
        immediateThumbnailData: nil,
        hasVideo: false,
        isPersonal: false
    )
}

/// The glyph a Shot option is listed with in the sheet.
private func shotOptionIconName(_ option: TelepathShotSettings.Option) -> String {
    switch option {
    case .theme:
        return "Chat/Context Menu/Palette"
    case .background:
        return "Chat/Context Menu/Image"
    case .frame:
        return "Chat/Context Menu/Stars"
    case .quality:
        return "Chat/Context Menu/ZoomIn"
    case .incoming:
        return "Chat/Context Menu/MessageBubble"
    case .names:
        return "Chat/Context Menu/TagEditName"
    case .userpics:
        return "Chat/Context Menu/User"
    case .replies:
        return "Chat/Context Menu/Quote"
    case .forwards:
        return "Chat/Context Menu/Forward"
    case .via:
        return "Chat/Context Menu/Bots"
    case .linkPreviews:
        return "Chat/Context Menu/Link"
    case .spoilers:
        return "RichText/ToolSpoiler"
    case .buttons:
        return "Chat/Context Menu/Apps"
    case .reactions:
        return "Chat/Context Menu/Reactions"
    case .comments:
        return "Chat/Context Menu/Replies"
    case .views:
        return "Chat/Context Menu/Eye"
    case .time:
        return "Chat/Context Menu/Time"
    case .readMarks:
        return "Chat/Context Menu/Read"
    }
}
