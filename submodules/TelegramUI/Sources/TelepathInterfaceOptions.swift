import Foundation
import SwiftSignalKit
import Display
import TelegramCore
import TelegramPresentationData

// Telepath: the Settings ▸ telepath options that Display and the generated strings cannot read themselves, since
// neither can see TelegramCore. Installed once, by the shared account context, at launch.
enum TelepathInterfaceOptions {
    private static var isInstalled = false
    private static var showTouchesDisposable: Disposable?

    static func install() {
        assert(Queue.mainQueue().isCurrent())
        if self.isInstalled {
            return
        }
        self.isInstalled = true

        // "Lowercase interface": applied once, so it takes effect after the app restarts.
        TelepathLowercase.applyAtLaunch()

        // "Show touches": follows the switch at once.
        TelepathTouchIndicators.isEnabled = TelepathFlags.showTouches
        self.showTouchesDisposable = (TelepathFlags.updated
        |> deliverOnMainQueue).start(next: { _ in
            let value = TelepathFlags.showTouches
            if TelepathTouchIndicators.isEnabled != value {
                TelepathTouchIndicators.isEnabled = value
            }
        })
    }
}
