import Foundation
import UIKit
import SwiftSignalKit

/// Telepath: one answer to "should the app spare the processor now": low power mode, a hot phone, or a battery at 20 %
/// or less that is not charging. The system lowers the clock rate then, and an app that still asks for 120 hz misses
/// frames unevenly; everything that reads this settles on a rate it can hold (60 hz for motion, 30 fps for 60 fps
/// stickers and emoji).
///
/// It turns on at once and off only after the reasons have been gone for a while: a phone on the edge of being hot
/// would otherwise change rates back and forth, which is seen as stutter.
public final class TelepathPowerState {
    /// Posted on the main thread after `isSaving` has changed.
    public static let didChangeNotification = Notification.Name("TelepathPowerStateDidChange")

    private static let releaseDelay: Double = 30.0
    private static let shared = TelepathPowerState()

    private let isSavingValue: Atomic<Bool>
    // The two below are used on the main queue only.
    private var isSavingOnlyForLowPowerMode: Bool = false
    private var releaseTimer: SwiftSignalKit.Timer?

    /// Any thread; no round trip to the system.
    public static var isSaving: Bool {
        return self.shared.isSavingValue.with { $0 }
    }

    private init() {
        self.isSavingValue = Atomic<Bool>(value: ProcessInfo.processInfo.isLowPowerModeEnabled || TelepathPowerState.isHot)

        let names: [Notification.Name] = [
            Notification.Name.NSProcessInfoPowerStateDidChange,
            ProcessInfo.thermalStateDidChangeNotification,
            UIDevice.batteryLevelDidChangeNotification,
            UIDevice.batteryStateDidChangeNotification
        ]
        for name in names {
            let _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { [weak self] _ in
                self?.update()
            })
        }
        Queue.mainQueue().justDispatch { [weak self] in
            self?.update()
        }
    }

    private static var isHot: Bool {
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical:
            return true
        default:
            return false
        }
    }

    private static var isBatteryLow: Bool {
        // The level is -1 where the battery is not monitored (the app delegate turns monitoring on).
        let level = UIDevice.current.batteryLevel
        return level >= 0.0 && level <= 0.2 && UIDevice.current.batteryState == .unplugged
    }

    private func update() {
        let isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        let isHotOrLow = TelepathPowerState.isHot || TelepathPowerState.isBatteryLow

        if isLowPowerMode || isHotOrLow {
            self.releaseTimer?.invalidate()
            self.releaseTimer = nil
            self.isSavingOnlyForLowPowerMode = !isHotOrLow
            self.set(true)
        } else if TelepathPowerState.isSaving {
            if self.isSavingOnlyForLowPowerMode {
                // Switched off by hand: nothing to wait for.
                self.set(false)
            } else if self.releaseTimer == nil {
                let timer = SwiftSignalKit.Timer(timeout: TelepathPowerState.releaseDelay, repeat: false, completion: { [weak self] in
                    guard let self else {
                        return
                    }
                    self.releaseTimer = nil
                    self.set(false)
                }, queue: Queue.mainQueue())
                self.releaseTimer = timer
                timer.start()
            }
        }
    }

    private func set(_ value: Bool) {
        if self.isSavingValue.swap(value) != value {
            NotificationCenter.default.post(name: TelepathPowerState.didChangeNotification, object: nil)
        }
    }
}
