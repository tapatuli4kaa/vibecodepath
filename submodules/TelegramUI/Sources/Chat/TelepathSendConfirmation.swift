import Foundation
import AppBundle
import UIKit
import Display
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import ContextUI
import StickerPeekUI

// Telepath: "confirm before sending" stickers, GIFs, voice and round messages (settings ▸ stickers, emoji & keyboard).
// The question is asked before anything is sent, so Cancel leaves the draft as it was.
extension ChatControllerImpl {
    /// Asks before `completion` sends, when `enabled`; otherwise sends at once.
    func telepathConfirmMediaSending(enabled: Bool, text: String, completion: @escaping () -> Void) {
        guard enabled else {
            completion()
            return
        }
        guard self.telepathSendConfirmation == nil else {
            return
        }
        let strings = TelepathStrings(self.presentationData.strings)
        let alert = textAlertController(context: self.context, title: strings.stickersConfirmTitle, text: text, actions: [
            TextAlertAction(type: .genericAction, title: self.presentationData.strings.Common_Cancel, action: { [weak self] in
                self?.telepathSendConfirmation = nil
            }),
            TextAlertAction(type: .defaultAction, title: strings.stickersConfirmSend, action: { [weak self] in
                guard let self else {
                    return
                }
                self.telepathSendConfirmation = nil
                completion()
            })
        ])
        self.telepathSendConfirmation = alert
        self.present(alert, in: .window(.root))
    }

    /// The confirmation, then the paid message alert.
    func telepathPresentMediaSendAlertIfNeeded(enabled: Bool, text: String, completion: @escaping (Bool) -> Void) {
        self.telepathConfirmMediaSending(enabled: enabled, text: text) { [weak self] in
            self?.presentPaidMessageAlertIfNeeded(completion: completion)
        }
    }

    /// The sticker confirmation, then the paid message alert. `resend` sends the sticker again without sound or
    /// scheduled.
    func telepathPresentStickerSendAlertIfNeeded(file: TelegramMediaFile?, resend: ((Bool, Bool) -> Void)? = nil, completion: @escaping (Bool) -> Void) {
        guard TelepathFlags.confirmBeforeSendingStickers && !self.telepathSkipStickerConfirmationOnce else {
            self.presentPaidMessageAlertIfNeeded(completion: completion)
            return
        }
        self.telepathConfirmStickerSending(file: file, resend: resend) { [weak self] in
            self?.presentPaidMessageAlertIfNeeded(completion: completion)
        }
    }

    /// A sticker is shown as the pack preview shows it on a long press, with that preview's send actions as its menu;
    /// tapping outside cancels.
    func telepathConfirmStickerSending(file: TelegramMediaFile?, resend: ((_ silent: Bool, _ schedule: Bool) -> Void)? = nil, completion: @escaping () -> Void) {
        guard let file, file.isSticker || file.isAnimatedSticker || file.isVideoSticker else {
            self.telepathConfirmMediaSending(enabled: true, text: TelepathStrings(self.presentationData.strings).stickersConfirmSticker, completion: completion)
            return
        }
        guard self.telepathSendConfirmation == nil else {
            return
        }
        let presentationData = self.presentationData
        let sendItem: ContextMenuItem = .action(ContextMenuActionItem(text: presentationData.strings.StickerPack_Send, icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Resend"), color: theme.contextMenu.primaryColor)
        }, action: { _, f in
            f(.default)
            completion()
        }))
        var menu: [ContextMenuItem] = [sendItem]
        if let resend, case let .peer(peerId) = self.chatLocation, peerId != self.context.account.peerId, peerId.namespace != Namespaces.Peer.SecretChat, self.presentationInterfaceState.subject != .scheduledMessages {
            menu.append(.action(ContextMenuActionItem(text: presentationData.strings.Conversation_SendMessage_SendSilently, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: "Chat/Input/Menu/SilentIcon"), color: theme.contextMenu.primaryColor)
            }, action: { _, f in
                f(.default)
                resend(true, false)
            })))
            if self.presentationInterfaceState.sendPaidMessageStars == nil {
                menu.append(.action(ContextMenuActionItem(text: presentationData.strings.Conversation_SendMessage_ScheduleMessage, icon: { theme in
                    return generateTintedImage(image: UIImage(bundleImageName: "Chat/Input/Menu/ScheduleIcon"), color: theme.contextMenu.primaryColor)
                }, action: { _, f in
                    f(.default)
                    resend(false, true)
                })))
            }
        }
        let peekController = makePeekController(
            presentationData: presentationData,
            content: StickerPreviewPeekContent(
                context: self.context,
                theme: presentationData.theme,
                strings: presentationData.strings,
                item: .pack(file),
                isCreating: false,
                menu: menu,
                openPremiumIntro: {}
            ),
            sourceView: {
                return nil
            },
            activateImmediately: true
        )
        self.telepathSendConfirmation = peekController
        self.view.window?.endEditing(true)
        self.presentInGlobalOverlay(peekController)
    }
}
