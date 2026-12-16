import Foundation
import UIKit
import Display
import AnimationCache
import MultiAnimationRenderer
import ComponentFlow
import AccountContext
import TelegramCore

/// Telepath: a person's badges (`TelepathBadgeStore`) in a row beside their name, where a list row or a chat title shows
/// the name: custom emoji, each with a collectible gift's particles. `fileIds` gives them all in one row after the name;
/// `split` keeps their placement, for rows that draw the `.left` ones before the name (one view a side).
public final class TelepathBadgesView: UIView {
    public static let maxCount = 3

    /// the badges a row shows, by side: `left` before the name, `right` after it, each in its order.
    public struct Split: Equatable {
        public var left: [Int64]
        public var right: [Int64]

        public init(left: [Int64], right: [Int64]) {
            self.left = left
            self.right = right
        }

        public static let empty = Split(left: [], right: [])

        public var isEmpty: Bool {
            return self.left.isEmpty && self.right.isEmpty
        }
    }

    /// the badges to show for `peer` (at most `maxCount` in all), split by placement.
    public static func split(peer: EnginePeer?) -> Split {
        guard let userId = TelepathBadgesView.userId(peer: peer) else {
            return .empty
        }
        return TelepathBadgesView.split(userId: userId)
    }

    public static func split(userId: Int64) -> Split {
        guard let badges = TelepathBadgeStore.shared.badges(userId: userId) else {
            return .empty
        }
        let shown = badges.prefix(TelepathBadgesView.maxCount)
        return Split(left: shown.filter({ $0.placement == .left }).map(\.customEmojiFileId), right: shown.filter({ $0.placement == .right }).map(\.customEmojiFileId))
    }

    /// The id whose badges a row shows: a user who is not a bot, or a channel (`TelepathBadgeStore.badgeId`).
    public static func userId(peer: EnginePeer?) -> Int64? {
        return TelepathBadgeStore.badgeId(peer: peer)
    }

    /// The badges to show for `peer`, at most `maxCount`. Empty until the store has them; it asks the server then, and
    /// `TelepathBadgeStore.updated` names the user once they arrive.
    public static func fileIds(peer: EnginePeer?) -> [Int64] {
        guard let userId = TelepathBadgesView.userId(peer: peer) else {
            return []
        }
        return TelepathBadgesView.fileIds(userId: userId)
    }

    public static func fileIds(userId: Int64) -> [Int64] {
        guard let badges = TelepathBadgeStore.shared.badges(userId: userId) else {
            return []
        }
        return badges.prefix(TelepathBadgesView.maxCount).map(\.customEmojiFileId)
    }

    public static func width(count: Int, iconSide: CGFloat, spacing: CGFloat) -> CGFloat {
        if count == 0 {
            return 0.0
        }
        return CGFloat(count) * iconSide + CGFloat(count - 1) * spacing
    }

    private var iconViews: [ComponentHostView<Empty>] = []

    override public init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
    }

    required public init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Lays the badges out from the left edge, vertically centred, and returns the row's size.
    public func update(context: AccountContext, animationCache: AnimationCache, animationRenderer: MultiAnimationRenderer, fileIds: [Int64], iconSide: CGFloat, spacing: CGFloat, placeholderColor: UIColor, themeColor: UIColor?, particleColor: UIColor?, isVisibleForAnimations: Bool) -> CGSize {
        while self.iconViews.count > fileIds.count {
            self.iconViews.removeLast().removeFromSuperview()
        }
        while self.iconViews.count < fileIds.count {
            let iconView = ComponentHostView<Empty>()
            self.iconViews.append(iconView)
            self.addSubview(iconView)
        }
        var x: CGFloat = 0.0
        for (index, fileId) in fileIds.enumerated() {
            let iconView = self.iconViews[index]
            let iconSize = iconView.update(
                transition: .immediate,
                component: AnyComponent(EmojiStatusComponent(
                    context: context,
                    animationCache: animationCache,
                    animationRenderer: animationRenderer,
                    content: .animation(content: .customEmoji(fileId: fileId), size: CGSize(width: 32.0, height: 32.0), placeholderColor: placeholderColor, themeColor: themeColor, loopMode: .count(2)),
                    particleColor: TelepathFlags.badgeParticles ? particleColor : nil,
                    isVisibleForAnimations: isVisibleForAnimations,
                    action: nil
                )),
                environment: {},
                containerSize: CGSize(width: iconSide, height: iconSide)
            )
            iconView.frame = CGRect(origin: CGPoint(x: x, y: floorToScreenPixels((iconSide - iconSize.height) / 2.0)), size: iconSize)
            x += iconSide + spacing
        }
        return CGSize(width: TelepathBadgesView.width(count: fileIds.count, iconSide: iconSide, spacing: spacing), height: iconSide)
    }
}
