import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ContextUI
import TelepathChatExport

// telepath: chat export on profile v2: "export … history" leads the ⋯ menu, as on the classic profile
// (`PeerInfoScreenPerformButtonAction`): the export's sheet, the export in the background, and the chat opened under it,
// where its panel shows the progress.

/// the items the ⋯ menu starts with; empty while chat export is off or the profile is not a chat's.
func telepathProfileExportMenuItems(environment: ProfileActionEnvironment) -> [ContextMenuItem] {
    guard TelepathFlags.chatExport, let peer = environment.data?.peer else {
        return []
    }
    if case .secretChat = peer {
        return []
    }
    // a secret chat's profile shows its user as `peer`: the chat's own id is the controller's location.
    if (environment.controller?.chatLocation.peerId ?? peer.id).namespace == Namespaces.Peer.SecretChat {
        return []
    }
    // a chat whose content is protected from saving is not exported either.
    if peer.isCopyProtectionEnabled {
        return []
    }
    if let cachedUserData = environment.data?.cachedData as? CachedUserData, cachedUserData.flags.contains(.copyProtectionEnabled) || cachedUserData.flags.contains(.myCopyProtectionEnabled) {
        return []
    }
    let presentationData = environment.presentationData
    return [
        .action(ContextMenuActionItem(text: telepathChatExportMenuTitle(peer: peer, strings: presentationData.strings), icon: { theme in
            return telepathChatExportMenuIcon(theme)
        }, action: { [weak environment] _, f in
            f(.dismissWithoutContent)
            guard let environment else {
                return
            }
            telepathProfileExportHistory(environment: environment)
        })),
        .separator
    ]
}

private func telepathProfileExportHistory(environment: ProfileActionEnvironment) {
    let context = environment.context
    guard let peer = environment.data?.peer, let controller = environment.viewController else {
        return
    }
    let exportPeerId = environment.controller?.chatLocation.peerId ?? peer.id
    let presentationData = environment.presentationData
    let peerTitle = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
    telepathPresentChatExport(
        context: context,
        peerId: exportPeerId,
        peer: peer,
        peerTitle: peerTitle,
        threadId: environment.threadId,
        controller: controller,
        navigationController: environment.navigationController,
        exportStarted: { [weak environment] in
            guard let environment, let navigationController = environment.navigationController, let peer = environment.data?.peer else {
                return
            }
            context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), keepStack: .default))
        }
    )
}
