import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext

// telepath: settings profiles ▸ import from link, and the page that shows what a shared profile changes. nothing is
// applied or saved before the button on that page is tapped.

// MARK: - Link or code

private final class TelepathProfileImportArguments {
    let updateText: (String) -> Void
    let confirm: () -> Void

    init(updateText: @escaping (String) -> Void, confirm: @escaping () -> Void) {
        self.updateText = updateText
        self.confirm = confirm
    }
}

private enum TelepathProfileImportEntry: ItemListNodeEntry {
    case input(text: String, placeholder: String)
    case info(String)
    case confirm(title: String, isEnabled: Bool)

    var section: ItemListSectionId {
        switch self {
        case .input, .info:
            return 0
        case .confirm:
            return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .input:
            return 0
        case .info:
            return 1
        case .confirm:
            return 2
        }
    }

    static func <(lhs: TelepathProfileImportEntry, rhs: TelepathProfileImportEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathProfileImportArguments
        switch self {
        case let .input(text, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: text, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), returnKeyType: .done, clearType: .always, sectionId: self.section, textUpdated: { value in
                arguments.updateText(value)
            }, action: {
                arguments.confirm()
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .confirm(title, isEnabled):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: isEnabled ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.confirm()
            })
        }
    }
}

func telepathProfileImportController(context: AccountContext, openPreview: @escaping (TelepathPublishedProfile) -> Void) -> ViewController {
    let textValue = Atomic<String>(value: "")
    let textPromise = ValuePromise<String>("", ignoreRepeated: true)
    let requestDisposable = MetaDisposable()
    var presentControllerImpl: ((ViewController) -> Void)?
    var endEditingImpl: (() -> Void)?

    let arguments = TelepathProfileImportArguments(updateText: { value in
        let _ = textValue.swap(value)
        textPromise.set(value)
    }, confirm: {
        let text = textValue.with { $0 }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        guard let code = TelepathProfileSharing.parseInput(text) else {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            presentControllerImpl?(textAlertController(context: context, title: nil, text: TelepathStrings(presentationData.strings).profilesImportInvalid, actions: [
                TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
            ]))
            return
        }
        endEditingImpl?()
        telepathFetchSharedProfile(context: context, code: code, disposable: requestDisposable, present: { c in
            presentControllerImpl?(c)
        }, completion: openPreview)
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, textPromise.get())
    |> map { presentationData, text -> (ItemListControllerState, (ItemListNodeState, TelepathProfileImportArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let entries: [TelepathProfileImportEntry] = [
            .input(text: text, placeholder: strings.profilesImportPlaceholder),
            .info(strings.profilesImportInfo),
            .confirm(title: strings.profilesImportContinue, isEnabled: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        ]
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.profilesImport), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    |> afterDisposed {
        requestDisposable.dispose()
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    endEditingImpl = { [weak controller] in
        controller?.view.endEditing(true)
    }
    return controller
}

// MARK: - Preview

private final class TelepathProfilePreviewArguments {
    let apply: () -> Void

    init(apply: @escaping () -> Void) {
        self.apply = apply
    }
}

private enum TelepathProfilePreviewEntry: ItemListNodeEntry {
    case summary(String)
    case header(category: Int32, title: String)
    case change(category: Int32, index: Int32, title: String, label: String)
    case apply(String)

    var section: ItemListSectionId {
        switch self {
        case .summary:
            return 0
        case let .header(category, _), let .change(category, _, _, _):
            return 1 + category
        case .apply:
            return 1000
        }
    }

    var stableId: Int32 {
        switch self {
        case .summary:
            return 0
        case let .header(category, _):
            return 1000 * (1 + category)
        case let .change(category, index, _, _):
            return 1000 * (1 + category) + 1 + index
        case .apply:
            return 1000000
        }
    }

    static func <(lhs: TelepathProfilePreviewEntry, rhs: TelepathProfilePreviewEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathProfilePreviewArguments
        switch self {
        case let .summary(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .header(_, title):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: title, sectionId: self.section)
        case let .change(_, _, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, labelStyle: .detailText, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        case let .apply(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .center, sectionId: self.section, style: .blocks, action: {
                arguments.apply()
            })
        }
    }
}

/// what `profile` would change, by the settings page it is on, and the button that applies it.
func telepathProfilePreviewController(context: AccountContext, profile: TelepathPublishedProfile, apply: @escaping () -> Void) -> ViewController {
    var didApply = false
    let arguments = TelepathProfilePreviewArguments(apply: {
        // the page is on its way out after the first tap.
        if didApply {
            return
        }
        didApply = true
        apply()
    })

    // the settings as they were when the page opened: applying must not empty the list under the closing page.
    let options = telepathProfileOptions(TelepathStrings(context.sharedContext.currentPresentationData.with { $0 }.strings))
    let current = telepathCurrentProfileValues(options)

    let signal = context.sharedContext.presentationData
    |> deliverOnMainQueue
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, TelepathProfilePreviewArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let changes = telepathProfileChanges(from: current, to: profile.values, options: telepathProfileOptions(strings))

        var entries: [TelepathProfilePreviewEntry] = []
        entries.append(.summary(strings.profilesPreviewInfo(changes.count)))
        for category in TelepathProfileCategory.allCases {
            let categoryChanges = changes.filter { $0.option.category == category }
            if categoryChanges.isEmpty {
                continue
            }
            entries.append(.header(category: category.rawValue, title: category.title(strings).uppercased()))
            var index: Int32 = 0
            for change in categoryChanges {
                let label: String
                if let currentText = change.option.describe(change.current), let newText = change.option.describe(change.new) {
                    label = "\(currentText) → \(newText)"
                } else {
                    label = strings.profilesValueChanged
                }
                entries.append(.change(category: category.rawValue, index: index, title: change.option.title, label: label))
                index += 1
            }
        }
        entries.append(.apply(changes.isEmpty ? strings.profilesPreviewSave : strings.profilesApply))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(profile.name), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    return ItemListController(context: context, state: signal)
}
