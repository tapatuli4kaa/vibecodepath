import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import AlertUI
import AccountContext
import LegacyMediaPickerUI

// Telepath: an advanced theme editor. It edits every value of the theme file format
// (`encodePresentationTheme` / `makePresentationTheme(data:)`), so every colour the app reads from
// `PresentationTheme` can be changed, not only the accent and bubble colours.

// MARK: - Theme document

struct AdvancedThemeLine: Equatable {
    var level: Int
    var key: String
    var value: String?
    var path: [String]
}

enum AdvancedThemeValueKind: Equatable {
    case color
    case bool
    case choice([String])
    case other
}

private let advancedThemeChoiceSets: [[String]] = [["black", "white"], ["light", "dark"]]
private let advancedThemeHexDigits = CharacterSet(charactersIn: "0123456789abcdefABCDEF")

func advancedThemeValueKind(_ value: String) -> AdvancedThemeValueKind {
    let lowercased = value.lowercased()
    if lowercased == "clear" {
        return .color
    }
    if lowercased == "true" || lowercased == "false" {
        return .bool
    }
    for set in advancedThemeChoiceSets {
        if set.contains(lowercased) {
            return .choice(set)
        }
    }
    if value.count == 6 || value.count == 8 {
        if value.unicodeScalars.allSatisfy({ advancedThemeHexDigits.contains($0) }) {
            return .color
        }
    }
    return .other
}

func advancedThemeColor(_ value: String) -> UIColor? {
    if value.lowercased() == "clear" {
        return UIColor.clear
    }
    return UIColor(hexString: value)
}

func advancedThemeColorString(_ color: UIColor) -> String {
    var red: CGFloat = 0.0
    var green: CGFloat = 0.0
    var blue: CGFloat = 0.0
    var alpha: CGFloat = 0.0
    if !color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
        var white: CGFloat = 0.0
        if color.getWhite(&white, alpha: &alpha) {
            red = white
            green = white
            blue = white
        } else {
            return "000000"
        }
    }
    func component(_ value: CGFloat) -> UInt32 {
        return UInt32((min(1.0, max(0.0, value)) * 255.0).rounded())
    }
    let a = component(alpha)
    if a == 0 {
        return "clear"
    }
    let rgb = (component(red) << 16) | (component(green) << 8) | component(blue)
    if a < 255 {
        return String(format: "%08x", (a << 24) | rgb)
    } else {
        return String(format: "%06x", rgb)
    }
}

func parseAdvancedThemeLines(_ text: String) -> [AdvancedThemeLine] {
    var result: [AdvancedThemeLine] = []
    var stack: [String] = []
    for rawLine in text.split(whereSeparator: { $0.isNewline }) {
        let line = String(rawLine)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("//") {
            continue
        }
        guard let colonIndex = line.firstIndex(of: ":") else {
            continue
        }
        let keyPart = line[line.startIndex ..< colonIndex]
        var spaces = 0
        for c in keyPart {
            if c == " " {
                spaces += 1
            } else {
                break
            }
        }
        let level = spaces / 2
        let key = keyPart.trimmingCharacters(in: .whitespaces)
        let valuePart = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
        if stack.count > level {
            stack.removeLast(stack.count - level)
        }
        let path = stack + [key]
        if valuePart.isEmpty {
            result.append(AdvancedThemeLine(level: level, key: key, value: nil, path: path))
            stack = path
        } else {
            result.append(AdvancedThemeLine(level: level, key: key, value: valuePart, path: path))
        }
    }
    return result
}

func renderAdvancedThemeLines(_ lines: [AdvancedThemeLine]) -> String {
    var result = ""
    for line in lines {
        result.append(String(repeating: "  ", count: line.level))
        result.append(line.key)
        result.append(":")
        if let value = line.value {
            result.append(" ")
            result.append(value)
        }
        result.append("\n")
    }
    return result
}

// MARK: - Labels

// Russian names of theme keys. English names are the keys themselves, split into words.

private let advancedThemeGroupTitles: [String: String] = [
    "intro": "Экран приветствия",
    "passcode": "Код-пароль",
    "root": "Основа: навбар, таббар, поиск",
    "list": "Списки и настройки",
    "chatList": "Список чатов",
    "chat": "Чат",
    "actionSheet": "Меню действий (снизу)",
    "contextMenu": "Контекстное меню",
    "notification": "Уведомления в приложении",
    "chart": "Графики статистики"
]

private let advancedThemeGroupOrder: [String] = ["chat", "chatList", "root", "list", "actionSheet", "contextMenu", "notification", "passcode", "intro", "chart"]

private let advancedThemeWords: [String: String] = [
    "accent": "акцент",
    "accentControl": "акцентный элемент",
    "accentControlDisabled": "акцентный элемент (неактивен)",
    "accentText": "акцентный текст",
    "actionButtonsBg": "фон кнопок действий",
    "actionButtonsStroke": "обводка кнопок действий",
    "actionButtonsText": "текст кнопок действий",
    "actionControlBg": "фон кнопки действия",
    "actionControlFg": "значок кнопки действия",
    "actionSheet": "меню действий",
    "activeFill": "активная заливка",
    "activeForeground": "активный значок",
    "activeIcon": "активная иконка",
    "authorName": "имя автора",
    "background": "фон",
    "badgeBackground": "фон счётчика",
    "badgeBg": "фон счётчика",
    "badgeFill": "заливка счётчика",
    "badgeForeground": "текст счётчика",
    "badgeInactiveFill": "заливка счётчика (неактивный)",
    "badgeInactiveForeground": "текст счётчика (неактивный)",
    "badgeStroke": "обводка счётчика",
    "badgeText": "текст счётчика",
    "bar": "полоса",
    "barIconForeground": "иконки панели",
    "barNegative": "столбец (минус)",
    "barPositive": "столбец (плюс)",
    "barStrongLines": "линии панели",
    "bg": "фон",
    "bgList": "фон списка",
    "bgType": "тип фона",
    "blocksBg": "фон под блоками",
    "blocksSeparator": "разделитель блоков",
    "bottom": "низ",
    "bubble": "пузырь",
    "button": "кнопка",
    "buttonBg": "фон кнопки",
    "buttonHighlight": "нажатая кнопка",
    "buttonHighlightedBg": "фон нажатой кнопки",
    "buttonHighlightedStroke": "обводка нажатой кнопки",
    "buttonStroke": "обводка кнопки",
    "buttonText": "текст кнопки",
    "chart": "графики",
    "chat": "чат",
    "chatList": "список чатов",
    "check": "галочка",
    "checkContent": "значок галочки",
    "checkmark": "галочка",
    "clearButtonBackground": "фон кнопки очистки",
    "clearButtonForeground": "значок кнопки очистки",
    "color": "цвет",
    "color1": "цвет 1",
    "color2": "цвет 2",
    "color3": "цвет 3",
    "components": "элементы",
    "constructive": "позитивное действие",
    "content": "содержимое",
    "contextMenu": "контекстное меню",
    "control": "элемент управления",
    "controlAccent": "акцентный элемент",
    "controlSecondary": "второстепенный элемент",
    "dark": "тёмная",
    "dateFillFloat": "фон даты (плавающей)",
    "dateFillStatic": "фон даты",
    "dateText": "текст даты",
    "defaultWallpaper": "обои по умолчанию",
    "deliveryFailed": "ошибка отправки",
    "destructive": "опасное действие",
    "destructiveActionText": "текст опасного действия",
    "detailsArrow": "стрелка подробностей",
    "detailsText": "текст подробностей",
    "detailsView": "подробности",
    "dim": "затемнение",
    "disabledActionText": "текст неактивного действия",
    "disabledButton": "неактивная кнопка",
    "disabledText": "неактивный текст",
    "disclosureActions": "действия свайпа",
    "disclosureArrow": "стрелка «>»",
    "dot": "точка",
    "expanded": "развёрнутое",
    "extractedTint": "подсветка выбранного",
    "failedFg": "значок ошибки",
    "failedFill": "фон ошибки",
    "fg": "значок",
    "fileDescription": "описание файла",
    "fileDuration": "длительность файла",
    "fileTitle": "название файла",
    "foreground": "передний план",
    "frame": "рамка",
    "freeInputField": "поле ввода",
    "freeMonoIcon": "монохромная иконка",
    "freePlainInputField": "простое поле ввода",
    "freeText": "текст",
    "freeTextError": "текст ошибки",
    "freeTextSuccess": "текст успеха",
    "freeform": "свободные элементы",
    "gifsBg": "фон GIF",
    "gradientBg": "градиентный фон",
    "handle": "ручка",
    "helperLines": "вспомогательные линии",
    "highlight": "подсветка",
    "highlighted": "нажатый",
    "highlightedBg": "фон при нажатии",
    "historyNav": "кнопки прокрутки истории",
    "icon": "иконка",
    "inactive": "неактивный",
    "inactiveFill": "неактивная заливка",
    "inactiveForeground": "неактивный значок",
    "incoming": "входящие",
    "infoLinkText": "ссылка в описании",
    "infoPrimaryText": "текст описания",
    "inputBg": "фон поля ввода",
    "inputBorder": "рамка поля ввода",
    "inputButtonPanel": "панель кнопок бота",
    "inputClearButton": "кнопка очистки",
    "inputControl": "элемент поля ввода",
    "inputControl_v2": "элемент поля ввода",
    "inputFill": "заливка поля ввода",
    "inputHollowBg": "прозрачный фон поля ввода",
    "inputIcon": "иконка поля ввода",
    "inputMediaPanel": "панель стикеров и эмодзи",
    "inputPanel": "панель ввода",
    "inputPlaceholder": "подсказка в поле ввода",
    "inputPlaceholder_v2": "подсказка в поле ввода",
    "inputPlaceholderText": "текст подсказки",
    "inputStroke": "обводка поля ввода",
    "inputText": "текст в поле ввода",
    "inputText_v2": "текст в поле ввода",
    "intro": "приветствие",
    "itemBarChart": "полосы диаграммы",
    "itemBg": "фон строки",
    "itemBlocksBg": "фон строк в блоках",
    "itemHighlightedBg": "фон нажатой строки",
    "itemInputField": "поле ввода в строке",
    "itemModalBlocksBg": "фон строк в модальном окне",
    "itemSelectedBg": "фон выбранной строки",
    "itemSeparator": "разделитель строк",
    "keyboard": "клавиатура",
    "labels": "подписи",
    "linkHighlight": "подсветка ссылки",
    "linkText": "текст ссылки",
    "list": "списки",
    "mediaActiveControl": "активный элемент медиа",
    "mediaControlInnerBg": "фон кнопки медиа",
    "mediaDateAndStatusBg": "фон времени на медиа",
    "mediaDateAndStatusText": "время на медиа",
    "mediaHighlightOverlay": "подсветка медиа",
    "mediaInactiveControl": "неактивный элемент медиа",
    "mediaOverlayControl": "кнопка поверх медиа",
    "mediaPlaceholder": "заглушка медиа",
    "mediaRecordControl": "кнопка записи",
    "mediaRecordDot": "точка записи",
    "message": "сообщения",
    "messageDraftText": "текст черновика",
    "messageHighlightedText": "подсвеченный текст",
    "messageText": "текст сообщения",
    "micLevel": "уровень микрофона",
    "modalBlocksBg": "фон блоков в модальном окне",
    "modalPlainBg": "фон модального окна",
    "muteIcon": "иконка «без звука»",
    "name": "название",
    "navBar": "навигационная панель",
    "negative": "отрицательное",
    "neutral1": "нейтральный 1",
    "neutral2": "нейтральный 2",
    "notification": "уведомления",
    "onlineDot": "точка «в сети»",
    "opaqueBackground": "непрозрачный фон",
    "opaqueItemBg": "непрозрачный фон строки",
    "opaqueItemHighlightedBg": "непрозрачный фон нажатой строки",
    "opaqueItemSeparator": "непрозрачный разделитель",
    "outgoing": "исходящие",
    "outgoingCheck": "галочки прочтения",
    "pageIndicatorInactive": "неактивная точка страниц",
    "panelBg": "фон панели",
    "panelBgNoWallpaper": "фон панели без обоев",
    "panelContentControlOpaqueOverlay": "оверлей элемента (непрозрачный)",
    "panelContentControlOpaqueSelection": "выделение элемента (непрозрачное)",
    "panelContentControlVibrantOverlay": "оверлей элемента (размытый)",
    "panelContentControlVibrantSelection": "выделение элемента (размытое)",
    "panelContentOpaqueSearchOverlay": "оверлей поиска (непрозрачный)",
    "panelContentOpaqueSearchOverlayHighlight": "подсветка поиска (непрозрачная)",
    "panelContentOpaqueSearchOverlaySelected": "выбранный поиск (непрозрачный)",
    "panelContentVibrantOverlay": "оверлей (размытый)",
    "panelContentVibrantSearchOverlay": "оверлей поиска (размытый)",
    "panelContentVibrantSearchOverlayHighlight": "подсветка поиска (размытая)",
    "panelContentVibrantSearchOverlaySelected": "выбранный поиск (размытый)",
    "panelControl": "кнопки панели",
    "panelControl_v2": "кнопки панели",
    "panelControlAccent": "акцентная кнопка панели",
    "panelControlDestructive": "опасная кнопка панели",
    "panelControlDisabled": "неактивная кнопка панели",
    "panelHighlightedIcon": "выделенная иконка панели",
    "panelHighlightedIconBg": "фон выделенной иконки",
    "panelIcon": "иконка панели",
    "panelSeparator": "разделитель панели",
    "passcode": "код-пароль",
    "paymentOption": "способ оплаты",
    "pendingActivity": "индикатор отправки",
    "pendingIndicator": "индикатор ожидания",
    "pinnedArchiveAvatar": "аватар архива (закреплён)",
    "pinnedBadge": "значок закрепления",
    "pinnedItemBg": "фон закреплённого чата",
    "pinnedItemHighlightedBg": "фон нажатого закреплённого чата",
    "pinnedSearchBar": "закреплённый поиск",
    "placeholder": "заглушка",
    "placeholderText": "текст подсказки",
    "plainBg": "фон списка",
    "plainSeparator": "разделитель списка",
    "polls": "опросы",
    "positive": "положительное",
    "primary": "основной",
    "primaryText": "основной текст",
    "radioButton": "радиокнопка",
    "radioProgress": "прогресс радиокнопки",
    "radius": "радиус",
    "rangeViewFrame": "рамка выбора диапазона",
    "rangeViewMarker": "маркер диапазона",
    "reactionActiveBg": "фон своей реакции",
    "reactionActiveFg": "текст своей реакции",
    "reactionActiveMediaPlaceholder": "заглушка своей реакции",
    "reactionBadgeActiveBg": "фон счётчика реакций",
    "reactionInactiveBg": "фон реакции",
    "reactionInactiveFg": "текст реакции",
    "reactionInactiveMediaPlaceholder": "заглушка реакции",
    "regularSearchBar": "поиск",
    "root": "основа",
    "scam": "метка SCAM",
    "scrollIndicator": "полоса прокрутки",
    "searchBar": "поиск",
    "secondary": "второстепенный",
    "secondaryText": "второстепенный текст",
    "secretIcon": "иконка секретного чата",
    "secretTitle": "название секретного чата",
    "sectionHeaderBg": "фон заголовка секции",
    "sectionHeaderText": "текст заголовка секции",
    "sectionSeparator": "разделитель секций",
    "segmentedBg": "фон переключателя",
    "segmentedDivider": "разделитель переключателя",
    "segmentedFg": "выбранный сегмент",
    "segmentedText": "текст переключателя",
    "selectedIcon": "выбранная иконка",
    "selectedText": "выбранный текст",
    "selectionControl": "кружок выбора",
    "separator": "разделитель",
    "serviceMessage": "служебные сообщения",
    "shadow": "тень",
    "shareButtonBg": "фон кнопки «поделиться»",
    "shareButtonFg": "значок кнопки «поделиться»",
    "shareButtonStroke": "обводка кнопки «поделиться»",
    "standardActionText": "текст действия",
    "startButton": "кнопка «Начать»",
    "statusBar": "строка состояния",
    "stickerPlaceholder": "заглушка стикера",
    "stickerPlaceholderShimmer": "блик заглушки стикера",
    "stickersBg": "фон стикеров",
    "stickersSearchBg": "фон поиска стикеров",
    "stickersSearchControl": "кнопки поиска стикеров",
    "stickersSearchPlaceholder": "подсказка поиска стикеров",
    "stickersSearchPrimary": "текст поиска стикеров",
    "stickersSectionText": "заголовки наборов",
    "storySeen": "просмотренная история",
    "storyUnseen": "новая история",
    "storyUnseenPrivate": "новая история (близкие друзья)",
    "stroke": "обводка",
    "strongLines": "основные линии",
    "switch": "переключатель",
    "tabBar": "таббар",
    "text": "текст",
    "textHighlight": "подсветка текста",
    "textSelection": "выделение текста",
    "textSelectionKnob": "ручка выделения",
    "title": "заголовок",
    "top": "верх",
    "unpinnedArchiveAvatar": "аватар архива",
    "unreadBadgeActiveBg": "фон счётчика непрочитанных",
    "unreadBadgeActiveText": "текст счётчика непрочитанных",
    "unreadBadgeInactiveBg": "фон счётчика (без звука)",
    "unreadBadgeInactiveText": "текст счётчика (без звука)",
    "unreadBarBg": "фон «непрочитанные сообщения»",
    "unreadBarStroke": "обводка «непрочитанные сообщения»",
    "unreadBarText": "текст «непрочитанные сообщения»",
    "verifiedIconBg": "фон галочки верификации",
    "verifiedIconFg": "галочка верификации",
    "verticalOffset": "вертикальный сдвиг",
    "warning": "предупреждение",
    "withCustomWp": "с пользовательскими обоями",
    "withDefaultWp": "со стандартными обоями",
    "withWp": "с обоями",
    "withoutWp": "без обоев",
    "basedOn": "основана на",
    "animateMessageColors": "анимировать цвета сообщений",
    "navigationBar": "навигационная панель",
    "inputField": "поле ввода",
    "item": "строка",
    "fill": "заливка"
]

private let advancedThemeGroupTitlesEnglish: [String: String] = [
    "intro": "Intro Screen",
    "passcode": "Passcode",
    "root": "Basics: Navigation Bar, Tab Bar, Search",
    "list": "Lists and Settings",
    "chatList": "Chat List",
    "chat": "Chat",
    "actionSheet": "Action Sheets",
    "contextMenu": "Context Menu",
    "notification": "In-App Notifications",
    "chart": "Statistics Charts"
]

private func advancedThemeHumanize(_ key: String, russian: Bool) -> String {
    if russian, let word = advancedThemeWords[key] {
        return word
    }
    if let index = Int(key) {
        return russian ? "цвет \(index + 1)" : "color \(index + 1)"
    }
    var words: [String] = []
    var current = ""
    for c in key {
        if c.isUppercase && !current.isEmpty {
            words.append(current)
            current = ""
        }
        if c != "_" {
            current.append(c)
        }
    }
    if !current.isEmpty {
        words.append(current)
    }
    return words.map { $0.lowercased() }.joined(separator: " ")
}

private func advancedThemeCapitalized(_ string: String) -> String {
    guard let first = string.first else {
        return string
    }
    return String(first).uppercased() + string.dropFirst()
}

private func advancedThemeGroupTitle(_ group: String, russian: Bool) -> String {
    if let title = (russian ? advancedThemeGroupTitles : advancedThemeGroupTitlesEnglish)[group] {
        return title
    }
    return advancedThemeCapitalized(advancedThemeHumanize(group, russian: russian))
}

private func advancedThemeFieldTitle(path: [String], russian: Bool) -> String {
    guard let last = path.last else {
        return ""
    }
    if Int(last) != nil, path.count >= 2 {
        return advancedThemeCapitalized(advancedThemeHumanize(path[path.count - 2], russian: russian) + ", " + advancedThemeHumanize(last, russian: russian))
    }
    return advancedThemeCapitalized(advancedThemeHumanize(last, russian: russian))
}

private func advancedThemeSectionTitle(path: [String], russian: Bool) -> String {
    var components = Array(path.dropLast())
    if let last = path.last, Int(last) != nil, !components.isEmpty {
        components.removeLast()
    }
    if components.count <= 1 {
        return advancedThemeGroupTitle(components.first ?? "", russian: russian)
    }
    return components.dropFirst().map { advancedThemeCapitalized(advancedThemeHumanize($0, russian: russian)) }.joined(separator: " › ")
}

// MARK: - Model

/// The values under `defaultWallpaper`, by path, to tell whether an edit touched the wallpaper.
private func advancedThemeWallpaperValues(_ lines: [AdvancedThemeLine]) -> [String: String] {
    var result: [String: String] = [:]
    for line in lines where line.path.contains("defaultWallpaper") {
        result[line.path.joined(separator: ".")] = line.value ?? ""
    }
    return result
}

private final class AdvancedThemeEditorModel {
    let baseTheme: PresentationTheme
    private let initialLines: [AdvancedThemeLine]
    private let initialWallpaperValues: [String: String]
    private(set) var lines: [AdvancedThemeLine]
    private(set) var theme: PresentationTheme
    /// Bumped only when the theme itself changes, so the preview is rebuilt only then.
    private(set) var themeVersion: Int = 0
    /// Derived from `lines`; recomputed when they change, not on every list rebuild.
    private(set) var groups: [(String, Int)] = []
    private(set) var palette: [(String, Int)] = []
    private var undoStack: [[AdvancedThemeLine]] = []
    private var versionValue: Int = 0
    let version = ValuePromise<Int>(0, ignoreRepeated: true)
    var searchQuery: String = ""
    var onThemeUpdated: ((PresentationTheme) -> Void)?
    /// The colour picker on screen, so that a second tap cannot open another one over it.
    weak var activePicker: UIViewController?
    private var pendingApply: DispatchWorkItem?
    private var pendingValue: (value: String, indices: [Int])?

    init?(theme: PresentationTheme) {
        guard let text = encodePresentationTheme(theme) else {
            return nil
        }
        self.baseTheme = theme
        let lines = parseAdvancedThemeLines(text)
        self.initialLines = lines
        self.initialWallpaperValues = advancedThemeWallpaperValues(lines)
        self.lines = lines
        self.theme = theme
        self.updateDerived()
    }

    var canUndo: Bool {
        return !self.undoStack.isEmpty
    }

    var text: String {
        return renderAdvancedThemeLines(self.lines)
    }

    private func bump() {
        self.versionValue += 1
        self.version.set(self.versionValue)
    }

    func pushUndo(_ lines: [AdvancedThemeLine]) {
        self.undoStack.append(lines)
        if self.undoStack.count > 100 {
            self.undoStack.removeFirst()
        }
    }

    @discardableResult
    func apply(lines: [AdvancedThemeLine], recordUndo: Bool) -> Bool {
        let text = renderAdvancedThemeLines(lines)
        guard let data = text.data(using: .utf8), let decoded = makePresentationTheme(data: data) else {
            return false
        }
        let wallpaperChanged = advancedThemeWallpaperValues(lines) != self.initialWallpaperValues
        let updatedTheme = decoded.withUpdated(name: nil, defaultWallpaper: wallpaperChanged ? decoded.chat.defaultWallpaper : self.baseTheme.chat.defaultWallpaper)
        if recordUndo {
            self.pushUndo(self.lines)
        }
        self.lines = lines
        self.theme = updatedTheme
        self.themeVersion += 1
        self.updateDerived()
        self.onThemeUpdated?(updatedTheme)
        self.bump()
        return true
    }

    /// Sets `value` at every line of `indices` in one change.
    @discardableResult
    func setValue(_ value: String, at indices: [Int]) -> Bool {
        self.cancelPending()
        var lines = self.lines
        for index in indices {
            guard index >= 0 && index < lines.count else {
                return false
            }
            lines[index].value = value
        }
        return self.apply(lines: lines, recordUndo: false)
    }

    /// For a picker drag: coalesces rapid changes into one apply shortly after the last.
    func setValueDeferred(_ value: String, at indices: [Int]) {
        self.pendingApply?.cancel()
        self.pendingValue = (value, indices)
        let item = DispatchWorkItem { [weak self] in
            self?.flushPending()
        }
        self.pendingApply = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }

    /// Applies a deferred change now, if one is waiting.
    func flushPending() {
        self.pendingApply?.cancel()
        self.pendingApply = nil
        if let pending = self.pendingValue {
            self.pendingValue = nil
            self.setValue(pending.value, at: pending.indices)
        }
    }

    private func cancelPending() {
        self.pendingApply?.cancel()
        self.pendingApply = nil
        self.pendingValue = nil
    }

    func value(at index: Int) -> String? {
        guard index >= 0 && index < self.lines.count else {
            return nil
        }
        return self.lines[index].value
    }

    /// The lines that hold the colour `value` now.
    func indices(ofColor value: String) -> [Int] {
        let comparable = value.lowercased()
        return self.lines.indices.filter { self.lines[$0].value?.lowercased() == comparable }
    }

    func undo() {
        self.cancelPending()
        guard let previous = self.undoStack.popLast() else {
            return
        }
        self.apply(lines: previous, recordUndo: false)
    }

    func reset() {
        self.cancelPending()
        self.apply(lines: self.initialLines, recordUndo: true)
    }

    func load(text: String) -> Bool {
        let lines = parseAdvancedThemeLines(text)
        if lines.isEmpty {
            return false
        }
        self.cancelPending()
        return self.apply(lines: lines, recordUndo: true)
    }

    func refresh() {
        self.bump()
    }

    private func updateDerived() {
        var groupCounts: [String: Int] = [:]
        var groupOrder: [String] = []
        var paletteCounts: [String: Int] = [:]
        var paletteOrder: [String] = []
        for line in self.lines {
            guard let value = line.value else {
                continue
            }
            let kind = advancedThemeValueKind(value)
            if case .other = kind {
                continue
            }
            if line.path.count > 1, let group = line.path.first {
                if groupCounts[group] == nil {
                    groupOrder.append(group)
                }
                groupCounts[group, default: 0] += 1
            }
            if case .color = kind {
                let key = value.lowercased()
                if key != "clear" {
                    if paletteCounts[key] == nil {
                        paletteOrder.append(key)
                    }
                    paletteCounts[key, default: 0] += 1
                }
            }
        }
        let sortedGroups = groupOrder.sorted { lhs, rhs in
            let lhsIndex = advancedThemeGroupOrder.firstIndex(of: lhs) ?? Int.max
            let rhsIndex = advancedThemeGroupOrder.firstIndex(of: rhs) ?? Int.max
            return lhsIndex < rhsIndex
        }
        self.groups = sortedGroups.map { ($0, groupCounts[$0] ?? 0) }

        let sortedPalette = paletteOrder.enumerated().sorted { lhs, rhs in
            let lhsCount = paletteCounts[lhs.element] ?? 0
            let rhsCount = paletteCounts[rhs.element] ?? 0
            if lhsCount != rhsCount {
                return lhsCount > rhsCount
            }
            return lhs.offset < rhs.offset
        }
        self.palette = sortedPalette.prefix(40).map { ($0.element, paletteCounts[$0.element] ?? 0) }
    }

    func valueIndex(forTopLevelKey key: String) -> Int? {
        return self.lines.firstIndex(where: { $0.path == [key] && $0.value != nil })
    }
}

// MARK: - Swatch

private func advancedThemeSwatchImage(_ color: UIColor, borderColor: UIColor) -> UIImage? {
    let size = CGSize(width: 28.0, height: 28.0)
    return generateImage(size, rotatedContext: { size, context in
        let bounds = CGRect(origin: CGPoint(), size: size)
        context.clear(bounds)
        let path = UIBezierPath(roundedRect: bounds.insetBy(dx: 1.0, dy: 1.0), cornerRadius: 7.0)
        context.saveGState()
        context.addPath(path.cgPath)
        context.clip()
        if color.alpha < 1.0 {
            context.setFillColor(UIColor.white.cgColor)
            context.fill(bounds)
            context.setFillColor(UIColor(rgb: 0xcccccc).cgColor)
            let cell: CGFloat = 7.0
            var y: CGFloat = 0.0
            var row = 0
            while y < size.height {
                var x: CGFloat = (row % 2 == 0) ? 0.0 : cell
                while x < size.width {
                    context.fill(CGRect(x: x, y: y, width: cell, height: cell))
                    x += cell * 2.0
                }
                y += cell
                row += 1
            }
        }
        context.setFillColor(color.cgColor)
        context.fill(bounds)
        context.restoreGState()
        context.addPath(path.cgPath)
        context.setStrokeColor(borderColor.cgColor)
        context.setLineWidth(1.0)
        context.strokePath()
    })
}

// MARK: - Entries

private enum AdvancedThemeEditorAction: Equatable {
    case openGroup(String)
    case undo
    case reset
    case importFile
    case exportFile
    case sendToSavedMessages
}

private final class AdvancedThemeEditorArguments {
    let context: AccountContext
    let perform: (AdvancedThemeEditorAction) -> Void
    let editColor: (Int) -> Void
    let setBool: (Int, Bool) -> Void
    let cycleChoice: (Int) -> Void
    let updateSearch: (String) -> Void
    let editPaletteColor: (String) -> Void

    init(context: AccountContext, perform: @escaping (AdvancedThemeEditorAction) -> Void, editColor: @escaping (Int) -> Void, setBool: @escaping (Int, Bool) -> Void, cycleChoice: @escaping (Int) -> Void, updateSearch: @escaping (String) -> Void, editPaletteColor: @escaping (String) -> Void) {
        self.context = context
        self.perform = perform
        self.editColor = editColor
        self.setBool = setBool
        self.cycleChoice = cycleChoice
        self.updateSearch = updateSearch
        self.editPaletteColor = editPaletteColor
    }
}

private enum AdvancedThemeEditorEntryKind: Equatable {
    case preview(PresentationTheme, Int)
    case header(String)
    case info(String)
    case action(String, Bool, AdvancedThemeEditorAction)
    case disclosure(String, String, AdvancedThemeEditorAction)
    case color(Int, String, String, String)
    case toggle(Int, String, Bool)
    case choice(Int, String, String)
    case search(String, String)
    case palette(String, String)

    static func ==(lhs: AdvancedThemeEditorEntryKind, rhs: AdvancedThemeEditorEntryKind) -> Bool {
        switch lhs {
        case let .preview(lhsTheme, lhsVersion):
            if case let .preview(rhsTheme, rhsVersion) = rhs, lhsTheme === rhsTheme, lhsVersion == rhsVersion {
                return true
            }
            return false
        case let .header(lhsText):
            if case let .header(rhsText) = rhs, lhsText == rhsText {
                return true
            }
            return false
        case let .info(lhsText):
            if case let .info(rhsText) = rhs, lhsText == rhsText {
                return true
            }
            return false
        case let .action(lhsTitle, lhsDestructive, lhsAction):
            if case let .action(rhsTitle, rhsDestructive, rhsAction) = rhs, lhsTitle == rhsTitle, lhsDestructive == rhsDestructive, lhsAction == rhsAction {
                return true
            }
            return false
        case let .disclosure(lhsTitle, lhsLabel, lhsAction):
            if case let .disclosure(rhsTitle, rhsLabel, rhsAction) = rhs, lhsTitle == rhsTitle, lhsLabel == rhsLabel, lhsAction == rhsAction {
                return true
            }
            return false
        case let .color(lhsIndex, lhsTitle, lhsDetail, lhsValue):
            if case let .color(rhsIndex, rhsTitle, rhsDetail, rhsValue) = rhs, lhsIndex == rhsIndex, lhsTitle == rhsTitle, lhsDetail == rhsDetail, lhsValue == rhsValue {
                return true
            }
            return false
        case let .toggle(lhsIndex, lhsTitle, lhsValue):
            if case let .toggle(rhsIndex, rhsTitle, rhsValue) = rhs, lhsIndex == rhsIndex, lhsTitle == rhsTitle, lhsValue == rhsValue {
                return true
            }
            return false
        case let .choice(lhsIndex, lhsTitle, lhsValue):
            if case let .choice(rhsIndex, rhsTitle, rhsValue) = rhs, lhsIndex == rhsIndex, lhsTitle == rhsTitle, lhsValue == rhsValue {
                return true
            }
            return false
        case let .search(lhsQuery, lhsPlaceholder):
            if case let .search(rhsQuery, rhsPlaceholder) = rhs, lhsQuery == rhsQuery, lhsPlaceholder == rhsPlaceholder {
                return true
            }
            return false
        case let .palette(lhsValue, lhsDetail):
            if case let .palette(rhsValue, rhsDetail) = rhs, lhsValue == rhsValue, lhsDetail == rhsDetail {
                return true
            }
            return false
        }
    }
}

private struct AdvancedThemeEditorEntry: ItemListNodeEntry {
    let stableId: Int
    let sectionId: Int32
    let kind: AdvancedThemeEditorEntryKind

    var section: ItemListSectionId {
        return self.sectionId
    }

    static func ==(lhs: AdvancedThemeEditorEntry, rhs: AdvancedThemeEditorEntry) -> Bool {
        return lhs.stableId == rhs.stableId && lhs.sectionId == rhs.sectionId && lhs.kind == rhs.kind
    }

    static func <(lhs: AdvancedThemeEditorEntry, rhs: AdvancedThemeEditorEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AdvancedThemeEditorArguments
        switch self.kind {
        case let .preview(theme, _):
            let fullPresentationData = arguments.context.sharedContext.currentPresentationData.with { $0 }
            let strings = fullPresentationData.strings
            let telepathStrings = TelepathStrings(strings)
            return ThemeSettingsChatPreviewItem(context: arguments.context, systemStyle: .glass, theme: fullPresentationData.theme, componentTheme: theme, strings: strings, sectionId: self.section, fontSize: fullPresentationData.chatFontSize, chatBubbleCorners: fullPresentationData.chatBubbleCorners, wallpaper: theme.chat.defaultWallpaper, dateTimeFormat: fullPresentationData.dateTimeFormat, nameDisplayOrder: fullPresentationData.nameDisplayOrder, messageItems: [
                ChatPreviewMessageItem(outgoing: false, reply: ("Telepath", telepathStrings.themeEditorPreviewReplyText), text: telepathStrings.themeEditorPreviewIncoming, nameColor: .preset(.blue), backgroundEmojiId: nil),
                ChatPreviewMessageItem(outgoing: true, reply: nil, text: telepathStrings.themeEditorPreviewOutgoing, nameColor: .preset(.blue), backgroundEmojiId: nil)
            ])
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .action(title, destructive, action):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: destructive ? .destructive : .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.perform(action)
            })
        case let .disclosure(title, label, action):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.perform(action)
            })
        case let .color(index, title, detail, value):
            let color = advancedThemeColor(value) ?? UIColor.clear
            let swatch = advancedThemeSwatchImage(color, borderColor: presentationData.theme.list.itemPlainSeparatorColor) ?? UIImage()
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", labelStyle: .image(image: swatch, size: CGSize(width: 28.0, height: 28.0)), additionalDetailLabel: detail, additionalDetailLabelMaximumNumberOfLines: 3, sectionId: self.section, style: .blocks, action: {
                arguments.editColor(index)
            })
        case let .toggle(index, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { updatedValue in
                arguments.setBool(index, updatedValue)
            })
        case let .choice(index, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, sectionId: self.section, style: .blocks, disclosureStyle: .optionArrows, action: {
                arguments.cycleChoice(index)
            })
        case let .search(query, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: query, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), clearType: .always, sectionId: self.section, textUpdated: { value in
                arguments.updateSearch(value)
            }, action: {})
        case let .palette(value, detail):
            let color = advancedThemeColor(value) ?? UIColor.clear
            let swatch = advancedThemeSwatchImage(color, borderColor: presentationData.theme.list.itemPlainSeparatorColor) ?? UIImage()
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: "#\(value)", label: "", labelStyle: .image(image: swatch, size: CGSize(width: 28.0, height: 28.0)), additionalDetailLabel: detail, sectionId: self.section, style: .blocks, action: {
                arguments.editPaletteColor(value)
            })
        }
    }
}

private func advancedThemeFieldEntries(model: AdvancedThemeEditorModel, strings: TelepathStrings, filter: (AdvancedThemeLine) -> Bool, firstSectionId: Int32, limit: Int, showPath: Bool) -> [AdvancedThemeEditorEntry] {
    // Entries must be strictly ascending by stable id: a header takes the even id before its first
    // row, a row the odd id of its line, so both stay stable while values change.
    let baseId = 100000
    let russian = strings.isRussian
    var entries: [AdvancedThemeEditorEntry] = []
    var sectionId = firstSectionId - 1
    var currentSectionTitle: String?
    var count = 0
    for (index, line) in model.lines.enumerated() {
        guard let value = line.value, line.path.count > 1, filter(line) else {
            continue
        }
        let kind = advancedThemeValueKind(value)
        if case .other = kind {
            continue
        }
        if count >= limit {
            break
        }
        count += 1
        let sectionTitle = advancedThemeSectionTitle(path: line.path, russian: russian)
        if sectionTitle != currentSectionTitle {
            currentSectionTitle = sectionTitle
            sectionId += 1
            entries.append(AdvancedThemeEditorEntry(stableId: baseId + index * 2, sectionId: sectionId, kind: .header(sectionTitle.uppercased())))
        }
        let title = advancedThemeFieldTitle(path: line.path, russian: russian)
        switch kind {
        case .color:
            let key = showPath ? line.path.joined(separator: ".") : line.path.dropFirst().joined(separator: ".")
            entries.append(AdvancedThemeEditorEntry(stableId: baseId + index * 2 + 1, sectionId: sectionId, kind: .color(index, title, "#\(value) · \(key)", value)))
        case .bool:
            entries.append(AdvancedThemeEditorEntry(stableId: baseId + index * 2 + 1, sectionId: sectionId, kind: .toggle(index, title, value.lowercased() == "true")))
        case .choice:
            entries.append(AdvancedThemeEditorEntry(stableId: baseId + index * 2 + 1, sectionId: sectionId, kind: .choice(index, title, strings.themeEditorChoice(value))))
        case .other:
            break
        }
    }
    return entries
}

private func advancedThemeMainEntries(model: AdvancedThemeEditorModel, strings: TelepathStrings) -> [AdvancedThemeEditorEntry] {
    let russian = strings.isRussian
    var entries: [AdvancedThemeEditorEntry] = []
    entries.append(AdvancedThemeEditorEntry(stableId: 0, sectionId: 0, kind: .preview(model.theme, model.themeVersion)))

    entries.append(AdvancedThemeEditorEntry(stableId: 1, sectionId: 1, kind: .search(model.searchQuery, strings.themeEditorSearchPlaceholder)))

    let query = model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if !query.isEmpty {
        let normalizedQuery = query.hasPrefix("#") ? String(query.dropFirst()) : query
        let results = advancedThemeFieldEntries(model: model, strings: strings, filter: { line in
            // Both languages' names match, so "фон" and "background" both work.
            let titles = [
                advancedThemeSectionTitle(path: line.path, russian: russian) + " " + advancedThemeFieldTitle(path: line.path, russian: russian),
                advancedThemeSectionTitle(path: line.path, russian: !russian) + " " + advancedThemeFieldTitle(path: line.path, russian: !russian)
            ]
            let raw = line.path.joined(separator: ".").lowercased()
            let value = (line.value ?? "").lowercased()
            return titles.contains(where: { $0.lowercased().contains(normalizedQuery) }) || raw.contains(normalizedQuery) || value.hasPrefix(normalizedQuery)
        }, firstSectionId: 2, limit: 150, showPath: true)
        if results.isEmpty {
            entries.append(AdvancedThemeEditorEntry(stableId: 2, sectionId: 1, kind: .info(strings.themeEditorNothingFound)))
        } else {
            entries.append(contentsOf: results)
        }
        return entries
    }

    entries.append(AdvancedThemeEditorEntry(stableId: 2, sectionId: 1, kind: .info(strings.themeEditorIntro)))

    entries.append(AdvancedThemeEditorEntry(stableId: 10, sectionId: 2, kind: .header(strings.themeEditorSectionsHeader)))
    var stableId = 11
    for (group, count) in model.groups {
        entries.append(AdvancedThemeEditorEntry(stableId: stableId, sectionId: 2, kind: .disclosure(advancedThemeGroupTitle(group, russian: russian), "\(count)", .openGroup(group))))
        stableId += 1
    }

    if let darkIndex = model.valueIndex(forTopLevelKey: "dark") {
        entries.append(AdvancedThemeEditorEntry(stableId: 200, sectionId: 3, kind: .header(strings.themeEditorGeneralHeader)))
        let isDark = (model.lines[darkIndex].value ?? "").lowercased() == "true"
        entries.append(AdvancedThemeEditorEntry(stableId: 201, sectionId: 3, kind: .toggle(darkIndex, strings.themeEditorDarkSystem, isDark)))
    }

    entries.append(AdvancedThemeEditorEntry(stableId: 300, sectionId: 4, kind: .header(strings.themeEditorChangesHeader)))
    if model.canUndo {
        entries.append(AdvancedThemeEditorEntry(stableId: 301, sectionId: 4, kind: .action(strings.themeEditorUndo, false, .undo)))
    }
    entries.append(AdvancedThemeEditorEntry(stableId: 302, sectionId: 4, kind: .action(strings.themeEditorReset, true, .reset)))

    entries.append(AdvancedThemeEditorEntry(stableId: 400, sectionId: 5, kind: .header(strings.themeEditorFileHeader)))
    entries.append(AdvancedThemeEditorEntry(stableId: 401, sectionId: 5, kind: .action(strings.themeEditorImport, false, .importFile)))
    entries.append(AdvancedThemeEditorEntry(stableId: 402, sectionId: 5, kind: .action(strings.themeEditorExport, false, .exportFile)))
    entries.append(AdvancedThemeEditorEntry(stableId: 403, sectionId: 5, kind: .action(strings.themeEditorSendToSaved, false, .sendToSavedMessages)))

    let palette = model.palette
    if !palette.isEmpty {
        entries.append(AdvancedThemeEditorEntry(stableId: 500, sectionId: 6, kind: .header(strings.themeEditorPaletteHeader)))
        var paletteId = 501
        for (value, count) in palette {
            entries.append(AdvancedThemeEditorEntry(stableId: paletteId, sectionId: 6, kind: .palette(value, strings.themeEditorPaletteUsage(count))))
            paletteId += 1
        }
        entries.append(AdvancedThemeEditorEntry(stableId: 600, sectionId: 6, kind: .info(strings.themeEditorPaletteInfo)))
    }

    return entries
}

private func advancedThemeGroupEntries(model: AdvancedThemeEditorModel, group: String, strings: TelepathStrings) -> [AdvancedThemeEditorEntry] {
    var entries: [AdvancedThemeEditorEntry] = []
    entries.append(AdvancedThemeEditorEntry(stableId: 0, sectionId: 0, kind: .preview(model.theme, model.themeVersion)))
    entries.append(contentsOf: advancedThemeFieldEntries(model: model, strings: strings, filter: { $0.path.first == group }, firstSectionId: 1, limit: Int.max, showPath: false))
    return entries
}

// MARK: - Colour picker

private func advancedThemeTopPresenter(_ controller: ViewController?) -> UIViewController? {
    guard var top = controller?.view.window?.rootViewController else {
        return nil
    }
    while let presented = top.presentedViewController {
        top = presented
    }
    return top
}

private final class AdvancedThemeColorPickerDelegate: NSObject, UIColorPickerViewControllerDelegate {
    let update: (UIColor, Bool) -> Void
    let finish: (UIColor) -> Void

    init(update: @escaping (UIColor, Bool) -> Void, finish: @escaping (UIColor) -> Void) {
        self.update = update
        self.finish = finish
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        self.update(color, continuously)
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        self.finish(viewController.selectedColor)
    }
}

/// Holds its delegate (UIKit's reference is weak), so the delegate and what it captures live exactly as long as the
/// picker does.
private final class AdvancedThemeColorPickerController: UIColorPickerViewController {
    var retainedDelegate: AdvancedThemeColorPickerDelegate?
}

/// Opens the system colour picker over the editor. One picker at a time: a tap while one is up does nothing.
/// `update` receives each colour as it is picked (`continuously` while dragging); `finish` the final one when the picker
/// closes.
private func advancedThemePresentColorPicker(model: AdvancedThemeEditorModel, source: ViewController?, initialColor: UIColor, update: @escaping (String, Bool) -> Void, finish: @escaping (String) -> Void) {
    if let active = model.activePicker, active.presentingViewController != nil {
        return
    }
    guard let presenter = advancedThemeTopPresenter(source) else {
        return
    }
    let picker = AdvancedThemeColorPickerController()
    picker.supportsAlpha = true
    picker.selectedColor = initialColor
    let delegate = AdvancedThemeColorPickerDelegate(update: { color, continuously in
        update(advancedThemeColorString(color), continuously)
    }, finish: { color in
        finish(advancedThemeColorString(color))
    })
    picker.retainedDelegate = delegate
    picker.delegate = delegate
    if let sheet = picker.sheetPresentationController {
        // Opens whole; it can be pulled down to half height to see the preview. The rest of the screen stays dimmed,
        // so a tap there closes the picker rather than reaching the rows below.
        sheet.detents = [.medium(), .large()]
        sheet.selectedDetentIdentifier = .large
        sheet.prefersGrabberVisible = true
    }
    model.activePicker = picker
    presenter.present(picker, animated: true)
}

/// The colour, toggle and choice actions, shared by the main screen and each group screen.
private func advancedThemeEditorArguments(context: AccountContext, model: AdvancedThemeEditorModel, source: @escaping () -> ViewController?, presentAlert: @escaping (String) -> Void, perform: @escaping (AdvancedThemeEditorAction) -> Void, updateSearch: @escaping (String) -> Void) -> AdvancedThemeEditorArguments {
    let strings: () -> TelepathStrings = {
        return TelepathStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    }

    // Edits the lines of `indices` through one picker session, recorded as a single undo step, and only once the
    // colour actually changes.
    let editColor: ([Int], String, Bool) -> Void = { indices, value, live in
        guard let first = indices.first else {
            return
        }
        let snapshot = model.lines
        var recordedUndo = false
        let commit: (String, Bool) -> Void = { newValue, deferred in
            guard let current = model.value(at: first), current.lowercased() != newValue.lowercased() else {
                return
            }
            if !recordedUndo {
                recordedUndo = true
                model.pushUndo(snapshot)
            }
            if deferred {
                model.setValueDeferred(newValue, at: indices)
            } else if !model.setValue(newValue, at: indices) {
                presentAlert(strings().themeEditorColorRejected)
            }
        }
        advancedThemePresentColorPicker(model: model, source: source(), initialColor: advancedThemeColor(value) ?? .clear, update: { newValue, continuously in
            if continuously && !live {
                return
            }
            commit(newValue, continuously)
        }, finish: { newValue in
            model.flushPending()
            commit(newValue, false)
        })
    }

    return AdvancedThemeEditorArguments(context: context, perform: perform, editColor: { index in
        guard let value = model.value(at: index) else {
            return
        }
        editColor([index], value, true)
    }, setBool: { index, value in
        model.pushUndo(model.lines)
        if !model.setValue(value ? "true" : "false", at: [index]) {
            model.undo()
            model.refresh()
        }
    }, cycleChoice: { index in
        guard let value = model.value(at: index), case let .choice(options) = advancedThemeValueKind(value) else {
            return
        }
        let currentIndex = options.firstIndex(of: value.lowercased()) ?? 0
        let next = options[(currentIndex + 1) % options.count]
        model.pushUndo(model.lines)
        if !model.setValue(next, at: [index]) {
            model.undo()
            model.refresh()
        }
    }, updateSearch: updateSearch, editPaletteColor: { value in
        // The lines are fixed when the picker opens: a later pick must not take in lines that only now happen to hold
        // the colour picked before. Dragging is not previewed live, as it rewrites many lines at once.
        let indices = model.indices(ofColor: value)
        editColor(indices, value, false)
    })
}

// MARK: - Controller

public func advancedThemeEditorController(context: AccountContext, theme: PresentationTheme, themeTitle: String, updated: @escaping (PresentationTheme) -> Void) -> ViewController? {
    guard let model = AdvancedThemeEditorModel(theme: theme) else {
        return nil
    }
    model.onThemeUpdated = updated

    var pushControllerImpl: ((ViewController) -> Void)?
    var presentControllerImpl: ((ViewController) -> Void)?
    var presenterImpl: (() -> ViewController?)?
    var dismissImpl: (() -> Void)?

    let currentStrings: () -> (PresentationStrings, TelepathStrings) = {
        let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
        return (strings, TelepathStrings(strings))
    }

    let showAlert: (String) -> Void = { text in
        presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: currentStrings().0.Common_OK, action: {})]))
    }

    let themeFileName: () -> String = {
        let trimmed = themeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "Telepath" : trimmed
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let sanitized = String(base.unicodeScalars.filter { allowed.contains($0) })
        return (sanitized.isEmpty ? "Telepath" : sanitized) + ".tgios-theme"
    }

    let arguments = advancedThemeEditorArguments(context: context, model: model, source: {
        return presenterImpl?()
    }, presentAlert: showAlert, perform: { action in
        let (strings, telepathStrings) = currentStrings()
        switch action {
        case let .openGroup(group):
            pushControllerImpl?(advancedThemeGroupController(context: context, model: model, group: group, presentAlert: showAlert))
        case .undo:
            model.undo()
        case .reset:
            presentControllerImpl?(textAlertController(context: context, title: telepathStrings.themeEditorResetTitle, text: telepathStrings.themeEditorResetText, actions: [TextAlertAction(type: .genericAction, title: strings.Common_Cancel, action: {}), TextAlertAction(type: .destructiveAction, title: telepathStrings.themeEditorResetAction, action: {
                model.reset()
            })]))
        case .importFile:
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let picker = legacyICloudFilePicker(theme: presentationData.theme, mode: .import, documentTypes: ["org.telegram.Telegram-iOS.theme", "public.data", "public.plain-text"], completion: { urls in
                guard let url = urls.first else {
                    return
                }
                let accessing = url.startAccessingSecurityScopedResource()
                defer {
                    if accessing {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8), model.load(text: text) else {
                    showAlert(telepathStrings.themeEditorImportFailed)
                    return
                }
            })
            presentControllerImpl?(picker)
        case .exportFile:
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(themeFileName())
            do {
                try model.text.data(using: .utf8)?.write(to: url, options: .atomic)
            } catch {
                showAlert(telepathStrings.themeEditorExportFailed)
                return
            }
            guard let presenter = advancedThemeTopPresenter(presenterImpl?()) else {
                try? FileManager.default.removeItem(at: url)
                return
            }
            let activityController = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            activityController.completionWithItemsHandler = { _, _, _, _ in
                try? FileManager.default.removeItem(at: url)
            }
            if let popover = activityController.popoverPresentationController {
                popover.sourceView = presenter.view
                popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.maxY - 1.0, width: 1.0, height: 1.0)
            }
            presenter.present(activityController, animated: true)
        case .sendToSavedMessages:
            guard let data = model.text.data(using: .utf8) else {
                return
            }
            let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
            context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data, synchronous: true)
            let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: resource.fileId), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "application/x-tgtheme-ios", size: Int64(data.count), attributes: [.FileName(fileName: themeFileName())], alternativeRepresentations: [])
            let message = EnqueueMessage.message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: file), threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
            let _ = (enqueueMessages(account: context.account, peerId: context.account.peerId, messages: [message])
            |> deliverOnMainQueue).start(next: { _ in
                showAlert(telepathStrings.themeEditorSentToSaved)
            })
        }
    }, updateSearch: { query in
        model.searchQuery = query
        model.refresh()
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, model.version.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, AdvancedThemeEditorArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let rightButton = ItemListNavigationButton(content: .icon(.done), style: .bold, enabled: true, action: {
            dismissImpl?()
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.themeEditorTitle), leftNavigationButton: nil, rightNavigationButton: rightButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back), animateChanges: false)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: advancedThemeMainEntries(model: model, strings: strings), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    presenterImpl = { [weak controller] in
        return controller
    }
    dismissImpl = { [weak controller] in
        controller?.view.endEditing(true)
        let _ = controller?.dismiss()
    }
    return controller
}

private func advancedThemeGroupController(context: AccountContext, model: AdvancedThemeEditorModel, group: String, presentAlert: @escaping (String) -> Void) -> ViewController {
    var dismissImpl: (() -> Void)?
    var sourceControllerImpl: (() -> ViewController?)?

    let arguments = advancedThemeEditorArguments(context: context, model: model, source: {
        return sourceControllerImpl?()
    }, presentAlert: presentAlert, perform: { _ in
    }, updateSearch: { _ in
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, model.version.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, AdvancedThemeEditorArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let rightButton = ItemListNavigationButton(content: .icon(.done), style: .bold, enabled: true, action: {
            dismissImpl?()
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(advancedThemeGroupTitle(group, russian: strings.isRussian)), leftNavigationButton: nil, rightNavigationButton: rightButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back), animateChanges: false)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: advancedThemeGroupEntries(model: model, group: group, strings: strings), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    dismissImpl = { [weak controller] in
        let _ = controller?.dismiss()
    }
    sourceControllerImpl = { [weak controller] in
        return controller
    }
    return controller
}
