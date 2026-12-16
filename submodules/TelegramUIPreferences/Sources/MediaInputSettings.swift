import Foundation
import TelegramCore
import SwiftSignalKit

// Telepath: the microphone voice messages and round videos are recorded through (Settings ▸ telepath ▸ Messages ▸
// Round Videos & Voice Messages ▸ Recording microphone).
public enum MediaRecordingInput: Int32, Codable, Equatable {
    /// the system's choice, as in telegram.
    case automatic = 0
    /// the device's own microphone.
    case builtIn = 1
    /// a headset or another external microphone, when one is connected.
    case external = 2
    /// one input, by its uid (`recordingInputDeviceId`); while it is not connected the system picks another.
    case device = 3
}

public struct MediaInputSettings: Codable, Equatable {
    public let enableRaiseToSpeak: Bool
    public let pauseMusicOnRecording: Bool
    // Telepath: the recording microphone; the device's uid and name for `.device`.
    public let recordingInput: MediaRecordingInput
    public let recordingInputDeviceId: String?
    public let recordingInputDeviceName: String?
    
    public static var defaultSettings: MediaInputSettings {
        return MediaInputSettings(enableRaiseToSpeak: true, pauseMusicOnRecording: true)
    }
    
    public init(enableRaiseToSpeak: Bool, pauseMusicOnRecording: Bool, recordingInput: MediaRecordingInput = .automatic, recordingInputDeviceId: String? = nil, recordingInputDeviceName: String? = nil) {
        self.enableRaiseToSpeak = enableRaiseToSpeak
        self.pauseMusicOnRecording = pauseMusicOnRecording
        self.recordingInput = recordingInput
        self.recordingInputDeviceId = recordingInputDeviceId
        self.recordingInputDeviceName = recordingInputDeviceName
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)

        self.enableRaiseToSpeak = (try container.decode(Int32.self, forKey: "enableRaiseToSpeak")) != 0
        self.pauseMusicOnRecording = (try container.decodeIfPresent(Int32.self, forKey: "pauseMusicOnRecording_v2") ?? 1) != 0
        // Telepath: absent in settings stored before; they read as the system's choice.
        self.recordingInput = MediaRecordingInput(rawValue: try container.decodeIfPresent(Int32.self, forKey: "recordingInput") ?? 0) ?? .automatic
        self.recordingInputDeviceId = try container.decodeIfPresent(String.self, forKey: "recordingInputDeviceId")
        self.recordingInputDeviceName = try container.decodeIfPresent(String.self, forKey: "recordingInputDeviceName")
    }
    
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)

        try container.encode((self.enableRaiseToSpeak ? 1 : 0) as Int32, forKey: "enableRaiseToSpeak")
        try container.encode((self.pauseMusicOnRecording ? 1 : 0) as Int32, forKey: "pauseMusicOnRecording_v2")
        // Telepath: the recording microphone.
        try container.encode(self.recordingInput.rawValue, forKey: "recordingInput")
        try container.encodeIfPresent(self.recordingInputDeviceId, forKey: "recordingInputDeviceId")
        try container.encodeIfPresent(self.recordingInputDeviceName, forKey: "recordingInputDeviceName")
    }
    
    public static func ==(lhs: MediaInputSettings, rhs: MediaInputSettings) -> Bool {
        // Telepath: the recording microphone too.
        return lhs.enableRaiseToSpeak == rhs.enableRaiseToSpeak && lhs.pauseMusicOnRecording == rhs.pauseMusicOnRecording && lhs.recordingInput == rhs.recordingInput && lhs.recordingInputDeviceId == rhs.recordingInputDeviceId && lhs.recordingInputDeviceName == rhs.recordingInputDeviceName
    }
    
    public func withUpdatedEnableRaiseToSpeak(_ enableRaiseToSpeak: Bool) -> MediaInputSettings {
        return MediaInputSettings(enableRaiseToSpeak: enableRaiseToSpeak, pauseMusicOnRecording: self.pauseMusicOnRecording, recordingInput: self.recordingInput, recordingInputDeviceId: self.recordingInputDeviceId, recordingInputDeviceName: self.recordingInputDeviceName)
    }
    
    public func withUpdatedPauseMusicOnRecording(_ pauseMusicOnRecording: Bool) -> MediaInputSettings {
        return MediaInputSettings(enableRaiseToSpeak: self.enableRaiseToSpeak, pauseMusicOnRecording: pauseMusicOnRecording, recordingInput: self.recordingInput, recordingInputDeviceId: self.recordingInputDeviceId, recordingInputDeviceName: self.recordingInputDeviceName)
    }
    
    // Telepath: picks the recording microphone; `deviceId` and `deviceName` name the input for `.device`.
    public func withUpdatedRecordingInput(_ recordingInput: MediaRecordingInput, deviceId: String? = nil, deviceName: String? = nil) -> MediaInputSettings {
        return MediaInputSettings(enableRaiseToSpeak: self.enableRaiseToSpeak, pauseMusicOnRecording: self.pauseMusicOnRecording, recordingInput: recordingInput, recordingInputDeviceId: recordingInput == .device ? deviceId : nil, recordingInputDeviceName: recordingInput == .device ? deviceName : nil)
    }
}

public func updateMediaInputSettingsInteractively(accountManager: AccountManager<TelegramAccountManagerTypes>, _ f: @escaping (MediaInputSettings) -> MediaInputSettings) -> Signal<Void, NoError> {
    return accountManager.transaction { transaction -> Void in
        transaction.updateSharedData(ApplicationSpecificSharedDataKeys.mediaInputSettings, { entry in
            let currentSettings: MediaInputSettings
            if let entry = entry?.get(MediaInputSettings.self) {
                currentSettings = entry
            } else {
                currentSettings = MediaInputSettings.defaultSettings
            }
            return SharedPreferencesEntry(f(currentSettings))
        })
    }
}
