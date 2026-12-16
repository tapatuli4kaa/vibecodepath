import Foundation

// telepath: the words of the media options in settings ▸ telepath ▸ messages, the gallery's media origin row and the
// media picker's "send in sd".
extension TelepathStrings {
    public var messagesMediaSectionHeader: String { return self.text("MEDIA", "МЕДИА") }
    public var messagesShowMediaOrigin: String { return self.text("Show Media Origin", "Показывать источник медиа") }
    public var messagesShowMediaOriginInfo: String { return self.text("The menu of a photo or video in the gallery shows its data center and the app that encoded it.", "В меню фото или видео в галерее показывается его дата-центр и приложение, которое его закодировало.") }
    public var messagesSpoofMediaOrigin: String { return self.text("Spoof Media Origin", "Подмена источника медиа") }
    public var messagesSpoofMediaOriginInfo: String { return self.text("Photos you send carry the header of the chosen app, so a check of their origin names that app. Unknown matches no app.", "Отправленные фото получают заголовок выбранного приложения, и проверка источника назовёт его. «Неизвестно» не совпадает ни с одним приложением.") }
    /// the spoof media origin option that leaves the header as it is.
    public var messagesMediaOriginOff: String { return self.text("Off", "Выкл.") }
    /// the media origin row of a file whose app is not known, and the spoof option that matches no app.
    public var messagesMediaOriginUnknown: String { return self.text("Unknown", "Неизвестно") }
    public var messagesSendMediaInHighQuality: String { return self.text("Send Media in HD", "Отправлять медиа в HD") }
    public var messagesSendMediaInHighQualityInfo: String { return self.text("Every photo and video is sent in HD. The quality button in the editor still sends one in SD.", "Все фото и видео отправляются в HD. Кнопка качества в редакторе по-прежнему отправляет одно в SD.") }
    public var messagesOpenVideoFilesInGallery: String { return self.text("Video Files in Gallery", "Видеофайлы в галерее") }
    public var messagesOpenVideoFilesInGalleryInfo: String { return self.text("Videos sent as files open in the app's player, where a swipe closes them. Off: the system viewer.", "Видео, отправленные файлом, открываются в плеере приложения, где их можно закрыть свайпом. Если выключено — в системном просмотрщике.") }
    /// the media picker's send menu item while send media in hd is on.
    public var mediaPickerSendInSD: String { return self.text("Send in SD", "Отправить в SD") }
}
