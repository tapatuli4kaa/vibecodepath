import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import AccountContext
import ComponentFlow
import TabBarComponent
import HorizontalTabsComponent
import HeaderPanelContainerComponent

// Telepath: the live previews at the top of the appearance settings' tabs and chat folders sections, ported from
// the tabs and folders previews: the real tab bar and folder strip
// components, drawn with sample tabs and folders and following the section's switches. both are laid out on the main
// queue, since their views are main-thread-only.

struct TelepathTabsPreviewState: Equatable {
    let showContactsTab: Bool
    let showCallsTab: Bool
    let showNewsTab: Bool
    let showTabNames: Bool
    let wideTabBar: Bool
    // Telepath: appearance ▸ tabs ▸ notification badge.
    let badgeChats: Bool
    let badgeSettings: Bool
}

struct TelepathFoldersPreviewState: Equatable {
    let foldersAtBottom: Bool
    let hideAllChats: Bool
    let smallerSpacing: Bool
    let allChatsTitle: TelepathFlags.AllChatsTitle
    let folderBadge: Bool
}

private let telepathPreviewSystemStyleGlass = true

// MARK: - Tabs

final class TelepathTabsPreviewItem: ListViewItem, ItemListItem {
    let context: AccountContext
    let presentationData: ItemListPresentationData
    let previewTitle: String
    let state: TelepathTabsPreviewState
    let sectionId: ItemListSectionId

    init(context: AccountContext, presentationData: ItemListPresentationData, previewTitle: String, state: TelepathTabsPreviewState, sectionId: ItemListSectionId) {
        self.context = context
        self.presentationData = presentationData
        self.previewTitle = previewTitle
        self.state = state
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = TelepathTabsPreviewItemNode()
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
            if let nodeValue = node() as? TelepathTabsPreviewItemNode {
                let (layout, apply) = nodeValue.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                completion(layout, { _ in
                    apply()
                })
            }
        }
    }
}

private final class TelepathTabsPreviewItemNode: ListViewItemNode {
    private let backgroundNode: ASDisplayNode
    private let maskNode: ASImageNode
    private let tabBar = ComponentView<Empty>()
    private let previewLabel: ImmediateTextNode

    // the tab the preview shows as selected, by id; nil is chats, the tab the app opens on. it outlives the re-layout
    // every switch in the section causes.
    private var selectedTabId: String?
    private var currentItem: TelepathTabsPreviewItem?
    private var currentParams: ListViewItemLayoutParams?

    init() {
        self.backgroundNode = ASDisplayNode()
        self.backgroundNode.isLayerBacked = true
        self.maskNode = ASImageNode()
        self.previewLabel = ImmediateTextNode()
        self.previewLabel.displaysAsynchronously = false
        self.previewLabel.textAlignment = .center

        super.init(layerBacked: false)

        self.addSubnode(self.backgroundNode)
        self.addSubnode(self.maskNode)
        self.addSubnode(self.previewLabel)
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }

    private func selectTab(id: String) {
        if (self.selectedTabId ?? "chats") == id {
            return
        }
        self.selectedTabId = id
        if let currentItem = self.currentItem, let currentParams = self.currentParams {
            self.updateTabBar(item: currentItem, params: currentParams, transition: .spring(duration: 0.4))
        }
    }

    private func updateTabBar(item: TelepathTabsPreviewItem, params: ListViewItemLayoutParams, transition: ComponentTransition) {
        self.currentItem = item
        self.currentParams = params

        let state = item.state
        let strings = item.presentationData.strings
        // the tabs as the root controller builds them: the static icon, and the animation the real tab plays when it is
        // selected (none under reduce motion, as there). the badges are samples: an unread count on chats, the
        // warning mark on settings.
        let allTabs: [(id: String, title: String, imageName: String, animationName: String, animationOffset: CGPoint, badge: String?, isVisible: Bool)] = [
            ("contacts", strings.Contacts_Title, "Chat List/Tabs/IconContacts", "TabContacts", CGPoint(), nil, state.showContactsTab),
            ("calls", strings.Calls_TabTitle, "Chat List/Tabs/IconCalls", "TabCalls", CGPoint(), nil, state.showCallsTab),
            ("news", strings.News_Title, "Chat List/Tabs/IconNews", "TabNews", CGPoint(x: 0.0, y: UIScreenPixel), nil, state.showNewsTab),
            ("chats", strings.DialogList_Title, "Chat List/Tabs/IconChats", "TabChats", CGPoint(x: 0.0, y: UIScreenPixel), state.badgeChats ? "3" : nil, true),
            ("settings", strings.Settings_Title, "Chat List/Tabs/IconSettings", "TabSettings", CGPoint(), state.badgeSettings ? "!" : nil, true)
        ]
        let visibleTabs = allTabs.filter { $0.isVisible }
        // a tab hidden by its switch takes the selection with it; the preview lands on chats then.
        if let selectedTabId = self.selectedTabId, !visibleTabs.contains(where: { $0.id == selectedTabId }) {
            self.selectedTabId = nil
        }
        let selectedId = self.selectedTabId ?? "chats"
        let reduceMotion = item.context.sharedContext.currentPresentationData.with { $0 }.reduceMotion

        var tabItems: [TabBarComponent.Item] = []
        for tab in visibleTabs {
            let icon: TabBarComponent.Item.Content.CustomItem.Icon
            if reduceMotion {
                icon = .bundleIcon(name: tab.imageName)
            } else {
                icon = .animation(name: tab.animationName, offset: tab.animationOffset)
            }
            let customItem = TabBarComponent.Item.Content.CustomItem(id: AnyHashable(tab.id), title: tab.title, icon: icon, badge: tab.badge)
            let id = tab.id
            tabItems.append(TabBarComponent.Item(content: .customItem(customItem), action: { [weak self] _ in
                self?.selectTab(id: id)
            }, doubleTapAction: nil, contextAction: nil))
        }

        let component = TabBarComponent(
            theme: item.presentationData.theme,
            strings: strings,
            items: tabItems,
            search: nil,
            selectedId: AnyHashable(selectedId),
            outerInsets: UIEdgeInsets(top: 0.0, left: 8.0, bottom: 8.0, right: 8.0),
            axis: .horizontal,
            isCompact: false,
            showTabNames: state.showTabNames,
            wideTabBar: state.wideTabBar
        )
        let tabBarTransition: ComponentTransition = self.tabBar.view == nil ? .immediate : transition
        let availableWidth = params.width - params.leftInset - params.rightInset
        let size = self.tabBar.update(transition: tabBarTransition, component: AnyComponent(component), environment: {}, containerSize: CGSize(width: availableWidth - 16.0, height: 92.0))
        if let view = self.tabBar.view {
            if view.superview == nil {
                self.view.addSubview(view)
            }
            let originX = params.leftInset + floor((availableWidth - size.width) * 0.5)
            tabBarTransition.setFrame(view: view, frame: CGRect(origin: CGPoint(x: originX, y: 6.0), size: size))
        }
    }

    func asyncLayout() -> (_ item: TelepathTabsPreviewItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            let contentHeight: CGFloat = 112.0
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: contentHeight), insets: insets)
            return (layout, { [weak self] in
                guard let self else {
                    return
                }
                // a switch flipped in the section animates the preview; the first layout and re-layouts with nothing
                // changed are immediate.
                let previousState = self.currentItem?.state

                telepathApplyPreviewBackground(backgroundNode: self.backgroundNode, maskNode: self.maskNode, theme: item.presentationData.theme, params: params, insets: insets, contentHeight: contentHeight)

                let transition: ComponentTransition
                if let previousState, previousState != item.state {
                    transition = .spring(duration: 0.4)
                } else {
                    transition = .immediate
                }
                self.updateTabBar(item: item, params: params, transition: transition)

                telepathLayoutPreviewLabel(self.previewLabel, text: item.previewTitle, theme: item.presentationData.theme, params: params, contentHeight: contentHeight)
            })
        }
    }
}

// MARK: - Folders

final class TelepathFoldersPreviewItem: ListViewItem, ItemListItem {
    let context: AccountContext
    let presentationData: ItemListPresentationData
    let strings: TelepathStrings
    let state: TelepathFoldersPreviewState
    let sectionId: ItemListSectionId

    init(context: AccountContext, presentationData: ItemListPresentationData, strings: TelepathStrings, state: TelepathFoldersPreviewState, sectionId: ItemListSectionId) {
        self.context = context
        self.presentationData = presentationData
        self.strings = strings
        self.state = state
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = TelepathFoldersPreviewItemNode()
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
            if let nodeValue = node() as? TelepathFoldersPreviewItemNode {
                let (layout, apply) = nodeValue.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                completion(layout, { _ in
                    apply()
                })
            }
        }
    }
}

private final class TelepathFoldersPreviewItemNode: ListViewItemNode {
    private let backgroundNode: ASDisplayNode
    private let maskNode: ASImageNode
    private let folderTabsPanel = ComponentView<Empty>()
    private let arrowNode: ASImageNode
    private let previewLabel: ImmediateTextNode

    private var selectedTabId: AnyHashable = AnyHashable("all")
    private var currentItem: TelepathFoldersPreviewItem?
    private var currentParams: ListViewItemLayoutParams?
    private var arrowImageColor: UIColor?

    init() {
        self.backgroundNode = ASDisplayNode()
        self.backgroundNode.isLayerBacked = true
        self.maskNode = ASImageNode()
        self.arrowNode = ASImageNode()
        self.arrowNode.displaysAsynchronously = false
        self.arrowNode.contentMode = .scaleAspectFit
        self.previewLabel = ImmediateTextNode()
        self.previewLabel.displaysAsynchronously = false
        self.previewLabel.textAlignment = .center

        super.init(layerBacked: false)

        self.addSubnode(self.backgroundNode)
        self.addSubnode(self.maskNode)
        self.addSubnode(self.arrowNode)
        self.addSubnode(self.previewLabel)
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }

    private func updateFolderTabs(item: TelepathFoldersPreviewItem, params: ListViewItemLayoutParams, transition: ComponentTransition) {
        self.currentItem = item
        self.currentParams = params

        let state = item.state
        let allChatsText: String
        switch state.allChatsTitle {
        case .long:
            allChatsText = item.presentationData.strings.ChatList_Tabs_AllChats
        case .automatic, .short:
            allChatsText = item.presentationData.strings.ChatList_Tabs_All
        }

        // sample unread badges, drawn only while the "notifications badge" switch keeps them on.
        let showBadges = state.folderBadge
        var tabValues: [(id: AnyHashable, title: String, badge: HorizontalTabsComponent.Tab.Badge?)] = []
        if !state.hideAllChats {
            tabValues.append((AnyHashable("all"), allChatsText, nil))
        }
        tabValues.append((AnyHashable("pm"), item.strings.appearancePreviewFolderPrivate, showBadges ? HorizontalTabsComponent.Tab.Badge(title: "3", isAccent: true) : nil))
        tabValues.append((AnyHashable("channels"), item.strings.appearancePreviewFolderChannels, nil))
        tabValues.append((AnyHashable("friends"), item.strings.appearancePreviewFolderFriends, showBadges ? HorizontalTabsComponent.Tab.Badge(title: "7", isAccent: false) : nil))
        tabValues.append((AnyHashable("news"), item.strings.appearancePreviewFolderNews, nil))

        if !tabValues.contains(where: { $0.id == self.selectedTabId }), let firstTab = tabValues.first {
            self.selectedTabId = firstTab.id
        }

        var tabs: [HorizontalTabsComponent.Tab] = []
        for value in tabValues {
            let id = value.id
            tabs.append(HorizontalTabsComponent.Tab(
                id: id,
                content: .title(HorizontalTabsComponent.Tab.Title(text: value.title, entities: [], enableAnimations: false)),
                badge: value.badge,
                action: { [weak self] in
                    self?.selectTab(id: id)
                }
            ))
        }

        let tabsComponent = HorizontalTabsComponent(
            context: nil,
            theme: item.presentationData.theme,
            tabs: tabs,
            selectedTab: self.selectedTabId,
            isEditing: false,
            layout: .fit,
            liftWhileSwitching: false,
            itemSideInset: state.smallerSpacing ? 8.0 : 16.0
        )
        let availableWidth = params.width - params.leftInset - params.rightInset
        let panelTransition: ComponentTransition = self.folderTabsPanel.view == nil ? .immediate : transition
        let panelSize = self.folderTabsPanel.update(
            transition: panelTransition,
            component: AnyComponent(HeaderPanelContainerComponent(
                theme: item.presentationData.theme,
                tabs: AnyComponent(tabsComponent),
                panels: []
            )),
            environment: {},
            containerSize: CGSize(width: availableWidth, height: 44.0)
        )
        if let view = self.folderTabsPanel.view {
            if view.superview == nil {
                self.view.addSubview(view)
            }
            panelTransition.setFrame(view: view, frame: CGRect(x: params.leftInset, y: state.foldersAtBottom ? 31.0 : 15.0, width: panelSize.width, height: panelSize.height))
        }
    }

    private func selectTab(id: AnyHashable) {
        if self.selectedTabId == id {
            return
        }
        self.selectedTabId = id
        if let currentItem = self.currentItem, let currentParams = self.currentParams {
            self.updateFolderTabs(item: currentItem, params: currentParams, transition: .easeInOut(duration: 0.2))
        }
    }

    func asyncLayout() -> (_ item: TelepathFoldersPreviewItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            let contentHeight: CGFloat = 122.0
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: contentHeight), insets: insets)
            return (layout, { [weak self] in
                guard let self else {
                    return
                }
                // a switch flipped in the section animates the preview: "all chats" and the badges come and go, the
                // strip drops and rises with "folders at bottom". the first layout and unchanged ones are immediate.
                let previousState = self.currentItem?.state
                let transition: ComponentTransition
                if let previousState, previousState != item.state {
                    transition = .spring(duration: 0.4)
                } else {
                    transition = .immediate
                }

                telepathApplyPreviewBackground(backgroundNode: self.backgroundNode, maskNode: self.maskNode, theme: item.presentationData.theme, params: params, insets: insets, contentHeight: contentHeight)

                self.updateFolderTabs(item: item, params: params, transition: transition)

                // the arrow above says the strip is moved down, over the tab bar.
                let arrowColor = item.presentationData.theme.list.itemSecondaryTextColor
                if self.arrowImageColor != arrowColor {
                    self.arrowImageColor = arrowColor
                    self.arrowNode.image = generateTintedImage(image: UIImage(systemName: "arrow.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15.0, weight: .semibold)), color: arrowColor)
                }
                let arrowFrame = CGRect(x: floor((params.width - 18.0 + params.leftInset - params.rightInset) * 0.5), y: 7.0, width: 18.0, height: 18.0)
                self.arrowNode.frame = arrowFrame
                transition.setAlpha(layer: self.arrowNode.layer, alpha: item.state.foldersAtBottom ? 1.0 : 0.0)

                telepathLayoutPreviewLabel(self.previewLabel, text: item.strings.appearancePreview, theme: item.presentationData.theme, params: params, contentHeight: contentHeight)
            })
        }
    }
}

// MARK: - Shared

// the plain block background of a preview row that starts its section (rounded at the top).
private func telepathApplyPreviewBackground(backgroundNode: ASDisplayNode, maskNode: ASImageNode, theme: PresentationTheme, params: ListViewItemLayoutParams, insets: UIEdgeInsets, contentHeight: CGFloat) {
    let hasCorners = itemListHasRoundedBlockLayout(params)
    backgroundNode.backgroundColor = theme.list.itemBlocksBackgroundColor
    maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(theme, top: true, bottom: false, glass: telepathPreviewSystemStyleGlass) : nil
    backgroundNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, UIScreenPixel)), size: CGSize(width: params.width, height: contentHeight + min(insets.top, UIScreenPixel) + min(insets.bottom, UIScreenPixel)))
    maskNode.frame = backgroundNode.frame.inset(by: UIEdgeInsets(top: 0.0, left: params.leftInset, bottom: 0.0, right: params.rightInset))
}

// the "preview" caption under a preview.
private func telepathLayoutPreviewLabel(_ label: ImmediateTextNode, text: String, theme: PresentationTheme, params: ListViewItemLayoutParams, contentHeight: CGFloat) {
    label.attributedText = NSAttributedString(string: text, font: Font.regular(13.0), textColor: theme.list.itemSecondaryTextColor)
    let width = params.width - params.leftInset - params.rightInset
    let size = label.updateLayout(CGSize(width: width, height: 20.0))
    label.frame = CGRect(origin: CGPoint(x: params.leftInset + floor((width - size.width) * 0.5), y: contentHeight - 26.0 + floor((20.0 - size.height) * 0.5)), size: size)
}
