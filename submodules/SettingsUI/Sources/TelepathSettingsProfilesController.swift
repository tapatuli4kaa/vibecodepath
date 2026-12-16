import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import AccountContext
import PromptUI
import LegacyMediaPickerUI

// Telepath: Settings ▸ telepath ▸ Settings ▸ Settings Profiles, much simplified.
//
// Every telepath option lives in the app's user defaults under a key starting with "telepath." (`TelepathFlags`,
// `TelepathSettings`). A profile is a name and a snapshot of those values; applying one writes the snapshot back,
// removes the options it does not have (so they read as their defaults) and makes both stores drop their caches.
// Profiles are kept in user defaults under a key outside the "telepath." prefix, so they never snapshot themselves,
// and travel as `.telepath-profile` JSON files.

private let telepathProfilesStoreKey = "telepathProfiles.v1"
private let telepathProfileFormat = "telepath-profile"
private let telepathProfileMaximumNameLength = 64

private enum TelepathProfileValue: Codable, Equatable {
    case bool(Bool)
    case int(Int64)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .int(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .bool(value):
            try container.encode(value)
        case let .int(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        }
    }
}

private struct TelepathSettingsProfile: Codable, Equatable {
    var id: String
    var name: String
    var values: [String: TelepathProfileValue]
}

/// The contents of a `.telepath-profile` file.
private struct TelepathSettingsProfileFile: Codable {
    var format: String
    var version: Int
    var name: String
    var values: [String: TelepathProfileValue]
}

/// An option a profile carries: every telepath key but the per-account "last folder" bookkeeping.
private func telepathProfileIsOptionKey(_ key: String) -> Bool {
    return key.hasPrefix("telepath.") && !key.hasPrefix("telepath.flags.lastFolderId.")
}

private func telepathProfileValue(_ value: Any) -> TelepathProfileValue? {
    if let value = value as? String {
        return .string(value)
    }
    if let number = value as? NSNumber {
        if CFGetTypeID(number) == CFBooleanGetTypeID() {
            return .bool(number.boolValue)
        }
        return .int(number.int64Value)
    }
    return nil
}

private func telepathCurrentProfileValues() -> [String: TelepathProfileValue] {
    var result: [String: TelepathProfileValue] = [:]
    for (key, value) in UserDefaults.standard.dictionaryRepresentation() where telepathProfileIsOptionKey(key) {
        if let value = telepathProfileValue(value) {
            result[key] = value
        }
    }
    return result
}

private func telepathApplyProfileValues(_ values: [String: TelepathProfileValue]) {
    let defaults = UserDefaults.standard
    for key in telepathCurrentProfileValues().keys where values[key] == nil {
        defaults.removeObject(forKey: key)
    }
    for (key, value) in values where telepathProfileIsOptionKey(key) {
        switch value {
        case let .bool(value):
            defaults.set(value, forKey: key)
        case let .int(value):
            defaults.set(NSNumber(value: value), forKey: key)
        case let .string(value):
            defaults.set(value, forKey: key)
        }
    }
    TelepathSettings.reloadFromDefaults()
    TelepathFlags.reloadFromDefaults()
}

private func telepathLoadProfiles() -> [TelepathSettingsProfile] {
    guard let data = UserDefaults.standard.data(forKey: telepathProfilesStoreKey), let profiles = try? JSONDecoder().decode([TelepathSettingsProfile].self, from: data) else {
        return []
    }
    return profiles
}

private func telepathSaveProfiles(_ profiles: [TelepathSettingsProfile]) {
    if let data = try? JSONEncoder().encode(profiles) {
        UserDefaults.standard.set(data, forKey: telepathProfilesStoreKey)
    }
}

private func telepathProfileFileName(_ name: String) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
    let sanitized = String(name.unicodeScalars.filter { allowed.contains($0) }).trimmingCharacters(in: .whitespaces)
    return (sanitized.isEmpty ? "telepath" : sanitized) + ".telepath-profile"
}

private func telepathProfilesTopPresenter(_ controller: ViewController?) -> UIViewController? {
    guard var top = controller?.view.window?.rootViewController else {
        return nil
    }
    while let presented = top.presentedViewController {
        top = presented
    }
    return top
}

// MARK: - List

private final class TelepathProfilesArguments {
    let openProfile: (String) -> Void
    let saveCurrent: () -> Void
    let importFile: () -> Void

    init(openProfile: @escaping (String) -> Void, saveCurrent: @escaping () -> Void, importFile: @escaping () -> Void) {
        self.openProfile = openProfile
        self.saveCurrent = saveCurrent
        self.importFile = importFile
    }
}

private enum TelepathProfilesEntry: ItemListNodeEntry {
    case header(String)
    case empty(String)
    case profile(index: Int, id: String, name: String, label: String)
    case actionsHeader(String)
    case saveCurrent(String)
    case importFile(String)
    case info(String)

    var section: ItemListSectionId {
        switch self {
        case .header, .empty, .profile:
            return 0
        case .actionsHeader, .saveCurrent, .importFile, .info:
            return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case .empty:
            return 1
        case let .profile(index, _, _, _):
            return 100 + Int32(clamping: index)
        case .actionsHeader:
            return 100000
        case .saveCurrent:
            return 100001
        case .importFile:
            return 100002
        case .info:
            return 100003
        }
    }

    static func <(lhs: TelepathProfilesEntry, rhs: TelepathProfilesEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathProfilesArguments
        switch self {
        case let .header(text), let .actionsHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .empty(text), let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .profile(_, id, name, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: name, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openProfile(id)
            })
        case let .saveCurrent(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.saveCurrent()
            })
        case let .importFile(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.importFile()
            })
        }
    }
}

func telepathSettingsProfilesController(context: AccountContext) -> ViewController {
    let version = ValuePromise<Int>(0, ignoreRepeated: false)
    let reload: () -> Void = {
        version.set(0)
    }
    var presentControllerImpl: ((ViewController) -> Void)?
    var presenterImpl: (() -> ViewController?)?

    let currentStrings: () -> (PresentationStrings, TelepathStrings) = {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        return (presentationData.strings, TelepathStrings(presentationData.strings))
    }
    let showAlert: (String) -> Void = { text in
        let (strings, _) = currentStrings()
        presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [
            TextAlertAction(type: .defaultAction, title: strings.Common_OK, action: {})
        ]))
    }

    let addProfile: (TelepathSettingsProfile) -> Void = { profile in
        var profiles = telepathLoadProfiles()
        profiles.append(profile)
        telepathSaveProfiles(profiles)
        reload()
    }

    /// Asks for a name; an empty answer means `fallback`, or nothing when there is none.
    let askName: (String?, String?, @escaping (String) -> Void) -> Void = { value, fallback, completion in
        let (_, telepathStrings) = currentStrings()
        presentControllerImpl?(promptController(context: context, text: telepathStrings.profilesNamePrompt, value: value, placeholder: fallback, characterLimit: telepathProfileMaximumNameLength, apply: { result in
            guard let result else {
                return
            }
            var name = result.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty, let fallback {
                name = fallback
            }
            guard !name.isEmpty else {
                return
            }
            completion(String(name.prefix(telepathProfileMaximumNameLength)))
        }))
    }

    let saveCurrent: () -> Void = {
        let (_, telepathStrings) = currentStrings()
        askName(nil, telepathStrings.profilesDefaultName, { name in
            addProfile(TelepathSettingsProfile(id: UUID().uuidString, name: name, values: telepathCurrentProfileValues()))
        })
    }

    let applyProfile: (TelepathSettingsProfile) -> Void = { profile in
        let (strings, telepathStrings) = currentStrings()
        presentControllerImpl?(textAlertController(context: context, title: telepathStrings.profilesApplyTitle, text: telepathStrings.profilesApplyText(profile.name), actions: [
            TextAlertAction(type: .genericAction, title: strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: telepathStrings.profilesApply, action: {
                telepathApplyProfileValues(profile.values)
                reload()
                // The lowercase interface is applied at launch only.
                if TelepathFlags.lowercaseInterface != TelepathLowercase.isEnabled {
                    showAlert(currentStrings().1.profilesApplied)
                }
            })
        ]))
    }

    let renameProfile: (TelepathSettingsProfile) -> Void = { profile in
        askName(profile.name, nil, { name in
            var profiles = telepathLoadProfiles()
            for index in profiles.indices where profiles[index].id == profile.id {
                profiles[index].name = name
            }
            telepathSaveProfiles(profiles)
            reload()
        })
    }

    let deleteProfile: (TelepathSettingsProfile) -> Void = { profile in
        let (strings, telepathStrings) = currentStrings()
        presentControllerImpl?(textAlertController(context: context, title: telepathStrings.profilesDeleteTitle, text: telepathStrings.profilesDeleteText(profile.name), actions: [
            TextAlertAction(type: .genericAction, title: strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: telepathStrings.profilesDeleteAction, action: {
                var profiles = telepathLoadProfiles()
                profiles.removeAll(where: { $0.id == profile.id })
                telepathSaveProfiles(profiles)
                reload()
            })
        ]))
    }

    let exportProfile: (TelepathSettingsProfile) -> Void = { profile in
        let file = TelepathSettingsProfileFile(format: telepathProfileFormat, version: 1, name: profile.name, values: profile.values)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(telepathProfileFileName(profile.name))
        do {
            try encoder.encode(file).write(to: url, options: .atomic)
        } catch {
            showAlert(currentStrings().1.profilesExportFailed)
            return
        }
        guard let presenter = telepathProfilesTopPresenter(presenterImpl?()) else {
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
    }

    let importFile: () -> Void = {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let picker = legacyICloudFilePicker(theme: presentationData.theme, mode: .import, documentTypes: ["public.data", "public.item"], completion: { urls in
            guard let url = urls.first else {
                return
            }
            let telepathStrings = currentStrings().1
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(TelepathSettingsProfileFile.self, from: data), file.format == telepathProfileFormat else {
                showAlert(telepathStrings.profilesImportFailed)
                return
            }
            var name = String(file.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(telepathProfileMaximumNameLength))
            if name.isEmpty {
                name = telepathStrings.profilesDefaultName
            }
            let values = file.values.filter { telepathProfileIsOptionKey($0.key) }
            addProfile(TelepathSettingsProfile(id: UUID().uuidString, name: name, values: values))
            showAlert(telepathStrings.profilesImported(name))
        })
        presentControllerImpl?(picker)
    }

    let openProfile: (String) -> Void = { id in
        guard let profile = telepathLoadProfiles().first(where: { $0.id == id }) else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let telepathStrings = TelepathStrings(presentationData.strings)
        let actionSheet = ActionSheetController(presentationData: presentationData)
        let dismissAction: () -> Void = { [weak actionSheet] in
            actionSheet?.dismissAnimated()
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: profile.name, parseMarkdown: false),
                ActionSheetButtonItem(title: telepathStrings.profilesApply, color: .accent, action: {
                    dismissAction()
                    applyProfile(profile)
                }),
                ActionSheetButtonItem(title: telepathStrings.profilesRename, color: .accent, action: {
                    dismissAction()
                    renameProfile(profile)
                }),
                ActionSheetButtonItem(title: telepathStrings.profilesExport, color: .accent, action: {
                    dismissAction()
                    exportProfile(profile)
                }),
                ActionSheetButtonItem(title: telepathStrings.profilesDelete, color: .destructive, action: {
                    dismissAction()
                    deleteProfile(profile)
                })
            ]),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: {
                    dismissAction()
                })
            ])
        ])
        presentControllerImpl?(actionSheet)
    }

    let arguments = TelepathProfilesArguments(openProfile: openProfile, saveCurrent: saveCurrent, importFile: importFile)

    // Applying a profile can change the menu language, so the page follows the options too.
    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, version.get(), flagsUpdated)
    |> map { presentationData, _, _ -> (ItemListControllerState, (ItemListNodeState, TelepathProfilesArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let profiles = telepathLoadProfiles()

        var entries: [TelepathProfilesEntry] = []
        entries.append(.header(strings.profilesSavedHeader))
        if profiles.isEmpty {
            entries.append(.empty(strings.profilesEmpty))
        }
        for (index, profile) in profiles.enumerated() {
            entries.append(.profile(index: index, id: profile.id, name: profile.name, label: strings.profilesOptionsCount(profile.values.count)))
        }
        entries.append(.actionsHeader(strings.profilesActionsHeader))
        entries.append(.saveCurrent(strings.profilesSaveCurrent))
        entries.append(.importFile(strings.profilesImport))
        entries.append(.info(strings.profilesInfo))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.settingsProfiles), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    presenterImpl = { [weak controller] in
        return controller
    }
    return controller
}
