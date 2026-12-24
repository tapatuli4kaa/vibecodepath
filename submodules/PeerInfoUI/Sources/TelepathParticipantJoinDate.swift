import Foundation
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import TelegramStringFormatting

// Telepath: when a member joined the group or channel, for the line under the username in the admin and member rights
// screens: "joined 27.10.2026 3:25:07 PM", always the date and the time with seconds, as in a profile; a channel's says
// "subscribed". never the owner's: the server sends no date for them. nil when join dates are off or unknown.
func telepathParticipantJoinedText(participant: ChannelParticipant?, channelPeer: EnginePeer?, presentationData: PresentationData) -> String? {
    guard TelepathSettings.showJoinDates, case let .member(_, invitedAt, _, _, _, _) = participant, invitedAt > 0 else {
        return nil
    }
    var isChannel = false
    if case let .channel(channel) = channelPeer, case .broadcast = channel.info {
        isChannel = true
    }
    let dateString = telepathJoinDateFullString(dateTimeFormat: presentationData.dateTimeFormat, timestamp: invitedAt)
    return TelepathStrings(presentationData.strings).participantJoined(dateString, isChannel: isChannel)
}

// Telepath: the line under a member's name in those screens: the username, then the join date.
func telepathParticipantInfoLabel(peer: EnginePeer, joinedText: String?) -> String? {
    var lines: [String] = []
    if let username = peer.addressName, !username.isEmpty {
        lines.append("@\(username)")
    }
    if let joinedText {
        lines.append(joinedText)
    }
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
}
