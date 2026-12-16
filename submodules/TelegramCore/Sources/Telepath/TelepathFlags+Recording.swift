import Foundation

// Telepath: the options of Settings ▸ telepath ▸ Messages ▸ Round Videos & Voice Messages, with their defaults.
// every default keeps telegram's own behaviour.
extension TelepathFlags {
    // MARK: - Round video camera

    /// asks which camera to film with before each round video.
    public static var roundVideoSelectCamera: Bool {
        get { return bool("roundVideoSelectCamera", false) }
        set { setBool("roundVideoSelectCamera", newValue) }
    }

    /// round videos start with the rear camera (while the camera is not asked for each time).
    public static var roundVideoRearCamera: Bool {
        get { return bool("roundVideoRearCamera", false) }
        set { setBool("roundVideoRearCamera", newValue) }
    }

    /// round videos are recorded and sent at 640 points a side rather than telegram's 400.
    public static var roundVideoHD: Bool {
        get { return bool("roundVideoHD", false) }
        set { setBool("roundVideoHD", newValue) }
    }

    /// round videos are filmed at 60 fps even in low power mode.
    public static var roundVideoForce60FPS: Bool {
        get { return bool("roundVideoForce60FPS", false) }
        set { setBool("roundVideoForce60FPS", newValue) }
    }

    /// the rear camera films round videos through its ultra-wide lens (0.5x).
    public static var roundVideoForce05Zoom: Bool {
        get { return bool("roundVideoForce05Zoom", false) }
        set { setBool("roundVideoForce05Zoom", newValue) }
    }

    /// the frame rate round videos are filmed at: telegram's 30, or 60 when forced (low power mode included).
    public static var roundVideoFrameRate: Double {
        if self.roundVideoForce60FPS {
            return 60.0
        }
        return 30.0
    }

    /// whether a round video needs anything telegram's own camera does not do (the legacy camera does it).
    public static var roundVideoNeedsLegacyCamera: Bool {
        return self.roundVideoForce60FPS || self.roundVideoHD || self.roundVideoForce05Zoom || self.effectiveVoicePitch != 0 || self.effectiveVoiceAutoTuneStrength > 0
    }

    /// the side of a recorded round video, in pixels. telegram's limit for a video note is 640.
    public static var roundVideoSide: Int32 {
        return self.roundVideoHD ? 640 : 400
    }

    /// the round video's bitrate in bits per second: more for hd and for 60 fps, at most 4 mbps. telegram's is 1 mbps.
    public static var roundVideoBitrate: Int {
        if !self.roundVideoHD && !self.roundVideoForce60FPS {
            return 1000 * 1000
        }
        let side = Double(self.roundVideoSide)
        let ratedFrameRate = 30.0 + max(0.0, self.roundVideoFrameRate - 30.0) * 0.5
        let bitsPerPixel = self.roundVideoHD ? 0.20 : 0.14
        return Int(min(max(side * side * ratedFrameRate * bitsPerPixel, 1_000_000.0), 4_000_000.0))
    }

    // MARK: - Playback

    /// voice messages and round videos resume where they were left off.
    public static var rememberVoicePlayback: Bool {
        get { return bool("rememberVoicePlayback", false) }
        set { setBool("rememberVoicePlayback", newValue) }
    }

    // MARK: - Voice effects

    /// recorded voice messages and round videos are pitched by `voicePitch`.
    public static var customVoicePitchEnabled: Bool {
        get { return bool("customVoicePitchEnabled", false) }
        set { setBool("customVoicePitchEnabled", newValue) }
    }

    /// the pitch, -10...10 (0 is the voice as it is; 10 is an octave up).
    public static var voicePitch: Int32 {
        get { return max(-10, min(10, int("voicePitch", 0))) }
        set { setInt("voicePitch", max(-10, min(10, newValue))) }
    }

    /// the pitch recordings apply: 0 while custom pitch is off.
    public static var effectiveVoicePitch: Int32 {
        return self.customVoicePitchEnabled ? self.voicePitch : 0
    }

    /// recorded voice messages and round videos are tuned to a key and scale.
    public static var voiceAutoTuneEnabled: Bool {
        get { return bool("voiceAutoTuneEnabled", false) }
        set { setBool("voiceAutoTuneEnabled", newValue) }
    }

    /// the autotune key, 0 (c) ... 11 (b).
    public static var voiceAutoTuneKey: Int32 {
        get { return max(0, min(11, int("voiceAutoTuneKey", 0))) }
        set { setInt("voiceAutoTuneKey", max(0, min(11, newValue))) }
    }

    /// the autotune scale: 0 major, 1 natural minor, 2 chromatic.
    public static var voiceAutoTuneScale: Int32 {
        get { return max(0, min(2, int("voiceAutoTuneScale", 0))) }
        set { setInt("voiceAutoTuneScale", max(0, min(2, newValue))) }
    }

    /// how firmly notes snap to the scale, 0...100.
    public static var voiceAutoTuneStrength: Int32 {
        get { return max(0, min(100, int("voiceAutoTuneStrength", 100))) }
        set { setInt("voiceAutoTuneStrength", max(0, min(100, newValue))) }
    }

    /// the autotune strength recordings apply: 0 while autotune is off.
    public static var effectiveVoiceAutoTuneStrength: Int32 {
        return self.voiceAutoTuneEnabled ? self.voiceAutoTuneStrength : 0
    }

    // MARK: - Origin

    /// the menu of a voice message or round video names the client that recorded it.
    public static var showVoiceOrigin: Bool {
        get { return bool("showVoiceOrigin", false) }
        set { setBool("showVoiceOrigin", newValue) }
    }

    /// the client outgoing voice messages look recorded by (`TelepathVoiceOrigin`'s raw value; empty: this one).
    public static var voiceOriginTargetId: String {
        get { return string("voiceOriginTargetId", "") }
        set { setString("voiceOriginTargetId", newValue) }
    }

    /// the client outgoing round videos look recorded by (`TelepathRoundVideoSpoof`'s raw value; empty: this one).
    public static var roundVideoOriginTargetId: String {
        get { return string("roundVideoOriginTargetId", "") }
        set { setString("roundVideoOriginTargetId", newValue) }
    }
}
