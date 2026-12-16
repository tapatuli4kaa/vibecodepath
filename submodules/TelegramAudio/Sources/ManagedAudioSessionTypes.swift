import Foundation

// Value types shared by the `ManagedAudioSession` implementations. Kept free of UIKit and
// AVFoundation so the session policy (`AudioSessionConcurrencyPolicy.swift`) builds and is tested on
// the host.

public enum ManagedAudioSessionType: Equatable {
    case ambient
    case play(mixWithOthers: Bool)
    case playWithPossiblePortOverride
    case record(speaker: Bool, video: Bool, withOthers: Bool)
    case voiceCall
    case videoCall

    var isPlay: Bool {
        switch self {
        case .play, .ambient, .playWithPossiblePortOverride:
            return true
        default:
            return false
        }
    }

    var isRecord: Bool {
        switch self {
        case .record:
            return true
        default:
            return false
        }
    }

    /// The session a voice-message recording asks for.
    ///
    /// `pauseMusicOnRecording` is the Data & Storage "Pause Music While Recording" toggle. When it is
    /// off the session mixes with other apps' audio instead of interrupting it, the same mapping the
    /// round-video recorder (`VideoMessageCameraScreen`) and the legacy camera bridge
    /// (`TelegramInitializeLegacyComponents`) apply; the story camera and media editor always mix
    /// (bugs.telegram.org/c/24902).
    public static func voiceMessageRecording(beginWithTone: Bool, pauseMusicOnRecording: Bool) -> ManagedAudioSessionType {
        return .record(speaker: beginWithTone, video: false, withOthers: !pauseMusicOnRecording)
    }
}

public enum AudioSessionPortType {
    case generic
    case bluetooth
    case wired
}

public struct AudioSessionPort: Equatable {
    let uid: String
    public let name: String
    public let type: AudioSessionPortType
}

public enum AudioSessionOutput: Equatable {
    case builtin
    case speaker
    case headphones
    case port(AudioSessionPort)
}

public enum AudioSessionOutputMode: Equatable {
    case system
    case speakerIfNoHeadphones
    case custom(AudioSessionOutput)

    public static func ==(lhs: AudioSessionOutputMode, rhs: AudioSessionOutputMode) -> Bool {
        switch lhs {
            case .system:
                if case .system = rhs {
                    return true
                } else {
                    return false
                }
            case .speakerIfNoHeadphones:
                if case .speakerIfNoHeadphones = rhs {
                    return true
                } else {
                    return false
                }
            case let .custom(output):
                if case .custom(output) = rhs {
                    return true
                } else {
                    return false
                }
        }
    }
}

// Telepath: the microphone a recording (voice message, round video) is pinned to, picked in telepath's settings
// (`MediaInputSettings.recordingInput`) and applied by both session implementations (`applyAudioSessionOutputMode`).
public enum AudioRecordingInputMode: Equatable {
    /// the system's choice.
    case automatic
    /// the device's own microphone.
    case builtIn
    /// any input that is not the device's own (a headset, a bluetooth or usb microphone).
    case external
    /// one input by its uid, or by its name when the uid changed; the system's choice while it is not connected.
    case device(uid: String, name: String?)
}
