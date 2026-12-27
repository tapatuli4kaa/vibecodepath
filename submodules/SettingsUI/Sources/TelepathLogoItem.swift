import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import AppBundle

// Telepath: the logo with the name beside it, at the left above everything on telepath's settings page, and the app's
// version and build number at its right, on the name's baseline.

final class TelepathLogoItem: ListViewItem, ItemListItem {
    let presentationData: ItemListPresentationData
    let version: String
    let sectionId: ItemListSectionId
    let isAlwaysPlain: Bool = true

    init(presentationData: ItemListPresentationData, version: String, sectionId: ItemListSectionId) {
        self.presentationData = presentationData
        self.version = version
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = TelepathLogoItemNode()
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
            if let nodeValue = node() as? TelepathLogoItemNode {
                let (layout, apply) = nodeValue.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                completion(layout, { _ in
                    apply()
                })
            }
        }
    }
}

private final class TelepathLogoItemNode: ListViewItemNode {
    private let imageNode: ASImageNode
    private let versionNode: ImmediateTextNode

    init() {
        self.imageNode = ASImageNode()
        self.imageNode.isLayerBacked = true
        self.imageNode.displaysAsynchronously = false
        self.imageNode.displayWithoutProcessing = true
        self.versionNode = ImmediateTextNode()
        self.versionNode.maximumNumberOfLines = 1
        self.versionNode.displaysAsynchronously = false
        self.versionNode.isUserInteractionEnabled = false

        super.init(layerBacked: false)

        self.addSubnode(self.imageNode)
        self.addSubnode(self.versionNode)
        self.isAccessibilityElement = true
        self.accessibilityLabel = "telepath"
        self.accessibilityTraits = .image
    }

    func asyncLayout() -> (_ item: TelepathLogoItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            // the name is drawn in black for light themes and in white for dark ones.
            let image = UIImage(bundleImageName: item.presentationData.theme.overallDarkAppearance ? "TelepathLogoDark" : "TelepathLogoLight")
            let imageSize = image?.size ?? CGSize(width: 191.0, height: 40.0)
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: imageSize.height), insets: itemListNeighborsGroupedInsets(neighbors, params))
            return (layout, { [weak self] in
                guard let self else {
                    return
                }
                self.imageNode.image = image
                let imageFrame = CGRect(origin: CGPoint(x: params.leftInset + 16.0, y: 0.0), size: imageSize)
                self.imageNode.frame = imageFrame

                // the name stands on this line of the picture; only its "p" goes below.
                let baseline: CGFloat = 33.0
                let font = Font.regular(15.0)
                let versionX = imageFrame.maxX + 8.0
                self.versionNode.attributedText = NSAttributedString(string: item.version, font: font, textColor: item.presentationData.theme.list.itemSecondaryTextColor)
                let versionSize = self.versionNode.updateLayout(CGSize(width: max(1.0, params.width - params.rightInset - 16.0 - versionX), height: 100.0))
                self.versionNode.frame = CGRect(origin: CGPoint(x: versionX, y: floorToScreenPixels(baseline - font.ascender)), size: versionSize)
                self.accessibilityLabel = "telepath \(item.version)"
            })
        }
    }
}
