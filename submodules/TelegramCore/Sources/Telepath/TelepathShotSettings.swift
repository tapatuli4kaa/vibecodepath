import Foundation

// Telepath: what a shot (a picture of messages) shows and how it looks. stored as JSON in `TelepathFlags.shotSettings`.
//
// the shot sheet has room for a handful of switches, so every option lives on its own page (telepath ▸ messages ▸
// shot) and `quickAccess` picks the ones the sheet itself offers. the sheet and the page edit the same values: a switch
// flipped in the sheet is what the next shot starts from.
//
// the defaults are what a shot showed before these options existed: no inline buttons, reactions, comments, views or
// time.
public struct TelepathShotSettings: Codable, Equatable {
    /// Every option, in the order the page and the sheet list them. The raw values are stored in `quickAccess`, so
    /// they must not change.
    public enum Option: String, CaseIterable {
        case theme
        case background
        case frame
        case quality
        case incoming
        case names
        case userpics
        case replies
        case forwards
        case via
        case linkPreviews
        case spoilers
        case buttons
        case reactions
        case comments
        case views
        case time
        case readMarks
    }

    /// The theme a shot is drawn in.
    public enum Theme: String, CaseIterable {
        case current
        case dayClassic
        case day
        case nightAccent
        case night
    }

    /// How large the messages come out next to the picture: 1 puts them on a canvas wider than the chat, 2 on one as
    /// wide as the chat (a screenshot), 3 crops the picture to the bubbles.
    public static let messageSizeRange: ClosedRange<Int32> = 1 ... 3
    /// The switches the sheet offers until the user picks others.
    public static let defaultQuickAccess: [Option] = [.theme, .background, .frame]

    public var theme: Theme = .current
    public var showBackground: Bool = true
    public var goldenFrame: Bool = false
    public var messageSize: Int32 = 2
    public var ownMessagesAsIncoming: Bool = false
    public var showNames: Bool = true
    public var showUserpics: Bool = true
    public var showReplies: Bool = true
    public var showForwards: Bool = true
    /// The "via @bot" a message sent through an inline bot carries next to its author.
    public var showVia: Bool = true
    public var showLinkPreviews: Bool = true
    /// Text and media under a spoiler stay covered. Off reveals them in the shot, except in a message whose paid media
    /// has not been bought: there is nothing behind its cover to show.
    public var showSpoilers: Bool = true
    public var showButtons: Bool = false
    public var showReactions: Bool = false
    public var showComments: Bool = false
    public var showViews: Bool = false
    public var showTime: Bool = false
    /// With the time, the day too ("Dec 27, 14:05"). Seconds follow "seconds in times" ▸ "in message bubbles".
    public var showDate: Bool = true
    /// The check marks of own messages.
    public var showReadMarks: Bool = false
    public var quickAccess: [Option] = TelepathShotSettings.defaultQuickAccess

    public init() {
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        let defaults = TelepathShotSettings()
        self.theme = (try container.decodeIfPresent(String.self, forKey: "theme")).flatMap(Theme.init(rawValue:)) ?? defaults.theme
        self.showBackground = try container.decodeIfPresent(Bool.self, forKey: "showBackground") ?? defaults.showBackground
        self.goldenFrame = try container.decodeIfPresent(Bool.self, forKey: "goldenFrame") ?? defaults.goldenFrame
        self.messageSize = TelepathShotSettings.clampedMessageSize(try container.decodeIfPresent(Int32.self, forKey: "messageSize") ?? defaults.messageSize)
        self.ownMessagesAsIncoming = try container.decodeIfPresent(Bool.self, forKey: "ownMessagesAsIncoming") ?? defaults.ownMessagesAsIncoming
        self.showNames = try container.decodeIfPresent(Bool.self, forKey: "showNames") ?? defaults.showNames
        self.showUserpics = try container.decodeIfPresent(Bool.self, forKey: "showUserpics") ?? defaults.showUserpics
        self.showReplies = try container.decodeIfPresent(Bool.self, forKey: "showReplies") ?? defaults.showReplies
        self.showForwards = try container.decodeIfPresent(Bool.self, forKey: "showForwards") ?? defaults.showForwards
        self.showVia = try container.decodeIfPresent(Bool.self, forKey: "showVia") ?? defaults.showVia
        self.showLinkPreviews = try container.decodeIfPresent(Bool.self, forKey: "showLinkPreviews") ?? defaults.showLinkPreviews
        self.showSpoilers = try container.decodeIfPresent(Bool.self, forKey: "showSpoilers") ?? defaults.showSpoilers
        self.showButtons = try container.decodeIfPresent(Bool.self, forKey: "showButtons") ?? defaults.showButtons
        self.showReactions = try container.decodeIfPresent(Bool.self, forKey: "showReactions") ?? defaults.showReactions
        self.showComments = try container.decodeIfPresent(Bool.self, forKey: "showComments") ?? defaults.showComments
        self.showViews = try container.decodeIfPresent(Bool.self, forKey: "showViews") ?? defaults.showViews
        self.showTime = try container.decodeIfPresent(Bool.self, forKey: "showTime") ?? defaults.showTime
        self.showDate = try container.decodeIfPresent(Bool.self, forKey: "showDate") ?? defaults.showDate
        // the time and the read marks used to be one option, stored as the time's.
        self.showReadMarks = try container.decodeIfPresent(Bool.self, forKey: "showReadMarks") ?? self.showTime
        if let quickAccess = try container.decodeIfPresent([String].self, forKey: "quickAccess") {
            self.quickAccess = TelepathShotSettings.normalizedQuickAccess(quickAccess.compactMap(Option.init(rawValue:)))
        } else {
            self.quickAccess = defaults.quickAccess
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(self.theme.rawValue, forKey: "theme")
        try container.encode(self.showBackground, forKey: "showBackground")
        try container.encode(self.goldenFrame, forKey: "goldenFrame")
        try container.encode(self.messageSize, forKey: "messageSize")
        try container.encode(self.ownMessagesAsIncoming, forKey: "ownMessagesAsIncoming")
        try container.encode(self.showNames, forKey: "showNames")
        try container.encode(self.showUserpics, forKey: "showUserpics")
        try container.encode(self.showReplies, forKey: "showReplies")
        try container.encode(self.showForwards, forKey: "showForwards")
        try container.encode(self.showVia, forKey: "showVia")
        try container.encode(self.showLinkPreviews, forKey: "showLinkPreviews")
        try container.encode(self.showSpoilers, forKey: "showSpoilers")
        try container.encode(self.showButtons, forKey: "showButtons")
        try container.encode(self.showReactions, forKey: "showReactions")
        try container.encode(self.showComments, forKey: "showComments")
        try container.encode(self.showViews, forKey: "showViews")
        try container.encode(self.showTime, forKey: "showTime")
        try container.encode(self.showDate, forKey: "showDate")
        try container.encode(self.showReadMarks, forKey: "showReadMarks")
        try container.encode(self.quickAccess.map(\.rawValue), forKey: "quickAccess")
    }

    public static func clampedMessageSize(_ value: Int32) -> Int32 {
        return min(TelepathShotSettings.messageSizeRange.upperBound, max(TelepathShotSettings.messageSizeRange.lowerBound, value))
    }

    /// Known options only, each once, in the canonical order.
    public static func normalizedQuickAccess(_ options: [Option]) -> [Option] {
        let set = Set(options)
        return Option.allCases.filter { set.contains($0) }
    }

    /// The on/off value of an option that is a switch; nil for theme and quality, which are choices.
    public func isOn(_ option: Option) -> Bool? {
        switch option {
        case .theme, .quality:
            return nil
        case .background:
            return self.showBackground
        case .frame:
            return self.goldenFrame
        case .incoming:
            return self.ownMessagesAsIncoming
        case .names:
            return self.showNames
        case .userpics:
            return self.showUserpics
        case .replies:
            return self.showReplies
        case .forwards:
            return self.showForwards
        case .via:
            return self.showVia
        case .linkPreviews:
            return self.showLinkPreviews
        case .spoilers:
            return self.showSpoilers
        case .buttons:
            return self.showButtons
        case .reactions:
            return self.showReactions
        case .comments:
            return self.showComments
        case .views:
            return self.showViews
        case .time:
            return self.showTime
        case .readMarks:
            return self.showReadMarks
        }
    }

    public func withOption(_ option: Option, on value: Bool) -> TelepathShotSettings {
        var result = self
        switch option {
        case .theme, .quality:
            break
        case .background:
            result.showBackground = value
        case .frame:
            result.goldenFrame = value
        case .incoming:
            result.ownMessagesAsIncoming = value
        case .names:
            result.showNames = value
        case .userpics:
            result.showUserpics = value
        case .replies:
            result.showReplies = value
        case .forwards:
            result.showForwards = value
        case .via:
            result.showVia = value
        case .linkPreviews:
            result.showLinkPreviews = value
        case .spoilers:
            result.showSpoilers = value
        case .buttons:
            result.showButtons = value
        case .reactions:
            result.showReactions = value
        case .comments:
            result.showComments = value
        case .views:
            result.showViews = value
        case .time:
            result.showTime = value
        case .readMarks:
            result.showReadMarks = value
        }
        return result
    }

    public func withQuickAccess(_ option: Option, included: Bool) -> TelepathShotSettings {
        var result = self
        var options = self.quickAccess.filter { $0 != option }
        if included {
            options.append(option)
        }
        result.quickAccess = TelepathShotSettings.normalizedQuickAccess(options)
        return result
    }
}
