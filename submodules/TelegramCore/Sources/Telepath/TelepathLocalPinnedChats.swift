import Foundation
import Postbox
import SwiftSignalKit

// Telepath: chats pinned beyond the server's pinned-dialogs limit (`pinned_dialogs_count_max`,
// `pinned_infolder_count_max`, higher with Premium); on while
// `TelepathFlags.unlimitedPinnedChats` is.
//
// A local pin is an ordinary entry of Postbox's pinned list, so the chat list, Unpin and drag
// reordering treat it like any other pin. This list records which entries the server does not
// know about. The pinned-chats sync takes them out before it talks to the server
// (`serverItemIds`) and puts them back in their old positions afterwards (`merging`), so the server
// only ever sees the pins it allows and a server update never wipes the local ones.
//
// Each list is kept in the account's own Postbox, so logging out deletes it along with the
// account. Local pins do not survive a re-login, which is accepted.
//
// Chat folders do not use this list: a folder's local pin is a pinned peer that is not a member of
// the folder (`ChatListFilterIncludePeers.addLocalPinnedPeer`).
enum TelepathLocalPinnedChats {
    private static func collectionId(groupId: PeerGroupId) -> Int32? {
        switch groupId {
        case .root:
            return Namespaces.OrderedItemList.TelepathLocalPinnedChats
        case Namespaces.PeerGroup.archive:
            return Namespaces.OrderedItemList.TelepathLocalPinnedArchivedChats
        default:
            return nil
        }
    }

    static func peerIds(transaction: Transaction, groupId: PeerGroupId) -> Set<PeerId> {
        guard let collectionId = self.collectionId(groupId: groupId) else {
            return Set()
        }
        return Set(transaction.getOrderedListItemIds(collectionId: collectionId).map { RecentPeerItemId($0).peerId })
    }

    static func isLocal(transaction: Transaction, groupId: PeerGroupId, itemId: PinnedItemId) -> Bool {
        switch itemId {
        case let .peer(peerId):
            return self.peerIds(transaction: transaction, groupId: groupId).contains(peerId)
        }
    }

    static func setPeerIds(transaction: Transaction, groupId: PeerGroupId, peerIds: [PeerId]) {
        guard let collectionId = self.collectionId(groupId: groupId) else {
            return
        }
        let current = transaction.getOrderedListItemIds(collectionId: collectionId).map { RecentPeerItemId($0).peerId }
        if current == peerIds {
            return
        }
        var items: [OrderedItemListEntry] = []
        for peerId in peerIds {
            // The entry only marks the pin as local. RecentPeerItem is reused as an existing Codable
            // payload (as an inline bots list does) and its rating means nothing here.
            if let entry = CodableEntry(RecentPeerItem(rating: 0.0)) {
                items.append(OrderedItemListEntry(id: RecentPeerItemId(peerId).rawValue, contents: entry))
            }
        }
        transaction.replaceOrderedItemListItems(collectionId: collectionId, items: items)
    }

    static func add(transaction: Transaction, groupId: PeerGroupId, peerId: PeerId) {
        guard let collectionId = self.collectionId(groupId: groupId) else {
            return
        }
        var current = transaction.getOrderedListItemIds(collectionId: collectionId).map { RecentPeerItemId($0).peerId }
        if !current.contains(peerId) {
            current.insert(peerId, at: 0)
            self.setPeerIds(transaction: transaction, groupId: groupId, peerIds: current)
        }
    }

    static func remove(transaction: Transaction, groupId: PeerGroupId, peerId: PeerId) {
        guard let collectionId = self.collectionId(groupId: groupId) else {
            return
        }
        let current = transaction.getOrderedListItemIds(collectionId: collectionId).map { RecentPeerItemId($0).peerId }
        if current.contains(peerId) {
            self.setPeerIds(transaction: transaction, groupId: groupId, peerIds: current.filter { $0 != peerId })
        }
    }

    /// `itemIds` without the local pins: the pinned list as the server knows it.
    static func serverItemIds(transaction: Transaction, groupId: PeerGroupId, itemIds: [PinnedItemId]) -> [PinnedItemId] {
        let localPeerIds = self.peerIds(transaction: transaction, groupId: groupId)
        if localPeerIds.isEmpty {
            return itemIds
        }
        return itemIds.filter { itemId in
            switch itemId {
            case let .peer(peerId):
                return !localPeerIds.contains(peerId)
            }
        }
    }

    /// The pinned list to store when the server reports `serverItemIds`: the local pins of the
    /// current Postbox list go back in at the positions they had there. A local pin that the server
    /// now reports itself (pinned on another device, or moved to the server by `promote`) stops
    /// being local, and the list of local pins drops the ones no longer pinned.
    /// `currentItemIds`: the list the local pins' positions are read from, when the writer read it before it changed
    /// the chat list (the account reset); nil reads the stored list.
    static func merging(transaction: Transaction, groupId: PeerGroupId, serverItemIds: [PinnedItemId], currentItemIds: [PinnedItemId]? = nil) -> [PinnedItemId] {
        let localPeerIds = self.peerIds(transaction: transaction, groupId: groupId)
        if localPeerIds.isEmpty {
            return serverItemIds
        }
        let currentItemIds = currentItemIds ?? transaction.getPinnedItemIds(groupId: groupId)
        let serverSet = Set(serverItemIds)

        var result = serverItemIds
        var survivingLocalPeerIds: [PeerId] = []
        for (index, itemId) in currentItemIds.enumerated() {
            guard case let .peer(peerId) = itemId, localPeerIds.contains(peerId), !serverSet.contains(itemId) else {
                continue
            }
            result.insert(itemId, at: min(index, result.count))
            survivingLocalPeerIds.append(peerId)
        }
        self.setPeerIds(transaction: transaction, groupId: groupId, peerIds: survivingLocalPeerIds)
        return result
    }

    /// Called after a server pin of the same kind is removed: moves the topmost local pin to the
    /// server, so local pins become server pins again as room frees up and are then kept across
    /// re-logins. The caller schedules the sync that uploads it.
    static func promote(transaction: Transaction, groupId: PeerGroupId, itemIds: [PinnedItemId], isSecretChat: Bool) {
        let localPeerIds = self.peerIds(transaction: transaction, groupId: groupId)
        if localPeerIds.isEmpty {
            return
        }
        for itemId in itemIds {
            if case let .peer(peerId) = itemId, localPeerIds.contains(peerId), (peerId.namespace == Namespaces.Peer.SecretChat) == isSecretChat {
                self.remove(transaction: transaction, groupId: groupId, peerId: peerId)
                return
            }
        }
    }
}
