import Foundation
import UIKit
import Display
import AppBundle
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import UndoUI

// telepath: the chat export as a profile's ⋯ menu starts it (the classic profile, profile v2 and saved messages share
// it): the export's sheet, then the export in the background, with an alert when it fails and a toast that opens it
// when it is done.

/// "export chat history", "export group history" or "export channel history".
public func telepathChatExportMenuTitle(peer: EnginePeer, strings: PresentationStrings) -> String {
    let telepathStrings = TelepathStrings(strings)
    switch peer {
    case .legacyGroup:
        return telepathStrings.exportGroupHistory
    case let .channel(channel):
        if case .group = channel.info {
            return telepathStrings.exportGroupHistory
        } else {
            return telepathStrings.exportChannelHistory
        }
    default:
        return telepathStrings.exportChatHistory
    }
}

/// the export's icon for a context menu.
public func telepathChatExportMenuIcon(_ theme: PresentationTheme) -> UIImage? {
    return generateTintedImage(image: UIImage(bundleImageName: "TelepathChatExport"), color: theme.contextMenu.primaryColor)
}

/// presents the export's sheet for `peerId` and starts the export the sheet confirms. a forum lists its topics, with
/// the one the profile was opened from (`threadId`) selected; elsewhere `threadId` exports that thread only.
/// `exportStarted` runs once the export is running (a profile opens the chat, whose panel shows the progress).
public func telepathPresentChatExport(
    context: AccountContext,
    peerId: EnginePeer.Id,
    peer: EnginePeer?,
    peerTitle: String,
    threadId: Int64?,
    controller: ViewController,
    navigationController: NavigationController?,
    exportStarted: (() -> Void)? = nil
) {
    var forumPeerId: EnginePeer.Id?
    var initialConfiguration = TelepathChatExportConfiguration()
    if case let .channel(channel) = peer, channel.flags.contains(.isForum) {
        forumPeerId = peerId
        if let threadId {
            initialConfiguration.topicIds = [threadId]
        }
    }
    let exportThreadId: Int64? = forumPeerId == nil ? threadId : nil
    let sheet = telepathChatExportSettingsController(context: context, forumPeerId: forumPeerId, initialConfiguration: initialConfiguration, completion: { [weak controller, weak navigationController] configuration in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        TelepathChatExportManager.shared.start(
            context: context,
            peerId: peerId,
            threadId: exportThreadId,
            peerTitle: peerTitle,
            configuration: configuration,
            completion: { [weak controller, weak navigationController] result in
                let hostController: ViewController?
                if let topController = navigationController?.topViewController as? ViewController {
                    hostController = topController
                } else {
                    hostController = controller
                }
                guard let hostController else {
                    return
                }
                let strings = TelepathStrings(presentationData.strings)
                switch result {
                case let .failure(error):
                    if case .cancelled = error {
                        return
                    }
                    hostController.present(textAlertController(
                        context: context,
                        title: strings.exportFailedTitle,
                        text: error.displayText(strings: presentationData.strings),
                        actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]
                    ), in: .window(.root))
                case let .success(outcome):
                    hostController.present(UndoOverlayController(
                        presentationData: presentationData,
                        content: .info(title: nil, text: strings.exportDone, timeout: 1_000_000.0, customUndoText: strings.exportTapToView),
                        elevatedLayout: false,
                        animateInAsReplacement: true,
                        action: { [weak navigationController] action in
                            guard action == .info || action == .undo else {
                                return false
                            }
                            if let navigationController {
                                navigationController.pushViewController(TelepathExportedChatViewController(context: context, entry: outcome.entry))
                                return true
                            }
                            return false
                        }
                    ), in: .window(.root))
                }
            }
        )
        exportStarted?()
    })
    controller.present(sheet, in: .window(.root), with: ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
}
