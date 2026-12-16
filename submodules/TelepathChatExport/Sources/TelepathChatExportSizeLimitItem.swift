import Foundation
import UIKit
import AsyncDisplayKit
import Display
import ItemListUI
import PresentationDataUtils
import SwiftSignalKit
import TelegramPresentationData
import ComponentFlow
import SliderComponent

private let telepathChatExportSizeMegabyte: Int64 = 1024 * 1024

// telepath: the chat export's media limit, in discrete steps (16 mb ... 10 gb). the slider is notched (one stop per
// value); the selected size is shown large in the centre with the range bounds at the edges.
public let telepathChatExportSizeSteps: [Int64] = [
    16 * telepathChatExportSizeMegabyte,
    32 * telepathChatExportSizeMegabyte,
    64 * telepathChatExportSizeMegabyte,
    128 * telepathChatExportSizeMegabyte,
    256 * telepathChatExportSizeMegabyte,
    512 * telepathChatExportSizeMegabyte,
    1024 * telepathChatExportSizeMegabyte,
    2048 * telepathChatExportSizeMegabyte,
    3072 * telepathChatExportSizeMegabyte,
    4096 * telepathChatExportSizeMegabyte,
    6144 * telepathChatExportSizeMegabyte,
    8192 * telepathChatExportSizeMegabyte,
    10240 * telepathChatExportSizeMegabyte
]

public func telepathChatExportSizeStepIndex(for size: Int64) -> Int {
    var bestIndex = 0
    var bestDistance = Int64.max
    for (index, value) in telepathChatExportSizeSteps.enumerated() {
        let distance = abs(value - size)
        if distance < bestDistance {
            bestDistance = distance
            bestIndex = index
        }
    }
    return bestIndex
}

public final class TelepathChatExportSizeLimitItem: ListViewItem, ItemListItem {
    public let theme: PresentationTheme
    public let strings: PresentationStrings
    public let systemStyle: ItemListSystemStyle
    public let decimalSeparator: String
    public let value: Int64
    public let sectionId: ItemListSectionId
    public let updated: (Int64) -> Void

    public init(
        theme: PresentationTheme,
        strings: PresentationStrings,
        systemStyle: ItemListSystemStyle,
        decimalSeparator: String,
        value: Int64,
        sectionId: ItemListSectionId,
        updated: @escaping (Int64) -> Void
    ) {
        self.theme = theme
        self.strings = strings
        self.systemStyle = systemStyle
        self.decimalSeparator = decimalSeparator
        self.value = value
        self.sectionId = sectionId
        self.updated = updated
    }

    public func nodeConfiguredForParams(
        async: @escaping (@escaping () -> Void) -> Void,
        params: ListViewItemLayoutParams,
        synchronousLoads: Bool,
        neighbors: ListViewItemNeighbors,
        completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void
    ) {
        async {
            let node = TelepathChatExportSizeLimitItemNode()
            let (layout, apply) = node.asyncLayout()(
                self,
                params,
                itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self))
            )
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    public func updateNode(
        async: @escaping (@escaping () -> Void) -> Void,
        node: @escaping () -> ListViewItemNode,
        params: ListViewItemLayoutParams,
        neighbors: ListViewItemNeighbors,
        animation: ListViewItemUpdateAnimation,
        completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void
    ) {
        Queue.mainQueue().async {
            guard let node = node() as? TelepathChatExportSizeLimitItemNode else {
                return
            }
            let makeLayout = node.asyncLayout()
            async {
                let (layout, apply) = makeLayout(
                    self,
                    params,
                    itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self))
                )
                Queue.mainQueue().async {
                    completion(layout, { _ in apply() })
                }
            }
        }
    }
}

private final class TelepathChatExportSizeLimitItemNode: ListViewItemNode, ItemListItemNode {
    private let backgroundNode = ASDisplayNode()
    private let topStripeNode = ASDisplayNode()
    private let bottomStripeNode = ASDisplayNode()
    private let maskNode = ASImageNode()
    private let minTextNode = TextNode()
    private let maxTextNode = TextNode()
    private let valueTextNode = TextNode()

    private let slider = ComponentView<Empty>()
    private var item: TelepathChatExportSizeLimitItem?

    var tag: ItemListItemTag? {
        return nil
    }

    init() {
        self.backgroundNode.isLayerBacked = true
        self.topStripeNode.isLayerBacked = true
        self.bottomStripeNode.isLayerBacked = true
        self.minTextNode.displaysAsynchronously = false
        self.maxTextNode.displaysAsynchronously = false
        self.valueTextNode.displaysAsynchronously = false

        super.init(layerBacked: false)

        self.addSubnode(self.valueTextNode)
        self.addSubnode(self.minTextNode)
        self.addSubnode(self.maxTextNode)
    }

    func asyncLayout() -> (_ item: TelepathChatExportSizeLimitItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        let makeValueLayout = TextNode.asyncLayout(self.valueTextNode)
        let makeMinLayout = TextNode.asyncLayout(self.minTextNode)
        let makeMaxLayout = TextNode.asyncLayout(self.maxTextNode)

        return { [weak self] item, params, neighbors in
            let formatting = DataSizeStringFormatting(strings: item.strings, decimalSeparator: item.decimalSeparator)
            let selectedIndex = telepathChatExportSizeStepIndex(for: item.value)
            let valueText = dataSizeString(telepathChatExportSizeSteps[selectedIndex], formatting: formatting)
            let minText = dataSizeString(telepathChatExportSizeSteps.first!, formatting: formatting)
            let maxText = dataSizeString(telepathChatExportSizeSteps.last!, formatting: formatting)

            let (valueLayout, valueApply) = makeValueLayout(TextNodeLayoutArguments(
                attributedString: NSAttributedString(string: valueText, font: Font.semibold(17.0), textColor: item.theme.list.itemPrimaryTextColor),
                backgroundColor: nil,
                maximumNumberOfLines: 1,
                truncationType: .end,
                constrainedSize: CGSize(width: params.width, height: CGFloat.greatestFiniteMagnitude),
                alignment: .center,
                cutout: nil,
                insets: UIEdgeInsets()
            ))
            let (minLayout, minApply) = makeMinLayout(TextNodeLayoutArguments(
                attributedString: NSAttributedString(string: minText, font: Font.regular(13.0), textColor: item.theme.list.itemSecondaryTextColor),
                backgroundColor: nil,
                maximumNumberOfLines: 1,
                truncationType: .end,
                constrainedSize: CGSize(width: params.width, height: CGFloat.greatestFiniteMagnitude),
                alignment: .center,
                cutout: nil,
                insets: UIEdgeInsets()
            ))
            let (maxLayout, maxApply) = makeMaxLayout(TextNodeLayoutArguments(
                attributedString: NSAttributedString(string: maxText, font: Font.regular(13.0), textColor: item.theme.list.itemSecondaryTextColor),
                backgroundColor: nil,
                maximumNumberOfLines: 1,
                truncationType: .end,
                constrainedSize: CGSize(width: params.width, height: CGFloat.greatestFiniteMagnitude),
                alignment: .center,
                cutout: nil,
                insets: UIEdgeInsets()
            ))

            let contentSize = CGSize(width: params.width, height: 88.0)
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)
            let separatorHeight = UIScreenPixel

            return (layout, { [weak self] in
                guard let self else {
                    return
                }
                self.item = item
                self.backgroundNode.backgroundColor = item.theme.list.itemBlocksBackgroundColor
                self.topStripeNode.backgroundColor = item.theme.list.itemBlocksSeparatorColor
                self.bottomStripeNode.backgroundColor = item.theme.list.itemBlocksSeparatorColor

                if self.backgroundNode.supernode == nil {
                    self.insertSubnode(self.backgroundNode, at: 0)
                    self.insertSubnode(self.topStripeNode, at: 1)
                    self.insertSubnode(self.bottomStripeNode, at: 2)
                    self.insertSubnode(self.maskNode, at: 3)
                }

                let hasCorners = itemListHasRoundedBlockLayout(params)
                let hasTopCorners: Bool
                switch neighbors.top {
                case .sameSection(false):
                    hasTopCorners = false
                    self.topStripeNode.isHidden = true
                default:
                    hasTopCorners = true
                    self.topStripeNode.isHidden = hasCorners
                }
                let hasBottomCorners: Bool
                switch neighbors.bottom {
                case .sameSection(false):
                    hasBottomCorners = false
                    self.bottomStripeNode.isHidden = false
                default:
                    hasBottomCorners = true
                    self.bottomStripeNode.isHidden = hasCorners
                }
                self.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(
                    item.theme,
                    top: hasTopCorners,
                    bottom: hasBottomCorners,
                    glass: item.systemStyle == .glass
                ) : nil

                self.backgroundNode.frame = CGRect(
                    x: 0.0,
                    y: -min(insets.top, separatorHeight),
                    width: params.width,
                    height: contentSize.height + min(insets.top, separatorHeight) + min(insets.bottom, separatorHeight)
                )
                self.maskNode.frame = self.backgroundNode.frame.inset(by: UIEdgeInsets(top: 0.0, left: params.leftInset, bottom: 0.0, right: params.rightInset))
                self.topStripeNode.frame = CGRect(x: 0.0, y: -min(insets.top, separatorHeight), width: layout.size.width, height: separatorHeight)
                self.bottomStripeNode.frame = CGRect(x: 0.0, y: contentSize.height - separatorHeight, width: layout.size.width - (item.systemStyle == .glass ? 16.0 : 0.0), height: separatorHeight)

                let _ = valueApply()
                // the value and the slider are centred between the insets, as the min/max labels keep to them (they differ
                // beside iPhone duo's strip; with equal insets this is the row's centre).
                self.valueTextNode.frame = CGRect(x: floor((params.width - valueLayout.size.width + params.leftInset - params.rightInset) * 0.5), y: 12.0, width: valueLayout.size.width, height: valueLayout.size.height)
                let _ = minApply()
                self.minTextNode.frame = CGRect(x: params.leftInset + 16.0, y: 16.0, width: minLayout.size.width, height: minLayout.size.height)
                let _ = maxApply()
                self.maxTextNode.frame = CGRect(x: params.width - params.rightInset - 16.0 - maxLayout.size.width, y: 16.0, width: maxLayout.size.width, height: maxLayout.size.height)

                let sliderSize = self.slider.update(
                    transition: .immediate,
                    component: AnyComponent(
                        SliderComponent(
                            content: .discrete(.init(
                                valueCount: telepathChatExportSizeSteps.count,
                                value: selectedIndex,
                                markPositions: true,
                                valueUpdated: { [weak self] position in
                                    guard let self, let item = self.item else {
                                        return
                                    }
                                    let clamped = max(0, min(telepathChatExportSizeSteps.count - 1, position))
                                    item.updated(telepathChatExportSizeSteps[clamped])
                                }
                            )),
                            useNative: true,
                            trackBackgroundColor: item.theme.list.itemSwitchColors.frameColor,
                            trackForegroundColor: item.theme.list.itemAccentColor
                        )
                    ),
                    environment: {},
                    containerSize: CGSize(width: params.width - params.leftInset - params.rightInset - 15.0 * 2.0, height: 44.0)
                )
                if let sliderView = self.slider.view {
                    if sliderView.superview == nil {
                        self.view.addSubview(sliderView)
                    }
                    sliderView.frame = CGRect(origin: CGPoint(x: floorToScreenPixels((params.width - sliderSize.width + params.leftInset - params.rightInset) / 2.0), y: 40.0), size: sliderSize)
                }
            })
        }
    }
}
