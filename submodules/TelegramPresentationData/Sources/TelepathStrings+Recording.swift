import Foundation

// Telepath: the text of Settings ▸ telepath ▸ Messages ▸ Round Videos & Voice Messages, of the camera picker in chats
// and of the origin row in the menu of a voice message or round video.
extension TelepathStrings {
    public var recordingTitle: String { return self.text("Round Videos & Voice Messages", "Кружки и голосовые") }

    public var recordingCameraHeader: String { return self.text("ROUND VIDEOS", "КРУЖКИ") }
    public var recordingSelectCamera: String { return self.text("Select Camera", "Выбирать камеру") }
    public var recordingRearCameraDefault: String { return self.text("Start with Rear Camera", "Начинать с задней камеры") }
    public var recordingHD: String { return self.text("Round Video in HD", "Кружки в HD") }
    public var recordingForce60FPS: String { return self.text("Force 60 FPS", "Всегда 60 FPS") }
    public var recordingForce05Zoom: String { return self.text("Force x0.5", "Всегда x0.5") }
    public var recordingCameraInfo: String { return self.text("Select Camera asks for the front or the rear camera before each round video. 60 FPS is kept in Low Power Mode too; x0.5 films with the rear ultra-wide lens.", "«Выбирать камеру» спрашивает переднюю или заднюю камеру перед каждым кружком. 60 FPS сохраняется и в режиме энергосбережения; x0.5 снимает задней сверхширокой камерой.") }
    public var recordingHDAlertText: String { return self.text("A long recording may arrive as an ordinary video rather than a circle. That is a limit of the server, not of the app.", "Длинная запись может прийти обычным видео, а не кружком. Это ограничение сервера, а не приложения.") }
    public var recordingHDAlertTurnOn: String { return self.text("Turn On", "Включить") }

    public var recordingGeneralHeader: String { return self.text("RECORDING AND PLAYBACK", "ЗАПИСЬ И ВОСПРОИЗВЕДЕНИЕ") }
    public var recordingKeepMusic: String { return self.text("Keep Music Playing", "Не останавливать музыку") }
    public var recordingMicrophone: String { return self.text("Recording Microphone", "Микрофон для записи") }
    public var recordingMicrophoneAutomatic: String { return self.text("Automatic", "Автоматически") }
    public var recordingMicrophoneBuiltIn: String { return self.text("Built-in Microphone", "Встроенный микрофон") }
    public var recordingMicrophoneExternal: String { return self.text("Headset or External Microphone", "Гарнитура или внешний микрофон") }
    public var recordingMicrophoneDevice: String { return self.text("Specific Device", "Определённое устройство") }
    public func recordingMicrophoneUnavailable(_ name: String) -> String { return self.text("\(name) — Unavailable", "\(name) — недоступен") }
    public var recordingRememberPlayback: String { return self.text("Remember Playback Position", "Запоминать место воспроизведения") }
    public var recordingGeneralInfo: String { return self.text("Keep Music Playing records without pausing other apps' audio, as Data and Storage's switch does. With Remember Playback Position, voice messages and round videos resume where you left off. While the chosen microphone is not connected, the system picks another one.", "«Не останавливать музыку» — запись без паузы звука других приложений, как переключатель в «Данных и памяти». С «Запоминать место воспроизведения» голосовые и кружки продолжаются с того места, где вы остановились. Пока выбранный микрофон не подключён, система выбирает другой.") }

    public var recordingEffectsHeader: String { return self.text("VOICE EFFECTS", "ЭФФЕКТЫ ГОЛОСА") }
    public var recordingCustomPitch: String { return self.text("Custom Pitch", "Своя высота голоса") }
    public var recordingPitch: String { return self.text("Pitch", "Высота") }
    public var recordingPitchInfo: String { return self.text("Changes the pitch of your voice in voice messages and round videos.", "Меняет высоту вашего голоса в голосовых сообщениях и кружках.") }
    public var recordingAutoTune: String { return self.text("Autotune", "Автотюн") }
    public var recordingAutoTuneKey: String { return self.text("Autotune Key", "Тональность") }
    public var recordingAutoTuneScale: String { return self.text("Autotune Scale", "Лад") }
    public var recordingAutoTuneScaleMajor: String { return self.text("Major", "Мажор") }
    public var recordingAutoTuneScaleMinor: String { return self.text("Natural Minor", "Натуральный минор") }
    public var recordingAutoTuneScaleChromatic: String { return self.text("Chromatic", "Хроматический") }
    public var recordingAutoTuneStrength: String { return self.text("Autotune Strength", "Сила автотюна") }
    public var recordingAutoTuneInfo: String { return self.text("Tunes your voice to the chosen key and scale, after the custom pitch. At 100% notes snap fully to the scale.", "Подстраивает голос под выбранные тональность и лад, после своей высоты голоса. На 100% ноты полностью притягиваются к ладу.") }
    public var recordingHearYourself: String { return self.text("Hear Yourself", "Слышать себя") }
    public var recordingHearYourselfInfo: String { return self.text("Your voice with the effects, live, while this page is open. Best with headphones.", "Ваш голос с эффектами вживую, пока открыта эта страница. Лучше в наушниках.") }

    public var recordingOriginHeader: String { return self.text("ORIGIN", "ПРОИСХОЖДЕНИЕ") }
    public var recordingShowOrigin: String { return self.text("Show Voice Origin", "Показывать происхождение голосовых") }
    public var recordingSpoofVoiceOrigin: String { return self.text("Spoof Voice Origin", "Подменять происхождение голосовых") }
    public var recordingSpoofRoundVideoOrigin: String { return self.text("Spoof Round Video Origin", "Подменять происхождение кружков") }
    public var recordingOriginInfo: String { return self.text("The menu of a voice message or round video names the client that recorded it, read from the file. Spoofing makes your recordings read as made by the chosen client. A round video is spoofed only when recorded in one take and not trimmed.", "В меню голосового сообщения или кружка показывается клиент, записавший его, — по данным файла. Подмена делает ваши записи похожими на записанные выбранным клиентом. Кружок подменяется, только если он записан за один раз и не обрезан.") }
    public var recordingOriginOff: String { return self.text("Off", "Выключено") }
    public var recordingOriginUnknown: String { return self.text("Unknown", "Неизвестно") }
    public func recordingOriginFileName(_ client: String) -> String { return self.text("file name: \(client)", "имя файла: \(client)") }

    // The camera picker in chats.
    public var recordingRearCamera: String { return self.text("Rear Camera", "Задняя камера") }
    public var recordingFrontCamera: String { return self.text("Front Camera", "Передняя камера") }
}
