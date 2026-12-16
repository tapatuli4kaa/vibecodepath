import Foundation
import UIKit
import AVFoundation
import Display
import AsyncDisplayKit
import SwiftSignalKit
import ComponentFlow
import SliderComponent
import TelegramCore
import TelegramAudio
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import AccountContext
import TelepathAudioPitch

// Telepath: Settings ▸ telepath ▸ Messages ▸ Round Videos & Voice Messages: the round video camera, the recording
// microphone, playback, the voice effects of recordings (with a live check of them) and the client recordings name as
// their origin. rows have no icons; options are picked from a menu anchored to their row.

private enum TelepathRecordingRow: Equatable {
    case header(String)
    case info(String)
    case toggle(String, Bool, enabled: Bool)
    case choice(String, String)
    case slider(String, Int32, ClosedRange<CGFloat>, kind: TelepathRecordingSliderKind)
}

/// how a slider row shows its value.
private enum TelepathRecordingSliderKind: Equatable {
    case pitch
    case key
    case percent
}

private let telepathAutoTuneKeyTitles = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

private func telepathRecordingFormat(_ value: Int32, kind: TelepathRecordingSliderKind) -> String {
    switch kind {
    case .pitch:
        return value > 0 ? "+\(value)" : "\(value)"
    case .key:
        return telepathAutoTuneKeyTitles[Int(max(0, min(11, value)))]
    case .percent:
        return "\(value)%"
    }
}

private enum TelepathRecordingRowId: Int32 {
    case cameraHeader = 0
    case selectCamera
    case rearCamera
    case hd
    case force60FPS
    case force05Zoom
    case cameraInfo

    case generalHeader = 100
    case keepMusic
    case microphone
    case rememberPlayback
    case generalInfo

    case effectsHeader = 200
    case customPitch
    case pitch
    case pitchInfo
    case autoTune
    case autoTuneKey
    case autoTuneScale
    case autoTuneStrength
    case autoTuneInfo
    case hearYourself
    case hearYourselfInfo

    case originHeader = 300
    case showOrigin
    case spoofVoiceOrigin
    case spoofRoundVideoOrigin
    case originInfo

    /// the row's name in a tp://settings link.
    var deepLink: String? {
        switch self {
        case .cameraHeader, .cameraInfo, .generalHeader, .generalInfo, .effectsHeader, .pitchInfo, .autoTuneInfo, .hearYourselfInfo, .originHeader, .originInfo:
            return nil
        case .selectCamera:
            return telepathRow(deepLink: "recording/select-camera")
        case .rearCamera:
            return telepathRow(deepLink: "recording/rear-camera")
        case .hd:
            return telepathRow(deepLink: "recording/round-video-hd")
        case .force60FPS:
            return telepathRow(deepLink: "recording/force-60-fps")
        case .force05Zoom:
            return telepathRow(deepLink: "recording/force-ultra-wide")
        case .keepMusic:
            return telepathRow(deepLink: "recording/keep-music-playing")
        case .microphone:
            return telepathRow(deepLink: "recording/microphone")
        case .rememberPlayback:
            return telepathRow(deepLink: "recording/remember-playback")
        case .customPitch:
            return telepathRow(deepLink: "recording/custom-pitch")
        case .pitch:
            return telepathRow(deepLink: "recording/pitch")
        case .autoTune:
            return telepathRow(deepLink: "recording/autotune")
        case .autoTuneKey:
            return telepathRow(deepLink: "recording/autotune-key")
        case .autoTuneScale:
            return telepathRow(deepLink: "recording/autotune-scale")
        case .autoTuneStrength:
            return telepathRow(deepLink: "recording/autotune-strength")
        case .hearYourself:
            return telepathRow(deepLink: "recording/hear-yourself")
        case .showOrigin:
            return telepathRow(deepLink: "recording/show-origin")
        case .spoofVoiceOrigin:
            return telepathRow(deepLink: "recording/spoof-voice-origin")
        case .spoofRoundVideoOrigin:
            return telepathRow(deepLink: "recording/spoof-round-video-origin")
        }
    }
}

/// finds a choice row's node, for the menu of its options.
private struct TelepathRecordingRowTag: ItemListItemTag {
    let id: Int32

    func isEqual(to other: ItemListItemTag) -> Bool {
        if let other = other as? TelepathRecordingRowTag {
            return self.id == other.id
        }
        return false
    }
}

private struct TelepathRecordingEntry: ItemListNodeEntry {
    let id: TelepathRecordingRowId
    let row: TelepathRecordingRow

    var section: ItemListSectionId {
        return self.id.rawValue / 100
    }

    var stableId: Int32 {
        return self.id.rawValue
    }

    static func <(lhs: TelepathRecordingEntry, rhs: TelepathRecordingEntry) -> Bool {
        return lhs.id.rawValue < rhs.id.rawValue
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathRecordingArguments
        let id = self.id
        switch self.row {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .toggle(title, value, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(id, value)
            })
        case let .choice(title, value):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            }, tag: TelepathRecordingRowTag(id: id.rawValue))
        case let .slider(title, value, range, kind):
            return TelepathRecordingSliderItem(theme: presentationData.theme, title: title, value: value, range: range, formatValue: { telepathRecordingFormat($0, kind: kind) }, sectionId: self.section, updated: { value in
                arguments.updateValue(id, value)
            })
        }
    }
}

private final class TelepathRecordingArguments {
    let toggle: (TelepathRecordingRowId, Bool) -> Void
    let select: (TelepathRecordingRowId) -> Void
    let updateValue: (TelepathRecordingRowId, Int32) -> Void

    init(toggle: @escaping (TelepathRecordingRowId, Bool) -> Void, select: @escaping (TelepathRecordingRowId) -> Void, updateValue: @escaping (TelepathRecordingRowId, Int32) -> Void) {
        self.toggle = toggle
        self.select = select
        self.updateValue = updateValue
    }
}

// MARK: - Option titles

private func telepathRecordingInputTitle(_ input: MediaRecordingInput, deviceName: String?, strings: TelepathStrings) -> String {
    switch input {
    case .automatic:
        return strings.recordingMicrophoneAutomatic
    case .builtIn:
        return strings.recordingMicrophoneBuiltIn
    case .external:
        return strings.recordingMicrophoneExternal
    case .device:
        return deviceName ?? strings.recordingMicrophoneDevice
    }
}

private func telepathAutoTuneScaleTitle(_ scale: Int32, strings: TelepathStrings) -> String {
    switch scale {
    case 1:
        return strings.recordingAutoTuneScaleMinor
    case 2:
        return strings.recordingAutoTuneScaleChromatic
    default:
        return strings.recordingAutoTuneScaleMajor
    }
}

private func telepathVoiceSpoofTitle(_ origin: TelepathVoiceOrigin, strings: TelepathStrings) -> String {
    switch origin {
    case .off:
        return strings.recordingOriginOff
    case .unknown:
        return strings.recordingOriginUnknown
    default:
        return origin.title
    }
}

private func telepathRoundVideoSpoofTitle(_ origin: TelepathRoundVideoSpoof, strings: TelepathStrings) -> String {
    switch origin {
    case .off:
        return strings.recordingOriginOff
    default:
        return origin.title
    }
}

// MARK: - Entries

private func telepathRecordingEntries(strings: TelepathStrings, mediaInputSettings: MediaInputSettings, hearYourself: Bool, hdConfirmationPending: Bool) -> [TelepathRecordingEntry] {
    var entries: [TelepathRecordingEntry] = []
    func add(_ id: TelepathRecordingRowId, _ row: TelepathRecordingRow) {
        entries.append(TelepathRecordingEntry(id: id, row: row))
    }

    add(.cameraHeader, .header(strings.recordingCameraHeader))
    add(.selectCamera, .toggle(strings.recordingSelectCamera, TelepathFlags.roundVideoSelectCamera, enabled: true))
    // the default camera means nothing while the camera is asked for each time.
    add(.rearCamera, .toggle(strings.recordingRearCameraDefault, TelepathFlags.roundVideoRearCamera, enabled: !TelepathFlags.roundVideoSelectCamera))
    // the switch shows on while its alert asks, so a cancel changes the row and turns the switch back off.
    add(.hd, .toggle(strings.recordingHD, TelepathFlags.roundVideoHD || hdConfirmationPending, enabled: true))
    add(.force60FPS, .toggle(strings.recordingForce60FPS, TelepathFlags.roundVideoForce60FPS, enabled: true))
    // without an ultra-wide lens the switch would change nothing.
    if telepathHasUltraWideCamera {
        add(.force05Zoom, .toggle(strings.recordingForce05Zoom, TelepathFlags.roundVideoForce05Zoom, enabled: true))
    }
    add(.cameraInfo, .info(strings.recordingCameraInfo))

    add(.generalHeader, .header(strings.recordingGeneralHeader))
    // telegram stores "pause music", which the switch shows inverted: the one value Data and Storage shows too.
    add(.keepMusic, .toggle(strings.recordingKeepMusic, !mediaInputSettings.pauseMusicOnRecording, enabled: true))
    add(.microphone, .choice(strings.recordingMicrophone, telepathRecordingInputTitle(mediaInputSettings.recordingInput, deviceName: mediaInputSettings.recordingInputDeviceName, strings: strings)))
    add(.rememberPlayback, .toggle(strings.recordingRememberPlayback, TelepathFlags.rememberVoicePlayback, enabled: true))
    add(.generalInfo, .info(strings.recordingGeneralInfo))

    add(.effectsHeader, .header(strings.recordingEffectsHeader))
    add(.customPitch, .toggle(strings.recordingCustomPitch, TelepathFlags.customVoicePitchEnabled, enabled: true))
    if TelepathFlags.customVoicePitchEnabled {
        add(.pitch, .slider(strings.recordingPitch, TelepathFlags.voicePitch, -10.0 ... 10.0, kind: .pitch))
    }
    add(.pitchInfo, .info(strings.recordingPitchInfo))
    add(.autoTune, .toggle(strings.recordingAutoTune, TelepathFlags.voiceAutoTuneEnabled, enabled: true))
    if TelepathFlags.voiceAutoTuneEnabled {
        // a chromatic scale has every note, so it has no key.
        if TelepathFlags.voiceAutoTuneScale != 2 {
            add(.autoTuneKey, .slider(strings.recordingAutoTuneKey, TelepathFlags.voiceAutoTuneKey, 0.0 ... 11.0, kind: .key))
        }
        add(.autoTuneScale, .choice(strings.recordingAutoTuneScale, telepathAutoTuneScaleTitle(TelepathFlags.voiceAutoTuneScale, strings: strings)))
        add(.autoTuneStrength, .slider(strings.recordingAutoTuneStrength, TelepathFlags.voiceAutoTuneStrength, 0.0 ... 100.0, kind: .percent))
        add(.autoTuneInfo, .info(strings.recordingAutoTuneInfo))
    }
    add(.hearYourself, .toggle(strings.recordingHearYourself, hearYourself, enabled: true))
    add(.hearYourselfInfo, .info(strings.recordingHearYourselfInfo))

    add(.originHeader, .header(strings.recordingOriginHeader))
    add(.showOrigin, .toggle(strings.recordingShowOrigin, TelepathFlags.showVoiceOrigin, enabled: true))
    add(.spoofVoiceOrigin, .choice(strings.recordingSpoofVoiceOrigin, telepathVoiceSpoofTitle(TelepathVoiceOrigin(rawValue: TelepathFlags.voiceOriginTargetId) ?? .off, strings: strings)))
    add(.spoofRoundVideoOrigin, .choice(strings.recordingSpoofRoundVideoOrigin, telepathRoundVideoSpoofTitle(TelepathRoundVideoSpoof(rawValue: TelepathFlags.roundVideoOriginTargetId) ?? .off, strings: strings)))
    add(.originInfo, .info(strings.recordingOriginInfo))
    return entries
}

/// whether the device has an ultra-wide rear lens, which "force x0.5" films with.
private let telepathHasUltraWideCamera: Bool = {
    return !AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInUltraWideCamera], mediaType: .video, position: .back).devices.isEmpty
}()

// MARK: - Recording microphones

private struct TelepathRecordingInputDevice: Equatable {
    let id: String
    let name: String
}

/// one option of the microphone menu.
private struct TelepathRecordingInputOption {
    let input: MediaRecordingInput
    let deviceId: String?
    let deviceName: String?
    let title: String
}

/// the inputs a recording could use besides the built-in microphone, listed while a recording session is up (the
/// session lists inputs only for a category that records).
private func telepathAvailableRecordingInputDevices(audioSession: ManagedAudioSession) -> Signal<[TelepathRecordingInputDevice], NoError> {
    return Signal { subscriber in
        let disposable = MetaDisposable()
        disposable.set(audioSession.push(audioSessionType: .record(speaker: false, video: false, withOthers: true), once: true, activate: { _ in
            var knownIds = Set<String>()
            let devices = (AVAudioSession.sharedInstance().availableInputs ?? []).compactMap { input -> TelepathRecordingInputDevice? in
                guard input.portType != .builtInMic, knownIds.insert(input.uid).inserted else {
                    return nil
                }
                return TelepathRecordingInputDevice(id: input.uid, name: input.portName)
            }.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
            subscriber.putNext(devices)
            subscriber.putCompletion()
            Queue.mainQueue().async {
                disposable.dispose()
            }
        }, deactivate: { _ in
            return .single(Void())
        }))
        return disposable
    }
}

// MARK: - Controller

/// the page. `focus`, a tp://settings link's row.
func telepathRecordingSettingsController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    let accountManager = context.sharedContext.accountManager
    let version = ValuePromise<Int>(0, ignoreRepeated: false)
    // whether the "round video in hd" alert is up, waiting for its answer.
    let hdConfirmationPending = Atomic<Bool>(value: false)
    var presentImpl: ((ViewController) -> Void)?
    var presentPickerImpl: ((TelepathRecordingRowId, [TelepathPickerOption]) -> Void)?

    // "hear yourself" plays only while the page is open.
    let soundcheck = TelepathVoiceSoundcheck(audioSession: context.sharedContext.mediaManager.audioSession)
    let soundcheckActive = ValuePromise<Bool>(false, ignoreRepeated: true)
    let recordingInputDiscovery = MetaDisposable()

    let mediaInputSettingsSignal: Signal<MediaInputSettings, NoError> = accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.mediaInputSettings])
    |> map { sharedData -> MediaInputSettings in
        return sharedData.entries[ApplicationSpecificSharedDataKeys.mediaInputSettings]?.get(MediaInputSettings.self) ?? MediaInputSettings.defaultSettings
    }
    let currentMediaInputSettings = Atomic<MediaInputSettings>(value: MediaInputSettings.defaultSettings)

    // the session applies the microphone when a recording takes it, so a new choice while listening takes it again.
    let soundcheckInputValue = Atomic<String?>(value: nil)
    let soundcheckInputDisposable = (mediaInputSettingsSignal
    |> map { settings -> String in
        return "\(settings.recordingInput.rawValue)|\(settings.recordingInputDeviceId ?? "")"
    }
    |> distinctUntilChanged
    |> deliverOnMainQueue).startStrict(next: { value in
        // the first value is the choice the page opened with, not a change of it.
        let previous = soundcheckInputValue.swap(value)
        guard previous != nil else {
            return
        }
        // MediaManager hands the choice to the session from its own subscription: let it land first.
        Queue.mainQueue().after(0.3, {
            soundcheck.restart()
        })
    })

    let arguments = TelepathRecordingArguments(toggle: { id, value in
        switch id {
        case .selectCamera:
            TelepathFlags.roundVideoSelectCamera = value
        case .rearCamera:
            TelepathFlags.roundVideoRearCamera = value
        case .hd:
            if value {
                // only the larger side carries the risk, so turning it off asks nothing.
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let strings = TelepathStrings(presentationData.strings)
                let _ = hdConfirmationPending.swap(true)
                // an answer is required: a tap outside would leave the switch on with the option off.
                presentImpl?(textAlertController(context: context, title: strings.recordingHD, text: strings.recordingHDAlertText, actions: [
                    TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {
                        let _ = hdConfirmationPending.swap(false)
                        version.set(0)
                    }),
                    TextAlertAction(type: .defaultAction, title: strings.recordingHDAlertTurnOn, action: {
                        let _ = hdConfirmationPending.swap(false)
                        TelepathFlags.roundVideoHD = true
                        version.set(0)
                    })
                ], dismissOnOutsideTap: false))
            } else {
                TelepathFlags.roundVideoHD = false
            }
        case .force60FPS:
            TelepathFlags.roundVideoForce60FPS = value
        case .force05Zoom:
            TelepathFlags.roundVideoForce05Zoom = value
        case .keepMusic:
            let _ = updateMediaInputSettingsInteractively(accountManager: accountManager, {
                return $0.withUpdatedPauseMusicOnRecording(!value)
            }).startStandalone()
        case .rememberPlayback:
            TelepathFlags.rememberVoicePlayback = value
        case .customPitch:
            TelepathFlags.customVoicePitchEnabled = value
        case .autoTune:
            TelepathFlags.voiceAutoTuneEnabled = value
        case .hearYourself:
            if value {
                soundcheck.start()
            } else {
                soundcheck.stop()
            }
            soundcheckActive.set(soundcheck.isActive)
        case .showOrigin:
            TelepathFlags.showVoiceOrigin = value
        default:
            break
        }
        version.set(0)
    }, select: { id in
        let strings = TelepathStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
        switch id {
        case .microphone:
            let settings = currentMediaInputSettings.with { $0 }
            recordingInputDiscovery.set((telepathAvailableRecordingInputDevices(audioSession: context.sharedContext.mediaManager.audioSession)
            |> timeout(1.0, queue: .mainQueue(), alternate: .single([]))
            |> deliverOnMainQueue).startStrict(next: { devices in
                var options: [TelepathRecordingInputOption] = [
                    TelepathRecordingInputOption(input: .automatic, deviceId: nil, deviceName: nil, title: strings.recordingMicrophoneAutomatic),
                    TelepathRecordingInputOption(input: .builtIn, deviceId: nil, deviceName: nil, title: strings.recordingMicrophoneBuiltIn),
                    TelepathRecordingInputOption(input: .external, deviceId: nil, deviceName: nil, title: strings.recordingMicrophoneExternal)
                ]
                for device in devices {
                    options.append(TelepathRecordingInputOption(input: .device, deviceId: device.id, deviceName: device.name, title: device.name))
                }
                // the remembered device stays offered while it is not connected.
                if settings.recordingInput == .device, let deviceId = settings.recordingInputDeviceId, !devices.contains(where: { $0.id == deviceId }) {
                    let name = settings.recordingInputDeviceName ?? strings.recordingMicrophoneDevice
                    options.append(TelepathRecordingInputOption(input: .device, deviceId: deviceId, deviceName: settings.recordingInputDeviceName, title: strings.recordingMicrophoneUnavailable(name)))
                }
                presentPickerImpl?(.microphone, options.map { option in
                    let isSelected = settings.recordingInput == option.input && (option.input != .device || settings.recordingInputDeviceId == option.deviceId)
                    return TelepathPickerOption(title: option.title, isSelected: isSelected, action: {
                        let _ = updateMediaInputSettingsInteractively(accountManager: accountManager, {
                            return $0.withUpdatedRecordingInput(option.input, deviceId: option.deviceId, deviceName: option.deviceName)
                        }).startStandalone()
                    })
                })
            }))
        case .autoTuneScale:
            let current = TelepathFlags.voiceAutoTuneScale
            presentPickerImpl?(.autoTuneScale, (0 ... 2).map { scale in
                return TelepathPickerOption(title: telepathAutoTuneScaleTitle(Int32(scale), strings: strings), isSelected: Int32(scale) == current, action: {
                    TelepathFlags.voiceAutoTuneScale = Int32(scale)
                })
            })
        case .spoofVoiceOrigin:
            let current = TelepathFlags.voiceOriginTargetId
            presentPickerImpl?(.spoofVoiceOrigin, TelepathVoiceOrigin.allCases.map { origin in
                return TelepathPickerOption(title: telepathVoiceSpoofTitle(origin, strings: strings), isSelected: origin.rawValue == current, action: {
                    TelepathFlags.voiceOriginTargetId = origin.rawValue
                })
            })
        case .spoofRoundVideoOrigin:
            let current = TelepathFlags.roundVideoOriginTargetId
            presentPickerImpl?(.spoofRoundVideoOrigin, TelepathRoundVideoSpoof.allCases.map { origin in
                return TelepathPickerOption(title: telepathRoundVideoSpoofTitle(origin, strings: strings), isSelected: origin.rawValue == current, action: {
                    TelepathFlags.roundVideoOriginTargetId = origin.rawValue
                })
            })
        default:
            break
        }
    }, updateValue: { id, value in
        switch id {
        case .pitch:
            TelepathFlags.voicePitch = value
        case .autoTuneKey:
            TelepathFlags.voiceAutoTuneKey = value
        case .autoTuneStrength:
            TelepathFlags.voiceAutoTuneStrength = value
        default:
            break
        }
    })

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, version.get(), flagsUpdated, mediaInputSettingsSignal, soundcheckActive.get())
    |> map { presentationData, _, _, mediaInputSettings, hearYourself -> (ItemListControllerState, (ItemListNodeState, TelepathRecordingArguments)) in
        let _ = currentMediaInputSettings.swap(mediaInputSettings)
        let strings = TelepathStrings(presentationData.strings)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.recordingTitle), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = telepathRecordingEntries(strings: strings, mediaInputSettings: mediaInputSettings, hearYourself: hearYourself, hdConfirmationPending: hdConfirmationPending.with { $0 })
        let scrollToItem = focus?.update(rows: entries.map { $0.id.deepLink })
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: scrollToItem, animateChanges: true)
        return (controllerState, (listState, arguments))
    }
    |> afterDisposed {
        Queue.mainQueue().async {
            soundcheck.stop()
            soundcheckInputDisposable.dispose()
            recordingInputDiscovery.dispose()
        }
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    presentPickerImpl = { [weak controller] id, options in
        guard let controller, let sourceNode = controller.itemNode(forTag: TelepathRecordingRowTag(id: id.rawValue)) as? ItemListDisclosureItemNode else {
            return
        }
        telepathPresentPicker(context: context, controller: controller, sourceNode: sourceNode, options: options)
    }
    focus?.install(in: controller, context: context)
    return controller
}

// MARK: - Hear yourself

/// "hear yourself": plays the microphone straight back through the voice effects a recording applies, so custom pitch
/// and autotune can be tuned by ear. it takes the session as a recording does, so the picked recording microphone is the
/// one heard, and reads the effects on every buffer, so a moved slider is heard at once. playback goes to the receiver,
/// or to headphones when connected: the loudspeaker would feed back into the microphone.
private final class TelepathVoiceSoundcheck {
    private let audioSession: ManagedAudioSession
    private let queue = Queue(name: "telepath.voice-soundcheck")

    private var sessionDisposable: Disposable?
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var generation: Int = 0

    private(set) var isActive = false

    init(audioSession: ManagedAudioSession) {
        self.audioSession = audioSession
    }

    deinit {
        self.sessionDisposable?.dispose()
        let engine = self.engine
        let player = self.player
        self.queue.async {
            TelepathVoiceSoundcheck.teardown(engine: engine, player: player)
        }
    }

    func start() {
        if self.isActive {
            return
        }
        self.isActive = true
        self.generation += 1
        let generation = self.generation
        let queue = self.queue
        // `speaker: true` without mixing keeps playAndRecord's own route (the receiver, or headphones): `speaker:
        // false` overrides the output to the loudspeaker, and a mixing record session defaults to it.
        self.sessionDisposable = self.audioSession.push(audioSessionType: .record(speaker: true, video: false, withOthers: false), activate: { [weak self] _ in
            queue.async {
                guard let self, self.isActive, self.generation == generation else {
                    return
                }
                self.startEngine()
            }
        }, deactivate: { [weak self] _ in
            return Signal { subscriber in
                queue.async {
                    self?.stopEngine()
                    subscriber.putCompletion()
                }
                return EmptyDisposable
            }
        })
    }

    func stop() {
        if !self.isActive {
            return
        }
        self.isActive = false
        self.generation += 1
        self.queue.async { [weak self] in
            self?.stopEngine()
        }
        let disposable = self.sessionDisposable
        self.sessionDisposable = nil
        disposable?.dispose()
    }

    /// takes the session again, so a newly picked microphone is applied.
    func restart() {
        guard self.isActive else {
            return
        }
        self.stop()
        self.start()
    }

    private func startEngine() {
        self.stopEngine()

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0, let monoFormat = AVAudioFormat(standardFormatWithSampleRate: inputFormat.sampleRate, channels: 1) else {
            return
        }
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: monoFormat)

        let processor = TelepathPitchProcessor()
        let sampleRate = Int(inputFormat.sampleRate)
        // a box, not a captured var: the tap block may be sendable, where mutating a captured var does not compile.
        let scratchBox = TelepathRecordingScratchBuffer()
        // buffers waiting to be played: a playback clock slightly slower than the input would let the delay grow
        // without bound, so past a few buffers one is dropped.
        let pending = Atomic<Int>(value: 0)

        input.installTap(onBus: 0, bufferSize: 512, format: inputFormat) { [weak player] buffer, _ in
            guard let player, let source = buffer.floatChannelData?[0] else {
                return
            }
            let frameCount = Int(buffer.frameLength)
            if frameCount == 0 {
                return
            }
            if pending.with({ $0 }) > 4 {
                return
            }
            if scratchBox.samples.count < frameCount {
                scratchBox.samples = [Int16](repeating: 0, count: frameCount)
            }
            scratchBox.samples.withUnsafeMutableBufferPointer { samples in
                guard let base = samples.baseAddress else {
                    return
                }
                for i in 0 ..< frameCount {
                    base[i] = Int16(max(-1.0, min(1.0, source[i])) * 32767.0)
                }
                processor.process(
                    samples: base,
                    frameCount: frameCount,
                    channels: 1,
                    sampleRate: sampleRate,
                    pitch: TelepathFlags.effectiveVoicePitch,
                    autoTuneKey: TelepathFlags.voiceAutoTuneKey,
                    autoTuneScale: TelepathFlags.voiceAutoTuneScale,
                    autoTuneStrength: TelepathFlags.effectiveVoiceAutoTuneStrength
                )
            }
            guard let output = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: AVAudioFrameCount(frameCount)), let destination = output.floatChannelData?[0] else {
                return
            }
            output.frameLength = AVAudioFrameCount(frameCount)
            for i in 0 ..< frameCount {
                destination[i] = Float(scratchBox.samples[i]) / 32768.0
            }
            let _ = pending.modify { $0 + 1 }
            player.scheduleBuffer(output, completionHandler: {
                let _ = pending.modify { max(0, $0 - 1) }
            })
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            return
        }
        player.play()
        self.engine = engine
        self.player = player
    }

    private func stopEngine() {
        let engine = self.engine
        let player = self.player
        self.engine = nil
        self.player = nil
        TelepathVoiceSoundcheck.teardown(engine: engine, player: player)
    }

    private static func teardown(engine: AVAudioEngine?, player: AVAudioPlayerNode?) {
        guard let engine else {
            return
        }
        engine.inputNode.removeTap(onBus: 0)
        player?.stop()
        engine.stop()
    }
}

// MARK: - Slider row

/// a row with a title, the value on the right and a slider under them.
private final class TelepathRecordingSliderItem: ListViewItem, ItemListItem {
    let theme: PresentationTheme
    let systemStyle: ItemListSystemStyle
    let title: String
    let value: Int32
    let range: ClosedRange<CGFloat>
    let formatValue: (Int32) -> String
    let sectionId: ItemListSectionId
    let updated: (Int32) -> Void
    let tag: ItemListItemTag? = nil

    init(theme: PresentationTheme, systemStyle: ItemListSystemStyle = .glass, title: String, value: Int32, range: ClosedRange<CGFloat>, formatValue: @escaping (Int32) -> String, sectionId: ItemListSectionId, updated: @escaping (Int32) -> Void) {
        self.theme = theme
        self.systemStyle = systemStyle
        self.title = title
        self.value = value
        self.range = range
        self.formatValue = formatValue
        self.sectionId = sectionId
        self.updated = updated
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = TelepathRecordingSliderItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            if let nodeValue = node() as? TelepathRecordingSliderItemNode {
                let makeLayout = nodeValue.asyncLayout()
                async {
                    let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                    Queue.mainQueue().async {
                        completion(layout, { _ in apply() })
                    }
                }
            }
        }
    }
}

private final class TelepathRecordingSliderItemNode: ListViewItemNode {
    private let backgroundNode: ASDisplayNode
    private let topStripeNode: ASDisplayNode
    private let bottomStripeNode: ASDisplayNode
    private let maskNode: ASImageNode
    private let titleNode: TextNode
    private let valueNode: TextNode
    private let slider = ComponentView<Empty>()

    private var item: TelepathRecordingSliderItem?
    // a drag reports every point it passes; only a change of the whole value goes to `updated`, and while the stored
    // value is the one the finger produced, the thumb stays where the finger put it.
    private var userSliderValue: CGFloat?
    private var lastReportedValue: Int32?
    private var labelLayoutParams: ListViewItemLayoutParams?

    init() {
        self.backgroundNode = ASDisplayNode()
        self.backgroundNode.isLayerBacked = true
        self.topStripeNode = ASDisplayNode()
        self.topStripeNode.isLayerBacked = true
        self.bottomStripeNode = ASDisplayNode()
        self.bottomStripeNode.isLayerBacked = true
        self.maskNode = ASImageNode()
        self.titleNode = TextNode()
        self.titleNode.isUserInteractionEnabled = false
        self.valueNode = TextNode()
        self.valueNode.isUserInteractionEnabled = false

        super.init(layerBacked: false)

        self.addSubnode(self.titleNode)
        self.addSubnode(self.valueNode)
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.4)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }

    /// lays the value label out for `value` at once, with the geometry of the last layout.
    private func applyDisplayedValue(_ value: Int32) {
        guard let item = self.item, let params = self.labelLayoutParams else {
            return
        }
        let (valueLayout, valueApply) = TextNode.asyncLayout(self.valueNode)(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.formatValue(value), font: Font.regular(17.0), textColor: item.theme.list.itemSecondaryTextColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end, constrainedSize: CGSize(width: params.width, height: .greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))
        let _ = valueApply()
        self.valueNode.frame = CGRect(origin: CGPoint(x: params.width - params.rightInset - 16.0 - valueLayout.size.width, y: 14.0), size: valueLayout.size)
    }

    func asyncLayout() -> (_ item: TelepathRecordingSliderItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        let makeTitleLayout = TextNode.asyncLayout(self.titleNode)
        let makeValueLayout = TextNode.asyncLayout(self.valueNode)

        return { [weak self] item, params, neighbors in
            let leftInset: CGFloat = 16.0 + params.leftInset
            let value = max(Int32(item.range.lowerBound), min(Int32(item.range.upperBound), item.value))

            let (titleLayout, titleApply) = makeTitleLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.title, font: Font.regular(17.0), textColor: item.theme.list.itemPrimaryTextColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end, constrainedSize: CGSize(width: params.width, height: .greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))
            let (valueLayout, valueApply) = makeValueLayout(TextNodeLayoutArguments(attributedString: NSAttributedString(string: item.formatValue(value), font: Font.regular(17.0), textColor: item.theme.list.itemSecondaryTextColor), backgroundColor: nil, maximumNumberOfLines: 1, truncationType: .end, constrainedSize: CGSize(width: params.width, height: .greatestFiniteMagnitude), alignment: .natural, cutout: nil, insets: UIEdgeInsets()))

            let contentSize = CGSize(width: params.width, height: 88.0)
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let separatorHeight = UIScreenPixel
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)
            let layoutSize = layout.size

            return (layout, { [weak self] in
                guard let strongSelf = self else {
                    return
                }
                strongSelf.item = item

                strongSelf.backgroundNode.backgroundColor = item.theme.list.itemBlocksBackgroundColor
                strongSelf.topStripeNode.backgroundColor = item.theme.list.itemBlocksSeparatorColor
                strongSelf.bottomStripeNode.backgroundColor = item.theme.list.itemBlocksSeparatorColor
                if strongSelf.backgroundNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.backgroundNode, at: 0)
                }
                if strongSelf.topStripeNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.topStripeNode, at: 1)
                }
                if strongSelf.bottomStripeNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.bottomStripeNode, at: 2)
                }
                if strongSelf.maskNode.supernode == nil {
                    strongSelf.insertSubnode(strongSelf.maskNode, at: 3)
                }

                let hasCorners = itemListHasRoundedBlockLayout(params)
                var hasTopCorners = false
                var hasBottomCorners = false
                switch neighbors.top {
                case .sameSection(false):
                    strongSelf.topStripeNode.isHidden = true
                default:
                    hasTopCorners = true
                    strongSelf.topStripeNode.isHidden = hasCorners
                }
                switch neighbors.bottom {
                case .sameSection(false):
                    strongSelf.bottomStripeNode.isHidden = false
                default:
                    hasBottomCorners = true
                    strongSelf.bottomStripeNode.isHidden = hasCorners
                }
                strongSelf.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(item.theme, top: hasTopCorners, bottom: hasBottomCorners, glass: item.systemStyle == .glass) : nil
                strongSelf.backgroundNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: params.width, height: contentSize.height + min(insets.top, separatorHeight) + min(insets.bottom, separatorHeight)))
                strongSelf.maskNode.frame = strongSelf.backgroundNode.frame.inset(by: UIEdgeInsets(top: 0.0, left: params.leftInset, bottom: 0.0, right: params.rightInset))
                strongSelf.topStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: -min(insets.top, separatorHeight)), size: CGSize(width: layoutSize.width, height: separatorHeight))
                strongSelf.bottomStripeNode.frame = CGRect(origin: CGPoint(x: 0.0, y: contentSize.height), size: CGSize(width: layoutSize.width, height: separatorHeight))

                let _ = titleApply()
                let _ = valueApply()
                strongSelf.titleNode.frame = CGRect(origin: CGPoint(x: leftInset, y: 14.0), size: titleLayout.size)
                strongSelf.valueNode.frame = CGRect(origin: CGPoint(x: params.width - params.rightInset - 16.0 - valueLayout.size.width, y: 14.0), size: valueLayout.size)

                // an outside change moves the thumb; a rebuild that has not caught up with the finger yet does not.
                let awaitsReportedValue = strongSelf.lastReportedValue != nil && strongSelf.lastReportedValue != value
                if !awaitsReportedValue, let userSliderValue = strongSelf.userSliderValue, Int32(max(item.range.lowerBound, min(item.range.upperBound, userSliderValue.rounded()))) != value {
                    strongSelf.userSliderValue = nil
                }
                let sliderContent: SliderComponent.Content = .continuous(SliderComponent.Continuous(
                    value: strongSelf.userSliderValue ?? CGFloat(value),
                    range: item.range,
                    valueUpdated: { [weak self] newValue in
                        guard let self, let item = self.item else {
                            return
                        }
                        self.userSliderValue = newValue
                        let roundedValue = Int32(max(item.range.lowerBound, min(item.range.upperBound, newValue.rounded())))
                        if roundedValue != (self.lastReportedValue ?? item.value) {
                            self.lastReportedValue = roundedValue
                            self.applyDisplayedValue(roundedValue)
                            item.updated(roundedValue)
                        }
                    }
                ))
                if strongSelf.lastReportedValue == value {
                    strongSelf.lastReportedValue = nil
                }

                let sliderSize = strongSelf.slider.update(
                    transition: .immediate,
                    component: AnyComponent(
                        SliderComponent(
                            content: sliderContent,
                            useNative: true,
                            trackBackgroundColor: item.theme.list.itemSwitchColors.frameColor,
                            trackForegroundColor: item.theme.list.itemAccentColor
                        )
                    ),
                    environment: {},
                    containerSize: CGSize(width: params.width - params.leftInset - params.rightInset - 15.0 * 2.0, height: 44.0)
                )
                if let sliderView = strongSelf.slider.view {
                    if sliderView.superview == nil {
                        strongSelf.view.addSubview(sliderView)
                    }
                    sliderView.frame = CGRect(origin: CGPoint(x: params.leftInset + floorToScreenPixels((params.width - params.leftInset - params.rightInset - sliderSize.width) / 2.0), y: 44.0), size: sliderSize)
                }

                strongSelf.labelLayoutParams = params
                if let lastReportedValue = strongSelf.lastReportedValue {
                    strongSelf.applyDisplayedValue(lastReportedValue)
                }
            })
        }
    }
}

private final class TelepathRecordingScratchBuffer {
    var samples: [Int16] = []
}
