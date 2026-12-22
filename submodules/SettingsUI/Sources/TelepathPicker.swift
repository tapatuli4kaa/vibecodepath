import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import AccountContext
import ContextUI
import AppBundle

// telepath: a setting picked from several options shows them in a menu anchored to its row, with a checkmark on each
// chosen one, as ios's pull-down menus do. the menu is modal: while it shows, the list neither scrolls nor takes taps,
// and a tap on an option or anywhere outside it closes it.

/// one option of a row's menu: what it reads, whether it is chosen now, and what choosing it does.
struct TelepathPickerOption {
    let title: String
    let isSelected: Bool
    let action: () -> Void
}

/// hangs the menu under the row's value.
private final class TelepathPickerReferenceContentSource: ContextReferenceContentSource {
    private let sourceView: UIView

    init(sourceView: UIView) {
        self.sourceView = sourceView
    }

    func transitionInfo() -> ContextControllerReferenceViewInfo? {
        return ContextControllerReferenceViewInfo(referenceView: self.sourceView, contentAreaInScreenSpace: mainWindowScreenBounds, insets: UIEdgeInsets(top: -4.0, left: 0.0, bottom: -4.0, right: 0.0))
    }
}

/// shows `options` in a menu over `controller`, anchored to the value of the row `sourceNode` draws.
func telepathPresentPicker(context: AccountContext, controller: ViewController, sourceNode: ItemListDisclosureItemNode, options: [TelepathPickerOption]) {
    var items: [ContextMenuItem] = []
    for option in options {
        let isSelected = option.isSelected
        let action = option.action
        items.append(.action(ContextMenuActionItem(text: option.title, icon: { theme in
            if isSelected {
                return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Check"), color: theme.contextMenu.primaryColor)
            } else {
                return UIImage()
            }
        }, iconPosition: .left, action: { _, f in
            f(.default)
            action()
        }, accessibilityIsSelected: isSelected)))
    }
    telepathPresentRowMenu(context: context, controller: controller, sourceNode: sourceNode, sourceView: sourceNode.labelNode.view, items: items)
}

/// shows `items` in a menu over `controller`, anchored to `sourceView` of the row `sourceNode` draws.
func telepathPresentRowMenu(context: AccountContext, controller: ViewController, sourceNode: ItemListDisclosureItemNode, sourceView: UIView, items: [ContextMenuItem]) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let contextController = makeContextController(
        presentationData: presentationData,
        source: .reference(TelepathPickerReferenceContentSource(sourceView: sourceView)),
        items: .single(ContextController.Items(content: .list(items))),
        gesture: nil
    )
    sourceNode.updateHasContextMenu(hasContextMenu: true)
    contextController.dismissed = { [weak sourceNode] in
        sourceNode?.updateHasContextMenu(hasContextMenu: false)
    }
    controller.presentInGlobalOverlay(contextController, with: nil)
}
