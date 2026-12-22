import Foundation
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import PresentationDataUtils

// telepath: "don't charge" in a chat with somebody who pays to write. a refusal of the server's is shown, not hidden.
extension ChatControllerImpl {
    func telepathRemoveMessageFee(scopePeerId: EnginePeer.Id, peerId: EnginePeer.Id, refund: Bool) {
        let _ = (self.context.engine.peers.addNoPaidMessagesException(scopePeerId: scopePeerId, peerId: peerId, refundCharged: refund)
        |> deliverOnMainQueue).startStandalone(next: { [weak self] success in
            guard let self, !success else {
                return
            }
            let strings = TelepathStrings(self.presentationData.strings)
            self.present(textAlertController(context: self.context, title: nil, text: refund ? strings.messageFeeRefundFailed : strings.messageFeeRemoveFailed, actions: [
                TextAlertAction(type: .defaultAction, title: self.presentationData.strings.Common_OK, action: {})
            ]), in: .window(.root))
        })
    }
}
