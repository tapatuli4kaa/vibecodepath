import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import ReactionSelectionNode

public enum AllowedReactions {
    case set(Set<MessageReaction.Reaction>)
    case all
}

public func peerMessageAllowedReactions(context: AccountContext, message: EngineRawMessage, ignoreDefault: Bool = false) -> Signal<(allowedReactions: AllowedReactions?, areStarsEnabled: Bool), NoError> {
    if message.id.peerId == context.account.peerId {
        return .single((.all, false))
    }
    
//    if message.containsSecretMedia {
//        return .single((AllowedReactions.set(Set()), false))
//    }
    
    return combineLatest(
        context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.Peer(id: message.id.peerId),
            TelegramEngine.EngineData.Item.Peer.ReactionSettings(id: message.id.peerId)
        ),
        context.engine.stickers.availableReactions() |> take(1)
    )
    |> map { data, availableReactions -> (allowedReactions: AllowedReactions?, areStarsEnabled: Bool) in
        let (peer, reactionSettings) = data
        
        let maxReactionCount: Int
        if let value = reactionSettings.knownValue?.maxReactionCount {
            maxReactionCount = Int(value)
        } else {
            maxReactionCount = 11
        }
        
        var areStarsEnabled: Bool = false
        if let value = reactionSettings.knownValue?.starsAllowed {
            areStarsEnabled = value
        }
        
        if let peer, !canSendReactionsToPeer(peer, ignoreDefault: ignoreDefault) {
            return (nil, areStarsEnabled)
        }

        if let effectiveReactions = message.effectiveReactions(isTags: message.areReactionsTags(accountPeerId: context.account.peerId)), effectiveReactions.count >= maxReactionCount {
            return (.set(Set(effectiveReactions.map(\.value))), areStarsEnabled)
        }
        
        switch reactionSettings {
        case .unknown:
            if case let .channel(channel) = peer, case .broadcast = channel.info {
                if let availableReactions = availableReactions {
                    return (.set(Set(availableReactions.reactions.map(\.value))), areStarsEnabled)
                } else {
                    return (.set(Set()), areStarsEnabled)
                }
            }
            return (.all, areStarsEnabled)
        case let .known(value):
            switch value.allowedReactions {
            case .all:
                if case let .channel(channel) = peer, case .broadcast = channel.info {
                    if let availableReactions = availableReactions {
                        return (.set(Set(availableReactions.reactions.map(\.value))), areStarsEnabled)
                    } else {
                        return (.set(Set()), areStarsEnabled)
                    }
                }
                return (.all, areStarsEnabled)
            case let .limited(reactions):
                return (.set(Set(reactions)), areStarsEnabled)
            case .empty:
                return (.set(Set()), areStarsEnabled)
            }
        }
    }
}

public func tagMessageReactions(context: AccountContext, subPeerId: EnginePeer.Id?) -> Signal<[ReactionItem], NoError> {
    let topTags: Signal<([MessageReaction.Reaction], [Int64: TelegramMediaFile]), NoError> = context.engine.data.get(TelegramEngine.EngineData.Item.Messages.SavedMessageTagStats(peerId: context.account.peerId, threadId: subPeerId?.toInt64()))
    |> mapToSignal { tagStats -> Signal<([MessageReaction.Reaction], [Int64: TelegramMediaFile]), NoError> in
        let reactions = tagStats.sorted(by: { lhs, rhs in
            if lhs.value != rhs.value {
                return lhs.value > rhs.value
            }
            return lhs.key < rhs.key
        }).filter({ $0.value > 0 }).map(\.key)
        
        var customFileIds: [Int64] = []
        for reaction in reactions {
            if case let .custom(fileId) = reaction {
                if !customFileIds.contains(fileId) {
                    customFileIds.append(fileId)
                }
            }
        }
        
        return context.engine.stickers.resolveInlineStickersLocal(fileIds: customFileIds)
        |> map { files -> ([MessageReaction.Reaction], [Int64: TelegramMediaFile]) in
            return (reactions, files)
        }
    }
    
    return combineLatest(
        context.engine.stickers.availableReactions(),
        context.engine.data.subscribe(TelegramEngine.EngineData.Item.OrderedLists.ListItems(collectionId: Namespaces.OrderedItemList.CloudDefaultTagReactions)),
        topTags
    )
    |> take(1)
    |> map { availableReactions, defaultTagReactionItems, topTags -> [ReactionItem] in
        var result: [ReactionItem] = []
        var existingIds = Set<MessageReaction.Reaction>()
        
        for reactionValue in topTags.0 {
            switch reactionValue {
            case let .builtin(value):
                if let reaction = availableReactions?.reactions.first(where: { $0.value == .builtin(value) }) {
                    guard let centerAnimation = reaction.centerAnimation else {
                        continue
                    }
                    guard let aroundAnimation = reaction.aroundAnimation else {
                        continue
                    }
                    
                    if existingIds.contains(reaction.value) {
                        continue
                    }
                    existingIds.insert(reaction.value)
                    
                    result.append(ReactionItem(
                        reaction: ReactionItem.Reaction(rawValue: reaction.value),
                        appearAnimation: reaction.appearAnimation,
                        stillAnimation: reaction.selectAnimation,
                        listAnimation: centerAnimation,
                        largeListAnimation: reaction.activateAnimation,
                        applicationAnimation: aroundAnimation,
                        largeApplicationAnimation: reaction.effectAnimation,
                        isCustom: false
                    ))
                } else {
                    continue
                }
            case let .custom(fileId):
                guard let file = topTags.1[fileId] else {
                    continue
                }
                
                if existingIds.contains(.custom(file.fileId.id)) {
                    continue
                }
                existingIds.insert(.custom(file.fileId.id))
                
                let itemFile = TelegramMediaFile.Accessor(file)
                result.append(ReactionItem(
                    reaction: ReactionItem.Reaction(rawValue: .custom(file.fileId.id)),
                    appearAnimation: itemFile,
                    stillAnimation: itemFile,
                    listAnimation: itemFile,
                    largeListAnimation: itemFile,
                    applicationAnimation: nil,
                    largeApplicationAnimation: nil,
                    isCustom: true
                ))
            case .stars:
                continue
            }
        }
        
        do {
            for item in defaultTagReactionItems {
                guard let topReaction = item.contents.get(RecentReactionItem.self) else {
                    continue
                }
                switch topReaction.content {
                case let .builtin(value):
                    if let reaction = availableReactions?.reactions.first(where: { $0.value == .builtin(value) }) {
                        guard let centerAnimation = reaction.centerAnimation else {
                            continue
                        }
                        guard let aroundAnimation = reaction.aroundAnimation else {
                            continue
                        }
                        
                        if existingIds.contains(reaction.value) {
                            continue
                        }
                        existingIds.insert(reaction.value)
                        
                        result.append(ReactionItem(
                            reaction: ReactionItem.Reaction(rawValue: reaction.value),
                            appearAnimation: reaction.appearAnimation,
                            stillAnimation: reaction.selectAnimation,
                            listAnimation: centerAnimation,
                            largeListAnimation: reaction.activateAnimation,
                            applicationAnimation: aroundAnimation,
                            largeApplicationAnimation: reaction.effectAnimation,
                            isCustom: false
                        ))
                    } else {
                        continue
                    }
                case let .custom(file):
                    if existingIds.contains(.custom(file.fileId.id)) {
                        continue
                    }
                    existingIds.insert(.custom(file.fileId.id))
                    
                    result.append(ReactionItem(
                        reaction: ReactionItem.Reaction(rawValue: .custom(file.fileId.id)),
                        appearAnimation: file,
                        stillAnimation: file,
                        listAnimation: file,
                        largeListAnimation: file,
                        applicationAnimation: nil,
                        largeApplicationAnimation: nil,
                        isCustom: true
                    ))
                case .stars:
                    if let reaction = availableReactions?.reactions.first(where: { $0.value == .stars }) {
                        guard let centerAnimation = reaction.centerAnimation else {
                            continue
                        }
                        guard let aroundAnimation = reaction.aroundAnimation else {
                            continue
                        }
                        
                        if existingIds.contains(reaction.value) {
                            continue
                        }
                        existingIds.insert(reaction.value)
                        
                        result.append(ReactionItem(
                            reaction: ReactionItem.Reaction(rawValue: reaction.value),
                            appearAnimation: reaction.appearAnimation,
                            stillAnimation: reaction.selectAnimation,
                            listAnimation: centerAnimation,
                            largeListAnimation: reaction.activateAnimation,
                            applicationAnimation: aroundAnimation,
                            largeApplicationAnimation: reaction.effectAnimation,
                            isCustom: false
                        ))
                    } else {
                        continue
                    }
                }
            }
        }
        
        return result
    }
}

public func topMessageReactions(context: AccountContext, message: EngineRawMessage, subPeerId: EnginePeer.Id?, ignoreDefault: Bool = false) -> Signal<[ReactionItem], NoError> {
    if message.id.peerId == context.account.peerId {
        var loadTags = false
        if let effectiveReactionsAttribute = message.effectiveReactionsAttribute(isTags: message.areReactionsTags(accountPeerId: context.account.peerId)) {
            loadTags = true
            if !effectiveReactionsAttribute.reactions.isEmpty {
                if !effectiveReactionsAttribute.isTags {
                    loadTags = false
                }
            }
        } else {
            loadTags = true
        }
        
        if loadTags {
            return tagMessageReactions(context: context, subPeerId: subPeerId)
        }
    }

    // Telepath: "hide suggested": nothing is offered, so the menu opens without a reaction bar.
    // the saved messages' tag bar above is a different thing and keeps working.
    if TelepathFlags.hideSuggestedReactions {
        return .single([])
    }
    
    let topReactions = context.engine.data.subscribe(TelegramEngine.EngineData.Item.OrderedLists.ListItems(collectionId: Namespaces.OrderedItemList.CloudTopReactions))
    |> map { items -> [RecentReactionItem] in
        return items.compactMap { item -> RecentReactionItem? in
            return item.contents.get(RecentReactionItem.self)
        }
    }
    
    let allowedReactionsWithFiles: Signal<(reactions: AllowedReactions, files: [Int64: TelegramMediaFile], areStarsEnabled: Bool)?, NoError> = peerMessageAllowedReactions(context: context, message: message, ignoreDefault: ignoreDefault)
    |> mapToSignal { allowedReactions, areStarsEnabled -> Signal<(reactions: AllowedReactions, files: [Int64: TelegramMediaFile], areStarsEnabled: Bool)?, NoError> in
        guard let allowedReactions = allowedReactions else {
            return .single(nil)
        }
        
        if case let .set(reactions) = allowedReactions {
            return context.engine.stickers.resolveInlineStickers(fileIds: reactions.compactMap { item -> Int64? in
                switch item {
                case .builtin:
                    return nil
                case let .custom(fileId):
                    return fileId
                case .stars:
                    return nil
                }
            })
            |> map { files -> (reactions: AllowedReactions, files: [Int64: TelegramMediaFile], areStarsEnabled: Bool) in
                return (.set(reactions), files, areStarsEnabled)
            }
        } else {
            return .single((allowedReactions, [:], areStarsEnabled))
        }
    }

    // Telepath: a chosen custom quick reaction has no file until it is resolved, and without one there is nothing to
    // put in the bar.
    let quickReactionCustomFileIds: [Int64] = TelepathFlags.serverSuggestedReactions ? [] : TelepathFlags.quickReactionValues.compactMap { reaction -> Int64? in
        if case let .custom(fileId) = reaction {
            return fileId
        }
        return nil
    }
    let quickReactionFiles: Signal<[Int64: TelegramMediaFile], NoError> = quickReactionCustomFileIds.isEmpty ? .single([:]) : context.engine.stickers.resolveInlineStickers(fileIds: quickReactionCustomFileIds)

    return combineLatest(
        context.engine.stickers.availableReactions(),
        allowedReactionsWithFiles,
        topReactions,
        quickReactionFiles
    )
    |> take(1)
    |> map { availableReactions, allowedReactionsAndFiles, topReactions, quickReactionFiles -> [ReactionItem] in
        guard let availableReactions = availableReactions, let allowedReactionsAndFiles = allowedReactionsAndFiles else {
            return []
        }
        
        var result: [ReactionItem] = []
        var existingIds = Set<MessageReaction.Reaction>()
        
        for topReaction in topReactions {
            switch topReaction.content {
            case let .builtin(value):
                if let reaction = availableReactions.reactions.first(where: { $0.value == .builtin(value) }) {
                    guard let centerAnimation = reaction.centerAnimation else {
                        continue
                    }
                    guard let aroundAnimation = reaction.aroundAnimation else {
                        continue
                    }
                    
                    if existingIds.contains(reaction.value) {
                        continue
                    }
                    existingIds.insert(reaction.value)
                    
                    switch allowedReactionsAndFiles.reactions {
                    case let .set(set):
                        if !set.contains(reaction.value) {
                            continue
                        }
                    case .all:
                        break
                    }
                    
                    result.append(ReactionItem(
                        reaction: ReactionItem.Reaction(rawValue: reaction.value),
                        appearAnimation: reaction.appearAnimation,
                        stillAnimation: reaction.selectAnimation,
                        listAnimation: centerAnimation,
                        largeListAnimation: reaction.activateAnimation,
                        applicationAnimation: aroundAnimation,
                        largeApplicationAnimation: reaction.effectAnimation,
                        isCustom: false
                    ))
                } else {
                    continue
                }
            case let .custom(file):
                switch allowedReactionsAndFiles.reactions {
                case let .set(set):
                    if !set.contains(.custom(file.fileId.id)) {
                        continue
                    }
                case .all:
                    break
                }
                
                if existingIds.contains(.custom(file.fileId.id)) {
                    continue
                }
                existingIds.insert(.custom(file.fileId.id))
                
                result.append(ReactionItem(
                    reaction: ReactionItem.Reaction(rawValue: .custom(file.fileId.id)),
                    appearAnimation: file,
                    stillAnimation: file,
                    listAnimation: file,
                    largeListAnimation: file,
                    applicationAnimation: nil,
                    largeApplicationAnimation: nil,
                    isCustom: true
                ))
            case .stars:
                break
            }
        }
        
        for reaction in availableReactions.reactions {
            guard let centerAnimation = reaction.centerAnimation else {
                continue
            }
            guard let aroundAnimation = reaction.aroundAnimation else {
                continue
            }
            if !reaction.isEnabled {
                continue
            }

            switch allowedReactionsAndFiles.reactions {
            case let .set(set):
                if !set.contains(reaction.value) {
                    continue
                }
            case .all:
                continue
            }
            
            if existingIds.contains(reaction.value) {
                continue
            }
            existingIds.insert(reaction.value)
            
            result.append(ReactionItem(
                reaction: ReactionItem.Reaction(rawValue: reaction.value),
                appearAnimation: reaction.appearAnimation,
                stillAnimation: reaction.selectAnimation,
                listAnimation: centerAnimation,
                largeListAnimation: reaction.activateAnimation,
                applicationAnimation: aroundAnimation,
                largeApplicationAnimation: reaction.effectAnimation,
                isCustom: false
            ))
        }
        
        if case let .set(reactions) = allowedReactionsAndFiles.reactions {
            for reaction in reactions {
                if existingIds.contains(reaction) {
                    continue
                }
                existingIds.insert(reaction)
                
                switch reaction {
                case .builtin:
                    break
                case let .custom(fileId):
                    if let file = allowedReactionsAndFiles.files[fileId] {
                        let file = TelegramMediaFile.Accessor(file)
                        result.append(ReactionItem(
                            reaction: ReactionItem.Reaction(rawValue: .custom(file.fileId.id)),
                            appearAnimation: file,
                            stillAnimation: file,
                            listAnimation: file,
                            largeListAnimation: file,
                            applicationAnimation: nil,
                            largeApplicationAnimation: nil,
                            isCustom: true
                        ))
                    }
                case .stars:
                    break
                }
            }
        }
        
        if allowedReactionsAndFiles.areStarsEnabled {
            result.removeAll(where: { $0.reaction.rawValue == .stars })
            if let reaction = availableReactions.reactions.first(where: { $0.value == .stars }) {
                if let centerAnimation = reaction.centerAnimation, let aroundAnimation = reaction.aroundAnimation {
                    existingIds.insert(reaction.value)
                    
                    result.insert(ReactionItem(
                        reaction: ReactionItem.Reaction(rawValue: reaction.value),
                        appearAnimation: reaction.appearAnimation,
                        stillAnimation: reaction.selectAnimation,
                        listAnimation: centerAnimation,
                        largeListAnimation: reaction.activateAnimation,
                        applicationAnimation: aroundAnimation,
                        largeApplicationAnimation: reaction.effectAnimation,
                        isCustom: false
                    ), at: 0)
                }
            }
        }

        // Telepath: "telegram's suggestions" keeps the bar as the server's lists build it; otherwise the quick
        // reactions chosen in telepath's appearance settings lead it.
        if TelepathFlags.serverSuggestedReactions {
            return result
        }
        return telepathApplyQuickReactions(to: result, availableReactions: availableReactions, allowedReactions: allowedReactionsAndFiles.reactions, quickReactionFiles: quickReactionFiles)
    }
}

/// Telepath ("suggest reaction"): brings the quick reactions chosen in the appearance settings to the
/// front of the bar, in their order.
///
/// reordering alone is not enough: a chat with no restrictions gets the account's top reactions, and a reaction the
/// account never used is not in them, so a chosen one that is missing is built here, from the available reactions
/// for a built-in one and from the resolved file for a custom one. what a chat forbids is still not offered.
private func telepathApplyQuickReactions(to items: [ReactionItem], availableReactions: AvailableReactions, allowedReactions: AllowedReactions, quickReactionFiles: [Int64: TelegramMediaFile]) -> [ReactionItem] {
    let quickReactions = TelepathFlags.effectiveQuickReactions(available: availableReactions.reactions.filter { $0.isEnabled }.map { $0.value })
    if quickReactions.isEmpty {
        return items
    }

    let isAllowed: (MessageReaction.Reaction) -> Bool = { reaction in
        switch allowedReactions {
        case let .set(set):
            return set.contains(reaction)
        case .all:
            return true
        }
    }

    // the paid entry is already permission-checked and pinned first above; the quick reactions go after it.
    var remaining = items.filter { $0.reaction.rawValue != .stars && isAllowed($0.reaction.rawValue) }
    var result = items.filter { $0.reaction.rawValue == .stars }
    for value in quickReactions {
        if !isAllowed(value) {
            continue
        }
        if let index = remaining.firstIndex(where: { $0.reaction.rawValue == value }) {
            result.append(remaining.remove(at: index))
            continue
        }
        switch value {
        case .builtin:
            guard let reaction = availableReactions.reactions.first(where: { $0.value == value }), reaction.isEnabled else {
                continue
            }
            guard let centerAnimation = reaction.centerAnimation, let aroundAnimation = reaction.aroundAnimation else {
                continue
            }
            result.append(ReactionItem(
                reaction: ReactionItem.Reaction(rawValue: reaction.value),
                appearAnimation: reaction.appearAnimation,
                stillAnimation: reaction.selectAnimation,
                listAnimation: centerAnimation,
                largeListAnimation: reaction.activateAnimation,
                applicationAnimation: aroundAnimation,
                largeApplicationAnimation: reaction.effectAnimation,
                isCustom: false
            ))
        case let .custom(fileId):
            guard let resolvedFile = quickReactionFiles[fileId] else {
                continue
            }
            let file = TelegramMediaFile.Accessor(resolvedFile)
            result.append(ReactionItem(
                reaction: ReactionItem.Reaction(rawValue: .custom(file.fileId.id)),
                appearAnimation: file,
                stillAnimation: file,
                listAnimation: file,
                largeListAnimation: file,
                applicationAnimation: nil,
                largeApplicationAnimation: nil,
                isCustom: true
            ))
        case .stars:
            continue
        }
    }
    // the rest keep their order behind the chosen ones.
    return result + remaining
}

public func effectMessageReactions(context: AccountContext) -> Signal<[ReactionItem], NoError> {
    return context.engine.stickers.availableMessageEffects()
    |> take(1)
    |> map { availableMessageEffects -> [ReactionItem] in
        guard let availableMessageEffects else {
            return []
        }
        
        var result: [ReactionItem] = []
        var existingIds = Set<Int64>()
        
        for messageEffect in availableMessageEffects.messageEffects {
            if existingIds.contains(messageEffect.id) {
                continue
            }
            existingIds.insert(messageEffect.id)
            
            let mainFile = messageEffect.effectSticker
            
            result.append(ReactionItem(
                reaction: ReactionItem.Reaction(rawValue: .custom(messageEffect.id)),
                appearAnimation: mainFile,
                stillAnimation: mainFile,
                listAnimation: mainFile,
                largeListAnimation: mainFile,
                applicationAnimation: nil,
                largeApplicationAnimation: nil,
                isCustom: true
            ))
        }

        return result
    }
}
