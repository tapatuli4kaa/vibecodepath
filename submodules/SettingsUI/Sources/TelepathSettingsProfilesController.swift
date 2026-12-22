import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import ContextUI
import PromptUI
import OverlayStatusController
import AppBundle

// Telepath: Settings ▸ telepath ▸ Settings ▸ Settings Profiles. a profile is a name and a snapshot of telepath's options
// (`TelepathProfileOptions.swift`). a tap on one opens its menu: apply, save the current settings into it, rename,
// share by link, revoke the link, delete. the row says how far the profile is from the settings as they are now.

private enum TelepathProfilesTag: ItemListItemTag, Equatable {
    case profile(String)

    func isEqual(to other: ItemListItemTag) -> Bool {
        if let other = other as? TelepathProfilesTag {
            return self == other
        }
        return false
    }
}

private final class TelepathProfilesArguments {
    let openProfile: (String) -> Void
    let saveCurrent: () -> Void
    let openImport: () -> Void

    init(openProfile: @escaping (String) -> Void, saveCurrent: @escaping () -> Void, openImport: @escaping () -> Void) {
        self.openProfile = openProfile
        self.saveCurrent = saveCurrent
        self.openImport = openImport
    }
}

private enum TelepathProfilesEntry: ItemListNodeEntry {
    case header(String)
    case empty(String)
    case profile(index: Int, id: String, name: String, label: String, isApplied: Bool)
    case info(String)
    case actionsHeader(String)
    case saveCurrent(String)
    case importFromLink(String)

    var section: ItemListSectionId {
        switch self {
        case .header, .empty, .profile, .info:
            return 0
        case .actionsHeader, .saveCurrent, .importFromLink:
            return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case .empty:
            return 1
        case let .profile(index, _, _, _, _):
            return 100 + Int32(clamping: index)
        case .info:
            return 100000
        case .actionsHeader:
            return 100001
        case .saveCurrent:
            return 100002
        case .importFromLink:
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
        case let .profile(_, id, name, label, isApplied):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: name, titleIcon: isApplied ? PresentationResourcesItemList.checkIconImage(presentationData.theme) : nil, label: label, labelStyle: .detailText, sectionId: self.section, style: .blocks, action: {
                arguments.openProfile(id)
            }, tag: TelepathProfilesTag.profile(id))
        case let .saveCurrent(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, titleColor: .accent, label: "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.saveCurrent()
            })
        case let .importFromLink(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, titleColor: .accent, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openImport()
            })
        }
    }
}

func telepathProfileFailureText(_ failure: TelepathProfileSharing.Failure, strings: TelepathStrings) -> String {
    switch failure {
    case .notFound:
        return strings.profilesNotFound
    case .unavailable:
        return strings.profilesUnavailable
    }
}

/// fetches the profile published under `code` behind a loading overlay and hands over its name and the options this
/// build knows; a failure is said in an alert.
func telepathFetchSharedProfile(context: AccountContext, code: String, disposable: MetaDisposable, present: @escaping (ViewController) -> Void, completion: @escaping (TelepathPublishedProfile) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let telepathStrings = TelepathStrings(presentationData.strings)
    let overlay = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: { [weak disposable] in
        disposable?.set(nil)
    }))
    present(overlay)
    let fail: (TelepathProfileSharing.Failure) -> Void = { failure in
        present(textAlertController(context: context, title: nil, text: telepathProfileFailureText(failure, strings: telepathStrings), actions: [
            TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
        ]))
    }
    disposable.set((TelepathProfileSharing.fetch(code: code)
    |> deliverOnMainQueue).start(next: { [weak overlay] data in
        overlay?.dismiss()
        guard let profile = try? JSONDecoder().decode(TelepathPublishedProfile.self, from: data) else {
            fail(.unavailable)
            return
        }
        // nothing in a shared profile is taken on trust: only options this build knows, with values they may have.
        completion(TelepathPublishedProfile(
            name: telepathProfileName(profile.name) ?? telepathStrings.profilesDefaultName,
            values: telepathSanitizedProfileValues(profile.values, options: telepathProfileOptions(telepathStrings))
        ))
    }, error: { [weak overlay] failure in
        overlay?.dismiss()
        fail(failure)
    }))
}

/// the settings profiles page; with `importCode`, it opens the profile published under it once the page shows.
func telepathSettingsProfilesController(context: AccountContext, importCode: String? = nil) -> ViewController {
    let version = ValuePromise<Int>(0, ignoreRepeated: false)
    let reload: () -> Void = {
        version.set(0)
    }
    let requestDisposable = MetaDisposable()
    var presentControllerImpl: ((ViewController) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?
    var popToProfilesImpl: (() -> Void)?
    var presentMenuImpl: ((String, [ContextMenuItem]) -> Void)?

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

    let applyValues: ([String: TelepathProfileValue]) -> Void = { values in
        telepathApplyProfileValues(values, options: telepathProfileOptions(currentStrings().1))
        reload()
        // the lowercase interface is applied at launch only.
        if TelepathFlags.lowercaseInterface != TelepathLowercase.isEnabled {
            showAlert(currentStrings().1.profilesRestartNeeded)
        }
    }

    let renameProfile: (String, String) -> Void = { id, currentName in
        let (_, telepathStrings) = currentStrings()
        presentControllerImpl?(promptController(context: context, text: telepathStrings.profilesNamePrompt, value: currentName, placeholder: telepathStrings.profilesDefaultName, characterLimit: telepathProfileMaximumNameLength, apply: { result in
            guard let result, let name = telepathProfileName(result), name != currentName else {
                return
            }
            TelepathProfileStore.update(id: id, { profile in
                profile.name = name
                // the published copy still has the old name.
                profile.published = nil
            })
            reload()
        }))
    }

    let saveCurrent: () -> Void = {
        let (_, telepathStrings) = currentStrings()
        let profile = TelepathSettingsProfile(
            id: UUID().uuidString,
            name: TelepathProfileStore.uniqueName(telepathStrings.profilesDefaultName),
            values: telepathCurrentProfileValues(telepathProfileOptions(telepathStrings)),
            published: nil
        )
        guard TelepathProfileStore.add(profile) else {
            showAlert(telepathStrings.profilesLimitReached)
            return
        }
        reload()
        // saved already; the name is asked for right away, since a list of "profile 2" and "profile 3" says nothing.
        renameProfile(profile.id, profile.name)
    }

    let shareLink: (TelepathProfileSharing.Published) -> Void = { published in
        presentControllerImpl?(context.sharedContext.makeShareScreen(context: context, params: ShareControllerParams(subject: .url(published.link))))
    }

    let shareProfile: (TelepathSettingsProfile) -> Void = { profile in
        if let published = profile.published, published.isValid {
            shareLink(published)
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let telepathStrings = TelepathStrings(presentationData.strings)
        let shared = TelepathPublishedProfile(name: profile.name, values: telepathSanitizedProfileValues(profile.values, options: telepathProfileOptions(telepathStrings)))
        guard let body = try? JSONEncoder().encode(shared) else {
            return
        }
        let overlay = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: {
            requestDisposable.set(nil)
        }))
        presentControllerImpl?(overlay)
        requestDisposable.set((TelepathProfileSharing.publish(body: body)
        |> deliverOnMainQueue).start(next: { [weak overlay] published in
            overlay?.dismiss()
            TelepathProfileStore.update(id: profile.id, { stored in
                // only while it still says what was published.
                if stored.name == profile.name && stored.values == profile.values {
                    stored.published = published
                }
            })
            reload()
            shareLink(published)
        }, error: { [weak overlay] failure in
            overlay?.dismiss()
            showAlert(telepathProfileFailureText(failure, strings: telepathStrings))
        }))
    }

    let revokeLink: (TelepathSettingsProfile, TelepathProfileSharing.Published) -> Void = { profile, published in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let telepathStrings = TelepathStrings(presentationData.strings)
        let overlay = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: nil))
        presentControllerImpl?(overlay)
        let finish: () -> Void = {
            TelepathProfileStore.update(id: profile.id, { stored in
                if stored.published == published {
                    stored.published = nil
                }
            })
            reload()
            showAlert(telepathStrings.profilesLinkRevoked)
        }
        requestDisposable.set((TelepathProfileSharing.revoke(published)
        |> deliverOnMainQueue).start(next: { [weak overlay] _ in
            overlay?.dismiss()
            finish()
        }, error: { [weak overlay] failure in
            overlay?.dismiss()
            switch failure {
            case .notFound:
                // already gone.
                finish()
            case .unavailable:
                showAlert(telepathProfileFailureText(failure, strings: telepathStrings))
            }
        }))
    }

    let openPreview: (TelepathPublishedProfile) -> Void = { shared in
        pushControllerImpl?(telepathProfilePreviewController(context: context, profile: shared, apply: {
            let (_, telepathStrings) = currentStrings()
            let isSaved = TelepathProfileStore.load().contains(where: { $0.name == shared.name && $0.values == shared.values })
            let hasRoom = isSaved || TelepathProfileStore.add(TelepathSettingsProfile(id: UUID().uuidString, name: TelepathProfileStore.uniqueName(shared.name), values: shared.values, published: nil))
            popToProfilesImpl?()
            applyValues(shared.values)
            if !hasRoom {
                showAlert(telepathStrings.profilesLimitReached)
            }
        }))
    }

    let openProfile: (String) -> Void = { id in
        guard let profile = TelepathProfileStore.load().first(where: { $0.id == id }) else {
            return
        }
        let (_, telepathStrings) = currentStrings()
        let options = telepathProfileOptions(telepathStrings)
        let hasChanges = !telepathProfileChanges(from: telepathCurrentProfileValues(options), to: profile.values, options: options).isEmpty

        var items: [ContextMenuItem] = []
        let add: (String, String, Bool, @escaping () -> Void) -> Void = { title, icon, isDestructive, action in
            items.append(.action(ContextMenuActionItem(text: title, textColor: isDestructive ? .destructive : .primary, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: icon), color: isDestructive ? theme.contextMenu.destructiveColor : theme.contextMenu.primaryColor)
            }, action: { _, f in
                f(.dismissWithoutContent)
                // what the action shows waits for the menu to go.
                Queue.mainQueue().after(0.2, action)
            })))
        }
        if hasChanges {
            add(telepathStrings.profilesApply, "Chat/Context Menu/Check", false, {
                applyValues(profile.values)
            })
            add(telepathStrings.profilesSaveCurrent, "Chat/Context Menu/Download", false, {
                let values = telepathCurrentProfileValues(telepathProfileOptions(currentStrings().1))
                TelepathProfileStore.update(id: id, { stored in
                    stored.values = values
                    stored.published = nil
                })
                reload()
            })
        }
        add(telepathStrings.profilesEdit, "Chat/Context Menu/Pencil", false, {
            renameProfile(id, profile.name)
        })
        add(telepathStrings.profilesShare, "Chat/Context Menu/Share", false, {
            shareProfile(profile)
        })
        if let published = profile.published, published.isValid {
            add(telepathStrings.profilesRevoke, "Chat/Context Menu/Unlink", true, {
                revokeLink(profile, published)
            })
        }
        add(telepathStrings.profilesDelete, "Chat/Context Menu/Delete", true, {
            TelepathProfileStore.remove(id: id)
            reload()
        })
        presentMenuImpl?(id, items)
    }

    let arguments = TelepathProfilesArguments(openProfile: openProfile, saveCurrent: saveCurrent, openImport: {
        pushControllerImpl?(telepathProfileImportController(context: context, openPreview: openPreview))
    })

    // the rows compare the profiles with the settings, and applying one can change the menu language.
    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, version.get(), flagsUpdated)
    |> map { presentationData, _, _ -> (ItemListControllerState, (ItemListNodeState, TelepathProfilesArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let options = telepathProfileOptions(strings)
        let current = telepathCurrentProfileValues(options)
        let profiles = TelepathProfileStore.load()

        var entries: [TelepathProfilesEntry] = []
        entries.append(.header(strings.profilesSavedHeader))
        if profiles.isEmpty {
            entries.append(.empty(strings.profilesEmpty))
        }
        for (index, profile) in profiles.enumerated() {
            let changeCount = telepathProfileChanges(from: current, to: profile.values, options: options).count
            entries.append(.profile(index: index, id: profile.id, name: profile.name, label: changeCount == 0 ? strings.profilesApplied : strings.profilesChanges(changeCount), isApplied: changeCount == 0))
        }
        entries.append(.info(strings.profilesInfo))
        entries.append(.actionsHeader(strings.profilesActionsHeader))
        entries.append(.saveCurrent(strings.profilesSaveCurrent))
        entries.append(.importFromLink(strings.profilesImport))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.settingsProfiles), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }
    |> afterDisposed {
        requestDisposable.dispose()
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    popToProfilesImpl = { [weak controller] in
        if let controller, let navigationController = controller.navigationController as? NavigationController {
            let _ = navigationController.popToViewController(controller, animated: true)
        }
    }
    presentMenuImpl = { [weak controller] id, items in
        guard let controller, let node = controller.itemNode(forTag: TelepathProfilesTag.profile(id)) as? ItemListDisclosureItemNode else {
            return
        }
        telepathPresentRowMenu(context: context, controller: controller, sourceNode: node, sourceView: node.view, items: items)
    }
    if let importCode {
        // fetched once the page is on screen, so that a failure is said over it.
        controller.didAppear = { firstTime in
            if firstTime {
                telepathFetchSharedProfile(context: context, code: importCode, disposable: requestDisposable, present: { c in
                    presentControllerImpl?(c)
                }, completion: openPreview)
            }
        }
    }
    return controller
}
