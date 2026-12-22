import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import AccountContext
// telepath: messages ▸ exported chats.
import TelepathChatExport

// telepath: tp://settings links. `tp://settings` opens telepath's settings, `tp://settings/<page>` one of its pages,
// and `tp://settings/<page>/<row>` the page scrolled to the row, which blinks. a link only navigates: it never changes
// a setting or runs a row's action. the pages and rows are listed in docs/telepath-deep-links.md, which
// build-system/Make/tests/test_telepath_deep_links.py keeps in step with the code.
//
// every name is spelled out (the pages' raw values, and each row's name beside the row): release builds strip
// reflection names, so nothing here is derived from a type's or case's name.

/// a page of telepath's settings, by its name in a link.
public enum TelepathSettingsDeepLinkPage: String, CaseIterable {
    case root = ""
    case accounts = "accounts"
    case accountNotifications = "account-notifications"
    case messages = "messages"
    case appearance = "appearance"
    case chats = "chats"
    case stickers = "stickers"
    case settingsMenu = "settings-menu"
    case myBadges = "my-badges"
    case settings = "settings"
    case profiles = "profiles"
    case crashLogs = "crash-logs"
    // telepath: messages ▸ round videos & voice messages.
    case recording = "recording"
    // telepath: the other pages of messages: read actions, the context menu, the shot and exported chats.
    case readActions = "read-actions"
    case contextMenu = "context-menu"
    case shot = "shot"
    case exportedChats = "exported-chats"

    /// the pages a user goes through to reach this one, from telepath's settings on, so back leads where it would.
    var parents: [TelepathSettingsDeepLinkPage] {
        switch self {
        case .root:
            return []
        case .accounts, .messages, .appearance, .settings:
            return [.root]
        case .accountNotifications:
            return [.root, .accounts]
        case .chats, .stickers, .settingsMenu, .myBadges:
            return [.root, .appearance]
        case .profiles, .crashLogs:
            return [.root, .settings]
        case .recording, .readActions, .contextMenu, .shot, .exportedChats:
            return [.root, .messages]
        }
    }
}

/// a parsed tp://settings link.
public struct TelepathSettingsDeepLink: Equatable {
    public let page: TelepathSettingsDeepLinkPage
    /// the row as its page names it (`page/row`), or nil for the page itself.
    public let row: String?

    /// the link `url` names, or nil when it is not a tp://settings link. a row that its page does not have opens the
    /// page without a blink.
    public static func parse(_ url: String) -> TelepathSettingsDeepLink? {
        guard let components = URLComponents(string: url), let scheme = components.scheme?.lowercased(), scheme == "tp" else {
            return nil
        }
        guard components.user == nil, components.password == nil, components.port == nil, components.query == nil, components.fragment == nil else {
            return nil
        }
        guard let host = components.host?.lowercased(), host == "settings" else {
            return nil
        }
        let parts = components.path.lowercased().split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        for part in parts {
            if part.isEmpty || !part.allSatisfy({ ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") || $0 == "-" }) {
                return nil
            }
        }
        switch parts.count {
        case 0:
            return TelepathSettingsDeepLink(page: .root, row: nil)
        case 1:
            guard let page = TelepathSettingsDeepLinkPage(rawValue: parts[0]), page != .root else {
                return nil
            }
            return TelepathSettingsDeepLink(page: page, row: nil)
        case 2:
            guard let page = TelepathSettingsDeepLinkPage(rawValue: parts[0]), page != .root else {
                return nil
            }
            return TelepathSettingsDeepLink(page: page, row: parts[0] + "/" + parts[1])
        default:
            return nil
        }
    }
}

/// names a row in a link: `page/row`. written as a call so every row's name is spelled out where the row is.
func telepathRow(deepLink: String) -> String {
    return deepLink
}

/// opens `link` on the navigation `navigationController` (the root one when nil): the pages before it, then its page.
public func telepathOpenSettingsDeepLink(context: AccountContext, link: TelepathSettingsDeepLink, navigationController: NavigationController?) {
    guard let navigationController = navigationController ?? (context.sharedContext.mainWindow?.viewController as? NavigationController) else {
        return
    }
    var controllers: [ViewController] = []
    for page in link.page.parents {
        controllers.append(telepathSettingsDeepLinkController(context: context, page: page, focus: nil))
    }
    let focus = link.row.flatMap { TelepathSettingsFocus(row: $0) }
    controllers.append(telepathSettingsDeepLinkController(context: context, page: link.page, focus: focus))
    navigationController.view.endEditing(true)
    navigationController.setViewControllers(navigationController.viewControllers + controllers.map { $0 as UIViewController }, animated: true)
}

/// opens the settings profiles page (the pages before it first), which fetches the profile published under `code` and
/// shows what applying it would change.
public func telepathOpenSharedProfile(context: AccountContext, code: String, navigationController: NavigationController?) {
    guard let navigationController = navigationController ?? (context.sharedContext.mainWindow?.viewController as? NavigationController) else {
        return
    }
    var controllers: [ViewController] = []
    for page in TelepathSettingsDeepLinkPage.profiles.parents {
        controllers.append(telepathSettingsDeepLinkController(context: context, page: page, focus: nil))
    }
    controllers.append(telepathSettingsProfilesController(context: context, importCode: code))
    navigationController.view.endEditing(true)
    navigationController.setViewControllers(navigationController.viewControllers + controllers.map { $0 as UIViewController }, animated: true)
}

private func telepathSettingsDeepLinkController(context: AccountContext, page: TelepathSettingsDeepLinkPage, focus: TelepathSettingsFocus?) -> ViewController {
    switch page {
    case .root, .accounts, .messages, .appearance, .settings:
        return telepathSettingsLinkedPageController(context: context, page: page, focus: focus)
    case .accountNotifications:
        return telepathAccountNotificationsController(context: context)
    case .chats:
        return telepathChatsSettingsController(context: context, focus: focus)
    case .stickers:
        return telepathStickersSettingsController(context: context, focus: focus)
    case .settingsMenu:
        return telepathSettingsMenuController(context: context, focus: focus)
    case .myBadges:
        return telepathMyBadgesController(context: context)
    case .profiles:
        return telepathSettingsProfilesController(context: context)
    case .crashLogs:
        return telepathCrashLogsController(context: context)
    case .recording:
        return telepathRecordingSettingsController(context: context, focus: focus)
    case .readActions:
        return telepathReadActionsSettingsController(context: context, focus: focus)
    case .contextMenu:
        return telepathContextMenuSettingsController(context: context, focus: focus)
    case .shot:
        return telepathShotSettingsController(context: context, focus: focus)
    case .exportedChats:
        return telepathExportedChatsController(context: context)
    }
}

/// a link's row on its page: the page scrolls to it when it opens and it blinks once the page shows.
final class TelepathSettingsFocus {
    let row: String
    /// the row's place in the list the page shows now; nil while the page does not show it.
    private var index: Int?
    private var didBlink = false

    init(row: String) {
        self.row = row
    }

    /// notes where the row is among `rows` (each entry's link name, nil for one without) and gives the scroll that
    /// brings it to the middle of the page, for the page's first state.
    func update(rows: [String?]) -> ListViewScrollToItem? {
        self.index = rows.firstIndex(where: { $0 == self.row })
        guard let index = self.index else {
            return nil
        }
        return ListViewScrollToItem(index: index, position: .center(.top), animated: false, curve: .Default(duration: nil), directionHint: .Down)
    }

    /// blinks the row once `controller` has appeared.
    func install(in controller: ItemListController, context: AccountContext) {
        let previousDidAppear = controller.didAppear
        controller.didAppear = { [weak self, weak controller] firstTime in
            previousDidAppear?(firstTime)
            guard firstTime else {
                return
            }
            Queue.mainQueue().after(0.2, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                self.blink(in: controller, context: context)
            })
        }
    }

    private func blink(in controller: ItemListController, context: AccountContext) {
        guard !self.didBlink, let index = self.index else {
            return
        }
        let theme = context.sharedContext.currentPresentationData.with { $0 }.theme
        controller.forEachItemNode { node in
            if node.index == index {
                self.didBlink = true
                telepathBlinkRow(node, color: theme.list.itemAccentColor)
            }
        }
    }
}

/// a soft tint over the row's card that fades in and out twice.
private func telepathBlinkRow(_ node: ListViewItemNode, color: UIColor) {
    var sideInsets = UIEdgeInsets()
    var parent = node.supernode
    while let current = parent {
        if let listView = current as? ListView {
            sideInsets = listView.insets
            break
        }
        parent = current.supernode
    }
    let width = node.bounds.width - sideInsets.left - sideInsets.right
    let height = node.contentSize.height
    guard width > 0.0, height > 0.0 else {
        return
    }
    let overlay = UIView(frame: CGRect(x: sideInsets.left, y: 0.0, width: width, height: height).insetBy(dx: 2.0, dy: 2.0))
    overlay.isUserInteractionEnabled = false
    overlay.backgroundColor = color.withAlphaComponent(0.2)
    overlay.layer.cornerRadius = min(12.0, overlay.bounds.height * 0.5)
    overlay.layer.cornerCurve = .continuous
    overlay.alpha = 0.0
    node.view.addSubview(overlay)
    UIView.animateKeyframes(withDuration: 1.6, delay: 0.0, options: [.allowUserInteraction, .calculationModeCubic], animations: {
        UIView.addKeyframe(withRelativeStartTime: 0.0, relativeDuration: 0.2, animations: {
            overlay.alpha = 1.0
        })
        UIView.addKeyframe(withRelativeStartTime: 0.2, relativeDuration: 0.2, animations: {
            overlay.alpha = 0.3
        })
        UIView.addKeyframe(withRelativeStartTime: 0.4, relativeDuration: 0.2, animations: {
            overlay.alpha = 1.0
        })
        UIView.addKeyframe(withRelativeStartTime: 0.6, relativeDuration: 0.4, animations: {
            overlay.alpha = 0.0
        })
    }, completion: { _ in
        overlay.removeFromSuperview()
    })
}
