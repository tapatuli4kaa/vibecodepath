import Foundation
import Postbox
import SwiftSignalKit

// Telepath: the message menu's "select from user".
public extension TelegramEngine.Messages {
    /// The ids of every stored cloud message of `authorId` in the chat (in one thread when `threadId` is set), newest
    /// first, without service messages.
    func telepathMessageIdsFromAuthor(peerId: EnginePeer.Id, authorId: EnginePeer.Id, threadId: Int64?) -> Signal<[EngineMessage.Id], NoError> {
        return self.account.postbox.transaction { transaction -> [EngineMessage.Id] in
            var messages: [Message] = []
            transaction.withAllMessages(peerId: peerId, namespace: Namespaces.Message.Cloud, { message in
                if message.author?.id == authorId && (threadId == nil || message.threadId == threadId) && !message.media.contains(where: { $0 is TelegramMediaAction }) {
                    messages.append(message)
                }
                return true
            })
            messages.sort(by: { $0.index > $1.index })
            return messages.map(\.id)
        }
    }
}
