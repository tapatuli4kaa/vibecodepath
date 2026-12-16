import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import CrashReporting

// Telepath: Settings ▸ telepath ▸ Settings ▸ Crash Logs.
//
// A viewer over what the app already collects: `CrashReportCollector` (started at launch by the app delegate) takes
// the crash diagnostics MetricKit delivers and `CrashReportStore` keeps the 10 most recent. This page lists them with
// the date and a short reason, opens one as text, shares it as a file and deletes them.

private let telepathCrashLogsQueue = DispatchQueue(label: "telepath.crash-logs", qos: .utility)

/// The stored reports, again whenever the store changes; nil when they could not be read.
private func telepathCrashReportsSignal() -> Signal<[CrashReport]?, NoError> {
    return Signal { subscriber in
        let reload: () -> Void = {
            telepathCrashLogsQueue.async {
                subscriber.putNext(try? CrashReportStore.shared.reports())
            }
        }
        let observer = NotificationCenter.default.addObserver(forName: CrashReportStore.didChange, object: nil, queue: nil, using: { _ in
            reload()
        })
        reload()
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

private func telepathMachExceptionName(_ value: Int) -> String {
    switch value {
    case 1:
        return "EXC_BAD_ACCESS"
    case 2:
        return "EXC_BAD_INSTRUCTION"
    case 3:
        return "EXC_ARITHMETIC"
    case 5:
        return "EXC_SOFTWARE"
    case 6:
        return "EXC_BREAKPOINT"
    case 10:
        return "EXC_CRASH"
    case 11:
        return "EXC_RESOURCE"
    case 12:
        return "EXC_GUARD"
    default:
        return "EXC \(value)"
    }
}

private func telepathSignalName(_ value: Int) -> String? {
    switch value {
    case 4:
        return "SIGILL"
    case 5:
        return "SIGTRAP"
    case 6:
        return "SIGABRT"
    case 8:
        return "SIGFPE"
    case 9:
        return "SIGKILL"
    case 10:
        return "SIGBUS"
    case 11:
        return "SIGSEGV"
    case 13:
        return "SIGPIPE"
    default:
        return value > 0 ? "signal \(value)" : nil
    }
}

/// A one-line reason: the Objective-C exception, the Mach exception and the signal, or the termination reason.
private func telepathCrashReason(_ report: CrashReport, strings: TelepathStrings) -> String {
    var parts: [String] = []
    if let object = try? JSONSerialization.jsonObject(with: report.diagnosticJSON) as? [String: Any] {
        let details = object["diagnosticMetaData"] as? [String: Any] ?? object
        if let exceptionReason = details["exceptionReason"] as? [String: Any], let name = exceptionReason["exceptionName"] as? String, !name.isEmpty {
            parts.append(name)
        }
        if let exceptionType = details["exceptionType"] {
            if let exceptionType = exceptionType as? String {
                parts.append(exceptionType)
            } else if let exceptionType = exceptionType as? NSNumber {
                parts.append(telepathMachExceptionName(exceptionType.intValue))
            }
        }
        if let signal = details["signal"] as? NSNumber, let name = telepathSignalName(signal.intValue), !parts.contains(where: { $0.contains(name) }) {
            parts.append(name)
        }
        if parts.isEmpty, let terminationReason = details["terminationReason"] as? String, !terminationReason.isEmpty {
            parts.append(terminationReason)
        }
    }
    var result = parts.isEmpty ? strings.crashLogsUnknownReason : parts.joined(separator: " · ")
    if report.isTestReport {
        result = strings.crashLogsTestReport + " · " + result
    }
    return result
}

private func telepathCrashLogsTopPresenter(_ controller: ViewController?) -> UIViewController? {
    guard var top = controller?.view.window?.rootViewController else {
        return nil
    }
    while let presented = top.presentedViewController {
        top = presented
    }
    return top
}

/// Shares the report's text as a `.txt` file through the system share sheet.
private func telepathShareCrashLog(_ report: CrashReport, from source: ViewController?) {
    telepathCrashLogsQueue.async {
        let text = report.text
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("telepath-crash-\(formatter.string(from: report.receivedAt)).txt")
        let written = (try? text.data(using: .utf8)?.write(to: url, options: .atomic)) != nil
        DispatchQueue.main.async {
            guard written, let presenter = telepathCrashLogsTopPresenter(source) else {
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
    }
}

// MARK: - List

private final class TelepathCrashLogsArguments {
    let openReport: (CrashReport) -> Void
    let deleteAll: () -> Void

    init(openReport: @escaping (CrashReport) -> Void, deleteAll: @escaping () -> Void) {
        self.openReport = openReport
        self.deleteAll = deleteAll
    }
}

private enum TelepathCrashLogsEntry: ItemListNodeEntry {
    case header(String)
    case report(index: Int, report: CrashReport, date: String, reason: String)
    case info(String)
    case deleteAll(String)

    var section: ItemListSectionId {
        switch self {
        case .header, .report, .info:
            return 0
        case .deleteAll:
            return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case let .report(index, _, _, _):
            return 100 + Int32(clamping: index)
        case .info:
            return 100000
        case .deleteAll:
            return 100001
        }
    }

    static func <(lhs: TelepathCrashLogsEntry, rhs: TelepathCrashLogsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathCrashLogsArguments
        switch self {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .report(_, report, date, reason):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: date, label: reason, labelStyle: .detailText, sectionId: self.section, style: .blocks, action: {
                arguments.openReport(report)
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .deleteAll(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.deleteAll()
            })
        }
    }
}

func telepathCrashLogsController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?
    var presenterImpl: (() -> ViewController?)?

    let viewReport: (CrashReport) -> Void = { report in
        telepathCrashLogsQueue.async {
            let text = report.text
            DispatchQueue.main.async {
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let telepathStrings = TelepathStrings(presentationData.strings)
                pushControllerImpl?(TelepathCrashLogTextController(presentationData: presentationData, title: telepathStrings.crashLogsLog, shareTitle: telepathStrings.crashLogsShare, text: text, share: { textController in
                    telepathShareCrashLog(report, from: textController)
                }))
            }
        }
    }

    let deleteReport: (CrashReport) -> Void = { report in
        telepathCrashLogsQueue.async {
            try? CrashReportStore.shared.remove(id: report.id)
        }
    }

    let openReport: (CrashReport) -> Void = { report in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let telepathStrings = TelepathStrings(presentationData.strings)
        let actionSheet = ActionSheetController(presentationData: presentationData)
        let dismissAction: () -> Void = { [weak actionSheet] in
            actionSheet?.dismissAnimated()
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: DateFormatter.localizedString(from: report.receivedAt, dateStyle: .medium, timeStyle: .short), parseMarkdown: false),
                ActionSheetButtonItem(title: telepathStrings.crashLogsView, color: .accent, action: {
                    dismissAction()
                    viewReport(report)
                }),
                ActionSheetButtonItem(title: telepathStrings.crashLogsShare, color: .accent, action: {
                    dismissAction()
                    telepathShareCrashLog(report, from: presenterImpl?())
                }),
                ActionSheetButtonItem(title: telepathStrings.crashLogsDelete, color: .destructive, action: {
                    dismissAction()
                    deleteReport(report)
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

    let deleteAll: () -> Void = {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let telepathStrings = TelepathStrings(presentationData.strings)
        presentControllerImpl?(textAlertController(context: context, title: telepathStrings.crashLogsDeleteAllTitle, text: telepathStrings.crashLogsDeleteText, actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: telepathStrings.crashLogsDeleteAction, action: {
                telepathCrashLogsQueue.async {
                    let reports = (try? CrashReportStore.shared.reports()) ?? []
                    for report in reports {
                        try? CrashReportStore.shared.remove(id: report.id)
                    }
                }
            })
        ]))
    }

    let arguments = TelepathCrashLogsArguments(openReport: openReport, deleteAll: deleteAll)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, telepathCrashReportsSignal())
    |> map { presentationData, reports -> (ItemListControllerState, (ItemListNodeState, TelepathCrashLogsArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        var entries: [TelepathCrashLogsEntry] = []
        if let reports {
            if !reports.isEmpty {
                entries.append(.header(strings.crashLogsHeader))
            }
            for (index, report) in reports.enumerated() {
                let date = DateFormatter.localizedString(from: report.receivedAt, dateStyle: .short, timeStyle: .short)
                entries.append(.report(index: index, report: report, date: date, reason: telepathCrashReason(report, strings: strings)))
            }
            entries.append(.info(reports.isEmpty ? strings.crashLogsEmpty + "\n\n" + strings.crashLogsInfo : strings.crashLogsInfo))
            if !reports.isEmpty {
                entries.append(.deleteAll(strings.crashLogsDeleteAll))
            }
        } else {
            entries.append(.info(strings.crashLogsLoadFailed))
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.settingsCrashLogs), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    presenterImpl = { [weak controller] in
        return controller
    }
    return controller
}

// MARK: - Text

/// One crash log as plain, selectable text, with a share button.
private final class TelepathCrashLogTextController: ViewController {
    private let textView = UITextView()
    private let presentationData: PresentationData
    private let share: (ViewController) -> Void

    init(presentationData: PresentationData, title: String, shareTitle: String, text: String, share: @escaping (ViewController) -> Void) {
        self.presentationData = presentationData
        self.share = share
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: presentationData))

        self.title = title
        self.textView.text = text
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: shareTitle, style: .plain, target: self, action: #selector(self.sharePressed))
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func sharePressed() {
        self.share(self)
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = self.presentationData.theme.list.plainBackgroundColor
        self.textView.backgroundColor = .clear
        self.textView.textColor = self.presentationData.theme.list.itemPrimaryTextColor
        self.textView.font = .monospacedSystemFont(ofSize: 12.0, weight: .regular)
        self.textView.isEditable = false
        self.textView.alwaysBounceVertical = true
        self.textView.textContainerInset = UIEdgeInsets(top: 12.0, left: 12.0, bottom: 12.0, right: 12.0)
        self.textView.contentInsetAdjustmentBehavior = .never
        self.displayNode.view.addSubview(self.textView)
        self.displayNodeDidLoad()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        self.textView.frame = CGRect(x: layout.safeInsets.left, y: top, width: layout.size.width - layout.safeInsets.left - layout.safeInsets.right, height: max(0.0, layout.size.height - top - layout.intrinsicInsets.bottom))
    }
}
