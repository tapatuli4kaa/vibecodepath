import Foundation
import Postbox
import SwiftSignalKit

public enum TogglePeerChatPinnedLocation {
    case group(PeerGroupId)
    case filter(Int32)
}

public enum TogglePeerChatPinnedResult {
    case done
    case limitExceeded(count: Int, limit: Int)
}

func _internal_toggleItemPinned(postbox: Postbox, accountPeerId: PeerId, location: TogglePeerChatPinnedLocation, itemId: PinnedItemId) -> Signal<TogglePeerChatPinnedResult, NoError> {
    return postbox.transaction { transaction -> TogglePeerChatPinnedResult in
        let isPremium = transaction.getPeer(accountPeerId)?.isPremium ?? false
        
        let appConfiguration = transaction.getPreferencesEntry(key: PreferencesKeys.appConfiguration)?.get(AppConfiguration.self) ?? .defaultValue
        let userLimitsConfiguration = UserLimitsConfiguration(appConfiguration: appConfiguration, isPremium: isPremium)
        
        switch location {
        case let .group(groupId):
            var itemIds = transaction.getPinnedItemIds(groupId: groupId)
            if itemIds.firstIndex(of: itemId) == nil {
                switch itemId {
                case let .peer(peerId):
                    if let community = transaction.getPeer(peerId) as? TelegramCommunity, community.collapsedInDialogs != true {
                        return .done
                    }
                }
            }
            // Telepath: local pins (past the server limit) do not count against it.
            let serverItemIds = TelepathLocalPinnedChats.serverItemIds(transaction: transaction, groupId: groupId, itemIds: itemIds)
            let sameKind = serverItemIds.filter { item in
                switch itemId {
                    case let .peer(lhsPeerId):
                        if case let .peer(rhsPeerId) = item {
                            return (lhsPeerId.namespace == Namespaces.Peer.SecretChat) == (rhsPeerId.namespace == Namespaces.Peer.SecretChat) && lhsPeerId != rhsPeerId
                        } else {
                            return false
                        }
                }
                
            }
            
            let additionalCount: Int
            if let _ = itemIds.firstIndex(of: itemId) {
                additionalCount = -1
            } else {
                additionalCount = 1
            }
            
            let limitCount: Int
            if case .root = groupId {
                limitCount = Int(userLimitsConfiguration.maxPinnedChatCount)
            } else {
                limitCount = Int(userLimitsConfiguration.maxArchivedPinnedChatCount)
            }
            
            let count = sameKind.count + additionalCount
            if count > limitCount, itemIds.firstIndex(of: itemId) == nil {
                guard TelepathFlags.unlimitedPinnedChats, case let .peer(peerId) = itemId else {
                    return .limitExceeded(count: sameKind.count, limit: limitCount)
                }
                // Telepath: past the server limit the chat is pinned on this device only. The
                // server's own pinned list does not change, so there is nothing to sync.
                itemIds.insert(itemId, at: 0)
                TelepathLocalPinnedChats.add(transaction: transaction, groupId: groupId, peerId: peerId)
                transaction.setPinnedItemIds(groupId: groupId, itemIds: itemIds)
                return .done
            } else {
                if let index = itemIds.firstIndex(of: itemId) {
                    itemIds.remove(at: index)
                    if case let .peer(peerId) = itemId, TelepathLocalPinnedChats.isLocal(transaction: transaction, groupId: groupId, itemId: itemId) {
                        // Telepath: unpinning a local pin is invisible to the server.
                        TelepathLocalPinnedChats.remove(transaction: transaction, groupId: groupId, peerId: peerId)
                        transaction.setPinnedItemIds(groupId: groupId, itemIds: itemIds)
                        return .done
                    }
                    // Telepath: the sync operation snapshots the server-visible list, so it is recorded
                    // before a local pin is promoted into the room this unpin frees.
                    addSynchronizePinnedChatsOperation(transaction: transaction, groupId: groupId)
                    // `sameKind` is now exactly the server's remaining pins of this kind.
                    if case let .peer(peerId) = itemId, sameKind.count < limitCount {
                        TelepathLocalPinnedChats.promote(transaction: transaction, groupId: groupId, itemIds: itemIds, isSecretChat: peerId.namespace == Namespaces.Peer.SecretChat)
                    }
                } else {
                    itemIds.insert(itemId, at: 0)
                    addSynchronizePinnedChatsOperation(transaction: transaction, groupId: groupId)
                    if case let .peer(peerId) = itemId {
                        // Telepath: a local pin lost with its chat-list entry (a deleted chat) can leave a
                        // stale mark that would keep this server pin out of the sync.
                        TelepathLocalPinnedChats.remove(transaction: transaction, groupId: groupId, peerId: peerId)
                    }
                }
                transaction.setPinnedItemIds(groupId: groupId, itemIds: itemIds)
                return .done
            }
        case let .filter(filterId):
            var result: TogglePeerChatPinnedResult = .done
            _internal_updateChatListFiltersInteractively(transaction: transaction, { filters in
                var filters = filters
                if let index = filters.firstIndex(where: { $0.id == filterId }), case let .filter(id, title, emoticon, data) = filters[index] {
                    switch itemId {
                    case let .peer(peerId):
                        var updatedData = data
                        if updatedData.includePeers.pinnedPeers.contains(peerId) {
                            updatedData.includePeers.removePinnedPeer(peerId)
                        } else {
                            let _ = updatedData.includePeers.addPinnedPeer(peerId)
                            if updatedData.includePeers.peers.count > userLimitsConfiguration.maxFolderChatsCount {
                                let exceededCount = updatedData.includePeers.peers.count
                                updatedData = data
                                if TelepathFlags.unlimitedPinnedChats {
                                    // Telepath: the folder is full, so the chat is pinned in it on
                                    // this device only, without becoming one of its server-side members.
                                    updatedData.includePeers.addLocalPinnedPeer(peerId)
                                } else {
                                    result = .limitExceeded(count: exceededCount, limit: Int(userLimitsConfiguration.maxFolderChatsCount))
                                }
                            }
                        }
                        filters[index] = .filter(id: id, title: title, emoticon: emoticon, data: updatedData)
                    }
                }
                return filters
            })
            return result
        }
    }
}

func _internal_getPinnedItemIds(transaction: Transaction, location: TogglePeerChatPinnedLocation) -> [PinnedItemId] {
    switch location {
    case let .group(groupId):
        return transaction.getPinnedItemIds(groupId: groupId)
    case let .filter(filterId):
        var itemIds: [PinnedItemId] = []
        let _ = _internal_updateChatListFiltersInteractively(transaction: transaction, { filters in
            if let index = filters.firstIndex(where: { $0.id == filterId }), case let .filter(_, _, _, data) = filters[index] {
                itemIds = data.includePeers.pinnedPeers.map { peerId in
                    return .peer(peerId)
                }
            }
            return filters
        })
        return itemIds
    }
}

func _internal_reorderPinnedItemIds(transaction: Transaction, location: TogglePeerChatPinnedLocation, itemIds: [PinnedItemId]) -> Bool {
    switch location {
    case let .group(groupId):
        let currentItemIds = transaction.getPinnedItemIds(groupId: groupId)
        if currentItemIds != itemIds {
            // Telepath: only a change in the order of the server's pins needs syncing; moving a
            // local pin does not.
            let serverOrderChanged = TelepathLocalPinnedChats.serverItemIds(transaction: transaction, groupId: groupId, itemIds: currentItemIds) != TelepathLocalPinnedChats.serverItemIds(transaction: transaction, groupId: groupId, itemIds: itemIds)
            transaction.setPinnedItemIds(groupId: groupId, itemIds: itemIds)
            if serverOrderChanged {
                addSynchronizePinnedChatsOperation(transaction: transaction, groupId: groupId)
            }
            return true
        } else {
            return false
        }
    case let .filter(filterId):
        var result: Bool = false
        _internal_updateChatListFiltersInteractively(transaction: transaction, { filters in
            var filters = filters
            if let index = filters.firstIndex(where: { $0.id == filterId }), case let .filter(id, title, emoticon, data) = filters[index] {
                let peerIds: [PeerId] = itemIds.map { itemId -> PeerId in
                    switch itemId {
                    case let .peer(peerId):
                        return peerId
                    }
                }
                
                var updatedData = data
                if updatedData.includePeers.pinnedPeers != peerIds {
                    updatedData.includePeers.reorderPinnedPeers(peerIds)
                    filters[index] = .filter(id: id, title: title, emoticon: emoticon, data: updatedData)
                    result = true
                }
            }
            return filters
        })
        return result
    }
}
