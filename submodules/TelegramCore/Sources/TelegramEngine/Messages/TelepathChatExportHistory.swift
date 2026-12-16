import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi
import MtProtoKit

// telepath: chat export (telepath ▸ messages ▸ chat export). reads a chat's real history page by page for the export;
// nothing is stored.

/// a forum topic as the chat export names it: enough to list it and draw its icon.
public struct TelepathChatExportTopic: Equatable {
    public let id: Int64
    public let title: String
    public let iconColor: Int32
    public let iconFileId: Int64?
    public let isClosed: Bool
    public let isPinned: Bool

    public init(id: Int64, title: String, iconColor: Int32, iconFileId: Int64?, isClosed: Bool, isPinned: Bool) {
        self.id = id
        self.title = title
        self.iconColor = iconColor
        self.iconFileId = iconFileId
        self.isClosed = isClosed
        self.isPinned = isPinned
    }
}

/// one page of a chat's real history, newest first.
public struct TelepathChatExportHistoryPage {
    public let messages: [EngineRawMessage]
    /// the topics the answer named (forums only).
    public let topics: [Int64: TelepathChatExportTopic]

    public init(messages: [EngineRawMessage], topics: [Int64: TelepathChatExportTopic]) {
        self.messages = messages
        self.topics = topics
    }
}

private func telepathChatExportTopic(_ topic: Api.ForumTopic) -> TelepathChatExportTopic? {
    switch topic {
    case let .forumTopic(data):
        return TelepathChatExportTopic(
            id: Int64(data.id),
            title: data.title,
            iconColor: data.iconColor,
            iconFileId: data.iconEmojiId == 0 ? nil : data.iconEmojiId,
            isClosed: (data.flags & (1 << 2)) != 0,
            isPinned: (data.flags & (1 << 3)) != 0
        )
    case .forumTopicDeleted:
        return nil
    }
}

/// reads a chat's history the way the chat itself does (`messages.getHistory`, a topic's
/// `messages.getReplies`, a saved/direct-messages thread's `messages.getSavedHistory`), so service
/// messages are included. `messages.search` — what the export used before — leaves them out.
///
/// returns the messages older than `offsetId` (or, for the first page, sent before `offsetDate` when
/// it is non-zero). nil means the request failed. nothing is stored in postbox.
func _internal_telepathChatExportHistoryPage(
    account: Account,
    peerId: PeerId,
    threadId: Int64?,
    offsetId: Int32,
    offsetDate: Int32,
    limit: Int32
) -> Signal<TelepathChatExportHistoryPage?, NoError> {
    let accountPeerId = account.peerId
    return account.postbox.transaction { transaction -> (Peer, Peer?)? in
        guard let peer = transaction.getPeer(peerId) else {
            return nil
        }
        var subPeer: Peer?
        if let threadId, peerId == accountPeerId || peer.isMonoForum {
            subPeer = transaction.getPeer(PeerId(threadId))
        }
        return (peer, subPeer)
    }
    |> mapToSignal { values -> Signal<TelepathChatExportHistoryPage?, NoError> in
        guard let (peer, subPeer) = values, let inputPeer = apiInputPeer(peer) else {
            return .single(nil)
        }
        let request: Signal<Api.messages.Messages, MTRpcError>
        if threadId != nil, peerId == accountPeerId || peer.isMonoForum {
            guard let subPeer, let inputSubPeer = apiInputPeer(subPeer) else {
                return .single(nil)
            }
            var flags: Int32 = 0
            var parentPeer: Api.InputPeer?
            if peerId != accountPeerId {
                flags |= 1 << 0
                parentPeer = inputPeer
            }
            request = account.network.request(Api.functions.messages.getSavedHistory(flags: flags, parentPeer: parentPeer, peer: inputSubPeer, offsetId: offsetId, offsetDate: offsetDate, addOffset: 0, limit: limit, maxId: 0, minId: 0, hash: 0))
        } else if let threadId {
            request = account.network.request(Api.functions.messages.getReplies(peer: inputPeer, msgId: Int32(clamping: threadId), offsetId: offsetId, offsetDate: offsetDate, addOffset: 0, limit: limit, maxId: 0, minId: 0, hash: 0))
        } else {
            request = account.network.request(Api.functions.messages.getHistory(peer: inputPeer, offsetId: offsetId, offsetDate: offsetDate, addOffset: 0, limit: limit, maxId: 0, minId: 0, hash: 0))
        }
        return request
        |> map(Optional.init)
        |> `catch` { _ -> Signal<Api.messages.Messages?, NoError> in
            return .single(nil)
        }
        |> mapToSignal { result -> Signal<TelepathChatExportHistoryPage?, NoError> in
            guard let result else {
                return .single(nil)
            }
            let apiMessages: [Api.Message]
            let apiTopics: [Api.ForumTopic]
            let apiChats: [Api.Chat]
            let apiUsers: [Api.User]
            switch result {
            case let .channelMessages(data):
                apiMessages = data.messages
                apiTopics = data.topics
                apiChats = data.chats
                apiUsers = data.users
            case let .messages(data):
                apiMessages = data.messages
                apiTopics = data.topics
                apiChats = data.chats
                apiUsers = data.users
            case let .messagesSlice(data):
                apiMessages = data.messages
                apiTopics = data.topics
                apiChats = data.chats
                apiUsers = data.users
            case .messagesNotModified:
                apiMessages = []
                apiTopics = []
                apiChats = []
                apiUsers = []
            }
            return account.postbox.transaction { transaction -> TelepathChatExportHistoryPage? in
                var peers: [PeerId: Peer] = [:]
                if let accountPeer = transaction.getPeer(accountPeerId) {
                    peers[accountPeer.id] = accountPeer
                }
                peers[peer.id] = peer
                if let subPeer {
                    peers[subPeer.id] = subPeer
                }
                for user in apiUsers {
                    if let user = TelegramUser.merge(transaction.getPeer(user.peerId) as? TelegramUser, rhs: user) {
                        peers[user.id] = user
                    }
                }
                for chat in apiChats {
                    if let groupOrChannel = parseTelegramGroupOrChannel(chat: chat) {
                        peers[groupOrChannel.id] = groupOrChannel
                    }
                }
                var topics: [Int64: TelepathChatExportTopic] = [:]
                for apiTopic in apiTopics {
                    if let topic = telepathChatExportTopic(apiTopic) {
                        topics[topic.id] = topic
                    }
                }
                let peerIsForum = peer.isForumOrMonoForum
                var messages: [Message] = []
                for apiMessage in apiMessages {
                    guard let storeMessage = StoreMessage(apiMessage: apiMessage, accountPeerId: accountPeerId, peerIsForum: peerIsForum) else {
                        continue
                    }
                    // media and forward sources can name peers the answer left out; take them from storage.
                    for media in storeMessage.media {
                        for mediaPeerId in media.peerIds where peers[mediaPeerId] == nil {
                            if let value = transaction.getPeer(mediaPeerId) {
                                peers[mediaPeerId] = value
                            }
                        }
                    }
                    for candidate in [storeMessage.authorId, storeMessage.forwardInfo?.authorId, storeMessage.forwardInfo?.sourceId].compactMap({ $0 }) where peers[candidate] == nil {
                        if let value = transaction.getPeer(candidate) {
                            peers[candidate] = value
                        }
                    }
                    var associatedThreadInfo: Message.AssociatedThreadInfo?
                    if let messageThreadId = storeMessage.threadId, peer.isForum {
                        if let topic = topics[messageThreadId] {
                            associatedThreadInfo = Message.AssociatedThreadInfo(title: topic.title, icon: topic.iconFileId, iconColor: topic.iconColor, isClosed: topic.isClosed)
                        } else if let threadInfo = transaction.getMessageHistoryThreadInfo(peerId: peerId, threadId: messageThreadId) {
                            associatedThreadInfo = account.postbox.seedConfiguration.decodeMessageThreadInfo(threadInfo.data)
                        }
                    }
                    if let message = locallyRenderedMessage(message: storeMessage, peers: peers, associatedThreadInfo: associatedThreadInfo) {
                        messages.append(message)
                    }
                }
                messages.sort(by: { $0.index > $1.index })
                return TelepathChatExportHistoryPage(messages: messages, topics: topics)
            }
        }
    }
}

/// every topic of a forum, in the server's order (pinned first, then by last activity). nil when the
/// list could not be loaded.
func _internal_telepathChatExportForumTopics(account: Account, peerId: PeerId) -> Signal<[TelepathChatExportTopic]?, NoError> {
    return account.postbox.transaction { transaction -> Api.InputPeer? in
        return transaction.getPeer(peerId).flatMap(apiInputPeer)
    }
    |> mapToSignal { inputPeer -> Signal<[TelepathChatExportTopic]?, NoError> in
        guard let inputPeer else {
            return .single(nil)
        }
        let pageLimit: Int32 = 100
        func loadPage(offsetDate: Int32, offsetId: Int32, offsetTopic: Int32, collected: [TelepathChatExportTopic]) -> Signal<[TelepathChatExportTopic]?, NoError> {
            return account.network.request(Api.functions.messages.getForumTopics(flags: 0, peer: inputPeer, q: nil, iconEmojiId: nil, closed: nil, offsetDate: offsetDate, offsetId: offsetId, offsetTopic: offsetTopic, limit: pageLimit))
            |> map(Optional.init)
            |> `catch` { _ -> Signal<Api.messages.ForumTopics?, NoError> in
                return .single(nil)
            }
            |> mapToSignal { result -> Signal<[TelepathChatExportTopic]?, NoError> in
                guard let result else {
                    return .single(collected.isEmpty ? nil : collected)
                }
                switch result {
                case let .forumTopics(data):
                    var collected = collected
                    var knownIds = Set(collected.map(\.id))
                    var lastTopic: (id: Int32, topMessage: Int32)?
                    for apiTopic in data.topics {
                        if case let .forumTopic(topicData) = apiTopic {
                            lastTopic = (topicData.id, topicData.topMessage)
                        }
                        if let topic = telepathChatExportTopic(apiTopic), knownIds.insert(topic.id).inserted {
                            collected.append(topic)
                        }
                    }
                    var lastDate: Int32 = 0
                    if let lastTopic {
                        for message in data.messages {
                            if let storeMessage = StoreMessage(apiMessage: message, accountPeerId: account.peerId, peerIsForum: true), case let .Id(id) = storeMessage.id, id.id == lastTopic.topMessage {
                                lastDate = storeMessage.timestamp
                                break
                            }
                        }
                    }
                    if let lastTopic, data.topics.count >= Int(pageLimit), Int32(collected.count) < data.count {
                        return loadPage(offsetDate: lastDate, offsetId: lastTopic.topMessage, offsetTopic: lastTopic.id, collected: collected)
                    }
                    return .single(collected)
                }
            }
        }
        return loadPage(offsetDate: 0, offsetId: 0, offsetTopic: 0, collected: [])
    }
}

public extension TelegramEngine.Messages {
    func telepathChatExportHistoryPage(peerId: EnginePeer.Id, threadId: Int64?, offsetId: Int32, offsetDate: Int32, limit: Int32 = 100) -> Signal<TelepathChatExportHistoryPage?, NoError> {
        return _internal_telepathChatExportHistoryPage(account: self.account, peerId: peerId, threadId: threadId, offsetId: offsetId, offsetDate: offsetDate, limit: limit)
    }

    func telepathChatExportForumTopics(peerId: EnginePeer.Id) -> Signal<[TelepathChatExportTopic]?, NoError> {
        return _internal_telepathChatExportForumTopics(account: self.account, peerId: peerId)
    }
}
