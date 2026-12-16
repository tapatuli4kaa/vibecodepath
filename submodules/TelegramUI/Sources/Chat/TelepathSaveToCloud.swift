import Foundation
import SwiftSignalKit
import Display
import TelegramCore
import TelegramPresentationData
import AccountContext
import UndoUI

// Telepath: the message menu's "save to cloud": the messages are forwarded to Saved Messages at once, without the
// forward screen.
extension ChatControllerImpl {
    func telepathSaveMessagesToCloud(messageIds: [EngineMessage.Id]) {
        let _ = (self.context.engine.data.get(EngineDataMap(
            messageIds.map(TelegramEngine.EngineData.Item.Messages.Message.init)
        ))
        |> deliverOnMainQueue).startStandalone(next: { [weak self] messages in
            guard let self else {
                return
            }
            let sortedMessages = messages.values.compactMap { $0?._asMessage() }.sorted { lhs, rhs in
                return lhs.id < rhs.id
            }
            guard !sortedMessages.isEmpty else {
                return
            }

            Queue.mainQueue().after(0.88) { [weak self] in
                self?.chatDisplayNode.hapticFeedback.success()
            }

            let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
            self.present(UndoOverlayController(
                presentationData: presentationData,
                content: .forward(
                    savedMessages: true,
                    text: sortedMessages.count == 1 ? presentationData.strings.Conversation_ForwardTooltip_SavedMessages_One : presentationData.strings.Conversation_ForwardTooltip_SavedMessages_Many
                ),
                elevatedLayout: false,
                position: .top,
                animateInAsReplacement: true,
                action: { [weak self] value in
                    guard case .info = value, let self else {
                        return false
                    }
                    let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: self.context.account.peerId))
                    |> deliverOnMainQueue).startStandalone(next: { [weak self] peer in
                        guard let self, let peer, let navigationController = self.effectiveNavigationController else {
                            return
                        }
                        self.context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: self.context, chatLocation: .peer(peer), keepStack: .always, purposefulAction: {}, peekData: nil, forceOpenChat: true))
                    })
                    return true
                }
            ), in: .current)

            let outgoingMessages = sortedMessages.map { message -> EnqueueMessage in
                return .forward(source: message.id, threadId: nil, grouping: .auto, attributes: [], correlationId: nil)
            }
            let _ = enqueueMessages(account: self.context.account, peerId: self.context.account.peerId, messages: outgoingMessages).startStandalone()
        })
    }
}
