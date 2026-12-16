import Foundation
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import TelegramStringFormatting

// Telepath: when a member joined the group or channel, for the line under the username in the admin and member rights
// screens ("joined 27.10.2026 3:25 pm", as the member lists write it; a channel's says "subscribed"). never the owner's.
// nil when join dates are off or unknown.
func telepathParticipantJoinedText(participant: ChannelParticipant?, channelPeer: EnginePeer?, presentationData: PresentationData) -> String? {
    guard TelepathSettings.showJoinDates, let participant, let joinedAt = telepathMemberListJoinTimestamp(participant: participant, enclosingPeer: channelPeer) else {
        return nil
    }
    return telepathMemberListJoinedText(strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat, timestamp: joinedAt, enclosingPeer: channelPeer)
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
