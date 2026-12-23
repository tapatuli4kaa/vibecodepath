import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import AppBundle

// Telepath: the logo with the name beside it, at the left above everything on telepath's settings page.

final class TelepathLogoItem: ListViewItem, ItemListItem {
    let presentationData: ItemListPresentationData
    let sectionId: ItemListSectionId
    let isAlwaysPlain: Bool = true

    init(presentationData: ItemListPresentationData, sectionId: ItemListSectionId) {
        self.presentationData = presentationData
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

    init() {
        self.imageNode = ASImageNode()
        self.imageNode.isLayerBacked = true
        self.imageNode.displaysAsynchronously = false
        self.imageNode.displayWithoutProcessing = true

        super.init(layerBacked: false)

        self.addSubnode(self.imageNode)
        self.isAccessibilityElement = true
        self.accessibilityLabel = "telepath"
        self.accessibilityTraits = .image
    }

    func asyncLayout() -> (_ item: TelepathLogoItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            // the name is drawn in black for light themes and in white for dark ones.
            let image = UIImage(bundleImageName: item.presentationData.theme.overallDarkAppearance ? "TelepathLogoDark" : "TelepathLogoLight")
            let imageSize = image?.size ?? CGSize(width: 191.0, height: 40.0)
            let bottomSpacing: CGFloat = 20.0
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: imageSize.height + bottomSpacing), insets: itemListNeighborsGroupedInsets(neighbors, params))
            return (layout, { [weak self] in
                guard let self else {
                    return
                }
                self.imageNode.image = image
                self.imageNode.frame = CGRect(origin: CGPoint(x: params.leftInset + 16.0, y: 0.0), size: imageSize)
            })
        }
    }
}
