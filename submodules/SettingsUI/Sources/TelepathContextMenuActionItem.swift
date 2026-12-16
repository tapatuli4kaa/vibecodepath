import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI

// telepath: a row of settings ▸ telepath ▸ messages ▸ context menu: an action's menu icon, its title and either a switch
// (whether it is in the menu itself) or, in edit mode, a handle to drag it to another place.
final class TelepathContextMenuActionItem: ListViewItem, ItemListItem {
    let presentationData: ItemListPresentationData
    let icon: UIImage?
    let title: String
    let value: Bool
    let enabled: Bool
    let displaySwitch: Bool
    let displayReorderControl: Bool
    let sectionId: ItemListSectionId
    let updated: (Bool) -> Void

    init(presentationData: ItemListPresentationData, icon: UIImage?, title: String, value: Bool, enabled: Bool, displaySwitch: Bool, displayReorderControl: Bool, sectionId: ItemListSectionId, updated: @escaping (Bool) -> Void) {
        self.presentationData = presentationData
        self.icon = icon
        self.title = title
        self.value = value
        self.enabled = enabled
        self.displaySwitch = displaySwitch
        self.displayReorderControl = displayReorderControl
        self.sectionId = sectionId
        self.updated = updated
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = TelepathContextMenuActionItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))

            node.contentSize = layout.contentSize
            node.insets = layout.insets

            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply(false) })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            if let nodeValue = node() as? TelepathContextMenuActionItemNode {
                let makeLayout = nodeValue.asyncLayout()

                async {
                    let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                    Queue.mainQueue().async {
                        completion(layout, { _ in
                            var animated = true
                            if case .None = animation {
                                animated = false
                            }
                            apply(animated)
                        })
                    }
                }
            }
        }
    }

    var selectable: Bool {
        return false
    }
}

private final class TelepathContextMenuActionItemNode: ListViewItemNode, ItemListItemNode {
    private let backgroundNode: ASDisplayNode
    private let topStripeNode: ASDisplayNode
    private let bottomStripeNode: ASDisplayNode
    private let maskNode: ASImageNode

    private let iconNode: ASImageNode
    private let titleNode: TextNode
    private let switchNode: SwitchNode
    private let switchGestureNode: ASDisplayNode
    private var reorderControlNode: ItemListEditableReorderControlNode?

    private let activateArea: AccessibilityAreaNode

    private var item: TelepathContextMenuActionItem?

    var tag: ItemListItemTag? {
        return nil
    }

    init() {
        self.backgroundNode = ASDisplayNode()
        self.backgroundNode.isLayerBacked = true

        self.topStripeNode = ASDisplayNode()
        self.topStripeNode.isLayerBacked = true

        self.bottomStripeNode = ASDisplayNode()
        self.bottomStripeNode.isLayerBacked = true

        self.maskNode = ASImageNode()
        self.maskNode.isUserInteractionEnabled = false

        self.iconNode = ASImageNode()
        self.iconNode.isLayerBacked = true
        self.iconNode.displaysAsynchronously = false

        self.titleNode = TextNode()
        self.titleNode.isUserInteractionEnabled = false

        self.switchNode = SwitchNode()
        self.switchGestureNode = ASDisplayNode()

        self.activateArea = AccessibilityAreaNode()

        super.init(layerBacked: false)

        self.addSubnode(self.iconNode)
        self.addSubnode(self.titleNode)
        self.addSubnode(self.switchNode)
        self.addSubnode(self.switchGestureNode)
        self.addSubnode(self.activateArea)

        self.activateArea.activate = { [weak self] in
            guard let self, let item = self.item, item.displaySwitch, item.enabled else {
                return false
            }
            let value = !self.switchNode.isOn
            self.switchNode.setOn(value, animated: true)
            item.updated(value)
            return true
        }
    }

    override func didLoad() {
        super.didLoad()

        (self.switchNode.view as? UISwitch)?.addTarget(self, action: #selector(self.switchValueChanged(_:)), for: .valueChanged)
        self.switchNode.view.accessibilityElementsHidden = true
    }

    func asyncLayout() -> (_ item: TelepathContextMenuActionItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, (Bool) -> Void) {
        let makeTitleLayout = TextNode.asyncLayout(self.titleNode)
        let reorderControlLayout = ItemListEditableReorderControlNode.asyncLayout(self.reorderControlNode)
        let currentItem = self.item

        return { [weak self] item, params, neighbors in
            let theme = item.presentationData.theme
            let separatorHeight = UIScreenPixel
            let separatorRightInset: CGFloat = 16.0
            let insets = itemListNeighborsGroupedInsets(neighbors, params)

            var updatedTheme: PresentationTheme?
            if currentItem?.presentationData.theme !== theme {
                updatedTheme = theme
            }

            var reorderSizeAndApply: (CGFloat, (CGFloat, Bool, ContainedViewLayoutTransition) -> ItemListEditableReorderControlNode)?
            var rightControlWidth: CGFloat = 0.0
            if item.displayReorderControl {
                let value = reorderControlLayout(theme)
                reorderSizeAndApply = value
                rightControlWidth = value.0 + 8.0
            } else if item.displaySwitch {
                rightControlWidth = 63.0 + 15.0 + 10.0
            }

            let leftInset: CGFloat = 16.0 + params.leftInset + 43.0
            let titleFont = Font.regular(item.presentationData.fontSize.itemListBaseFontSize)
            let (titleLayout, titleApply) = makeTitleLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.title, font: titleFont, textColor: theme.list.itemPrimaryTextColor), backgroundColor: nil, maximumNumberOfLines: 0, truncationType: .end, constrainedSize: CGSize(width: max(1.0, params.width - leftInset - params.rightInset - max(rightControlWidth, 16.0)), height: CGFloat.greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))

            let verticalInset: CGFloat = 15.0
            let contentSize = CGSize(width: params.width, height: max(52.0, titleLayout.size.height + verticalInset * 2.0))
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)

            return (layout, { [weak self] animated in
                guard let self else {
                    return
                }
                let transition: ContainedViewLayoutTransition = animated ? .animated(duration: 0.3, curve: .spring) : .immediate
                self.item = item

                if let _ = updatedTheme {
                    self.backgroundNode.backgroundColor = theme.list.itemBlocksBackgroundColor
                    self.topStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor
                    self.bottomStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor
                    self.switchNode.frameColor = theme.list.itemSwitchColors.frameColor
                    self.switchNode.contentColor = theme.list.itemSwitchColors.contentColor
                    self.switchNode.handleColor = theme.list.itemSwitchColors.handleColor
                }

                if self.backgroundNode.supernode == nil {
                    self.insertSubnode(self.backgroundNode, at: 0)
                    self.insertSubnode(self.topStripeNode, at: 1)
                    self.insertSubnode(self.bottomStripeNode, at: 2)
                    self.addSubnode(self.maskNode)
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
                let bottomStripeInset: CGFloat
                switch neighbors.bottom {
                case .sameSection(false):
                    bottomStripeInset = leftInset
                    self.bottomStripeNode.isHidden = false
                default:
                    bottomStripeInset = 0.0
                    hasBottomCorners = true
                    self.bottomStripeNode.isHidden = hasCorners
                }
                self.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(theme, top: hasTopCorners, bottom: hasBottomCorners, glass: true) : nil

                let backgroundFrame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: params.width, height: contentSize.height + min(insets.top, separatorHeight) + min(insets.bottom, separatorHeight)))
                self.backgroundNode.frame = backgroundFrame
                self.maskNode.frame = CGRect(x: backgroundFrame.minX + params.leftInset, y: backgroundFrame.minY, width: backgroundFrame.width - params.leftInset - params.rightInset, height: backgroundFrame.height)
                self.topStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: params.width, height: separatorHeight))
                self.bottomStripeNode.frame = CGRect(origin: CGPoint(x: bottomStripeInset, y: contentSize.height - separatorHeight), size: CGSize(width: params.width - params.rightInset - bottomStripeInset - separatorRightInset, height: separatorHeight))

                self.iconNode.image = item.icon
                if let icon = item.icon {
                    self.iconNode.frame = CGRect(origin: CGPoint(x: params.leftInset + floor((leftInset - params.leftInset - icon.size.width) / 2.0), y: floor((contentSize.height - icon.size.height) / 2.0)), size: icon.size)
                }

                let _ = titleApply()
                self.titleNode.frame = CGRect(origin: CGPoint(x: leftInset, y: floorToScreenPixels((contentSize.height - titleLayout.size.height) / 2.0) + 1.0), size: titleLayout.size)

                if let switchView = self.switchNode.view as? UISwitch {
                    if self.switchNode.bounds.size.width.isZero {
                        switchView.sizeToFit()
                    }
                    let switchSize = switchView.bounds.size
                    self.switchNode.frame = CGRect(origin: CGPoint(x: params.width - params.rightInset - switchSize.width - 15.0, y: floor((contentSize.height - switchSize.height) / 2.0)), size: switchSize)
                    if switchView.isOn != item.value {
                        switchView.setOn(item.value, animated: animated)
                    }
                    switchView.isEnabled = item.enabled
                }
                self.switchGestureNode.frame = self.switchNode.frame
                self.switchGestureNode.isHidden = true
                transition.updateAlpha(node: self.switchNode, alpha: item.displaySwitch ? 1.0 : 0.0)
                self.switchNode.isUserInteractionEnabled = item.displaySwitch && item.enabled

                if let reorderSizeAndApply {
                    let reorderFrame = CGRect(origin: CGPoint(x: params.width - params.rightInset - reorderSizeAndApply.0, y: 0.0), size: CGSize(width: reorderSizeAndApply.0, height: contentSize.height))
                    if self.reorderControlNode == nil {
                        let reorderControlNode = reorderSizeAndApply.1(contentSize.height, false, .immediate)
                        self.reorderControlNode = reorderControlNode
                        self.addSubnode(reorderControlNode)
                        reorderControlNode.alpha = 0.0
                        transition.updateAlpha(node: reorderControlNode, alpha: 1.0)
                    } else {
                        let _ = reorderSizeAndApply.1(contentSize.height, false, transition)
                    }
                    self.reorderControlNode?.frame = reorderFrame
                } else if let reorderControlNode = self.reorderControlNode {
                    self.reorderControlNode = nil
                    transition.updateAlpha(node: reorderControlNode, alpha: 0.0, completion: { [weak reorderControlNode] _ in
                        reorderControlNode?.removeFromSupernode()
                    })
                }

                self.activateArea.frame = CGRect(origin: CGPoint(x: params.leftInset, y: 0.0), size: CGSize(width: params.width - params.leftInset - params.rightInset, height: contentSize.height))
                self.activateArea.accessibilityLabel = item.title
                if item.displaySwitch {
                    self.activateArea.accessibilityValue = item.value ? item.presentationData.strings.VoiceOver_Common_On : item.presentationData.strings.VoiceOver_Common_Off
                    self.activateArea.accessibilityHint = item.presentationData.strings.VoiceOver_Common_SwitchHint
                } else {
                    self.activateArea.accessibilityValue = nil
                    self.activateArea.accessibilityHint = nil
                }
                var traits: UIAccessibilityTraits = item.displaySwitch ? .button : .staticText
                if item.displaySwitch && !item.enabled {
                    traits.insert(.notEnabled)
                }
                self.activateArea.accessibilityTraits = traits
                self.activateArea.view.accessibilityCustomActions = reorderSizeAndApply != nil ? self.itemListReorderAccessibilityCustomActions(strings: item.presentationData.strings) : nil
            })
        }
    }

    override func isReorderable(at point: CGPoint) -> Bool {
        if let reorderControlNode = self.reorderControlNode, reorderControlNode.frame.contains(point) {
            return true
        }
        return false
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }

    @objc private func switchValueChanged(_ switchView: UISwitch) {
        if let item = self.item {
            item.updated(switchView.isOn)
        }
    }
}
