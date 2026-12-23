import Foundation
import SwiftSignalKit
import Postbox

/// One read (a phase) per post in view. It ends 300 ms after the post left the view (back within them, it goes on), at
/// the 5-minute cap or when the screen stops being active (the app leaves, another screen covers it); becoming active
/// again starts new ones. Under 300 ms in view is not sent. At the cap a post still in view starts its next read only
/// if the user is active (input in the last 15 s, the window after which active time stops); otherwise it is parked:
/// an idle screen sends one row per post, and the user's next input starts a new read.
public final class MessageReadMetricsTracker {
    public struct VisibleMessageEntry {
        public let messageId: EngineMessage.Id
        public let visibleTopPx: CGFloat
        public let visibleBottomPx: CGFloat
        public let postHeightPx: CGFloat
        public let viewportHeightPx: CGFloat
        public let attribution: EngineFeedAttribution?
        /// The shown parts, when they are not the one span from `visibleTopPx` to `visibleBottomPx` (nil).
        public let visibleRanges: [Range<CGFloat>]?

        public init(messageId: EngineMessage.Id, visibleTopPx: CGFloat, visibleBottomPx: CGFloat, postHeightPx: CGFloat, viewportHeightPx: CGFloat, attribution: EngineFeedAttribution? = nil, visibleRanges: [Range<CGFloat>]? = nil) {
            self.messageId = messageId
            self.visibleTopPx = visibleTopPx
            self.visibleBottomPx = visibleBottomPx
            self.postHeightPx = postHeightPx
            self.viewportHeightPx = viewportHeightPx
            self.attribution = attribution
            self.visibleRanges = visibleRanges
        }
    }

    private enum PhaseState {
        case tracking
        /// Out of view for under 300 ms: its time stopped, a return continues it.
        case graceEnd
    }

    private static let kGracePeriod: Double = 0.3
    private static let kMinViewTimeMs: Int = 300
    private static let kUserActivityTimeout: Double = 15.0
    private static let kMaxPhaseDuration: Double = 300.0

    /// Monotonic: a step of the wall clock is no time in view.
    private static func now() -> Double {
        return ProcessInfo.processInfo.systemUptime
    }

    private struct TrackingPhase {
        let viewId: Int64
        let messageId: EngineMessage.Id
        let attribution: EngineFeedAttribution?
        let phaseStartTime: Double
        var state: PhaseState = .tracking

        /// Seconds, summed unrounded.
        var totalViewTime: Double = 0.0
        var activeViewTime: Double = 0.0
        /// The union of the post's pixels in view during the phase, as disjoint sorted spans.
        var seenRanges: [Range<CGFloat>] = []
        var postHeightPx: CGFloat = 0.0
        var viewportHeightPx: CGFloat = 0.0

        var lastTickTime: Double?
        var graceTimer: SwiftSignalKit.Timer?

        init(entry: VisibleMessageEntry, now: Double) {
            self.viewId = Int64.random(in: Int64.min ... Int64.max)
            self.messageId = entry.messageId
            self.attribution = entry.attribution
            self.phaseStartTime = now
            self.lastTickTime = now
            self.updateSeenRange(entry)
        }

        mutating func updateSeenRange(_ entry: VisibleMessageEntry) {
            var merged: [Range<CGFloat>] = []
            let shown = entry.visibleRanges ?? [entry.visibleTopPx ..< max(entry.visibleTopPx, entry.visibleBottomPx)]
            for range in (self.seenRanges + shown).sorted(by: { $0.lowerBound < $1.lowerBound }) {
                if let last = merged.last, last.upperBound >= range.lowerBound {
                    merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
                } else {
                    merged.append(range)
                }
            }
            self.seenRanges = merged
            self.postHeightPx = entry.postHeightPx
            self.viewportHeightPx = entry.viewportHeightPx
        }

        /// Adds the time since the last tick; `stop` stops counting until the phase is tracked again.
        mutating func tick(now: Double, lastActivityTime: Double, stop: Bool = false) {
            if let lastTick = self.lastTickTime {
                let elapsed = max(0.0, now - lastTick)
                self.totalViewTime += elapsed
                let activeEnd = min(now, lastActivityTime + kUserActivityTimeout)
                if activeEnd > lastTick {
                    self.activeViewTime += activeEnd - lastTick
                }
            }
            self.lastTickTime = stop ? nil : now
        }

        func buildMetric(surface: EngineFeedSurface?) -> TelegramMessageReadMetric? {
            let timeInViewMs = Int((self.totalViewTime * 1000.0).rounded())
            guard timeInViewMs >= kMinViewTimeMs, self.postHeightPx > 0.0, self.viewportHeightPx > 0.0 else {
                return nil
            }
            let heightToViewportRatio = Double(self.postHeightPx / self.viewportHeightPx)
            let seenHeight = self.seenRanges.reduce(CGFloat.zero) { total, range in
                total + max(0, min(self.postHeightPx, range.upperBound) - max(0, range.lowerBound))
            }
            let seenRangeRatio = min(1, Double(seenHeight / self.postHeightPx))
            return TelegramMessageReadMetric(
                id: self.viewId,
                messageId: self.messageId,
                timeInViewMs: timeInViewMs,
                activeTimeInViewMs: Int((self.activeViewTime * 1000.0).rounded()),
                heightToViewportRatio: heightToViewportRatio,
                seenRangeRatio: seenRangeRatio,
                attribution: self.attribution,
                surface: surface
            )
        }
    }

    private let pipe = ValuePipe<TelegramMessageReadMetric>()
    public var completedMetrics: Signal<TelegramMessageReadMetric, NoError> {
        return self.pipe.signal()
    }

    private var phases: [EngineMessage.Id: TrackingPhase] = [:]
    /// The last update's entries: the posts in view, whose new phases a return to the screen or the cap starts.
    private var visibleEntries: [VisibleMessageEntry] = []
    /// In view, read to the cap while the user was idle: no read until the next input, the post leaving the view or the
    /// screen.
    private var parked = Set<EngineMessage.Id>()
    private var isActive: Bool = true
    private var lastActivityTime: Double = MessageReadMetricsTracker.now()
    // Telepath: one timer for the longest phase's end instead of a tick ten times a second while messages are in view.
    private var capTimer: SwiftSignalKit.Timer?
    private var capTimerDeadline: Double?

    private let surface: EngineFeedSurface?

    public init(surface: EngineFeedSurface? = nil) {
        self.surface = surface
    }

    deinit {
        self.capTimer?.invalidate()
        self.finalizeAll()
    }

    public func finalizeAll() {
        for metric in self.endAllPhases() {
            self.pipe.putNext(metric)
        }
    }

    /// Ends every phase now, as the screen going away does, and returns their metrics instead of sending them through
    /// `completedMetrics`: an owner that is going away (a deinit) can no longer receive them there.
    public func endAllPhases() -> [TelegramMessageReadMetric] {
        self.capTimer?.invalidate()
        self.capTimer = nil
        self.capTimerDeadline = nil
        let now = MessageReadMetricsTracker.now()
        return Array(self.phases.keys).compactMap { self.endPhase(messageId: $0, now: now, rescheduleTimer: false) }
    }

    public func updateVisibleMessages(_ entries: [VisibleMessageEntry]) {
        assert(Queue.mainQueue().isCurrent())
        self.visibleEntries = entries
        guard self.isActive else { return }

        let now = MessageReadMetricsTracker.now()
        let visibleIds = Set(entries.map { $0.messageId })
        self.parked.formIntersection(visibleIds)
        for (messageId, phase) in self.phases where phase.state == .tracking && !visibleIds.contains(messageId) {
            self.beginGraceEnd(messageId: messageId, now: now)
        }
        for entry in entries where !self.parked.contains(entry.messageId) {
            if let phase = self.phases[entry.messageId], phase.attribution != entry.attribution {
                self.finalizePhase(messageId: entry.messageId, now: now)
            }
            if var phase = self.phases[entry.messageId] {
                if phase.state == .graceEnd {
                    phase.graceTimer?.invalidate()
                    phase.graceTimer = nil
                    phase.state = .tracking
                    phase.lastTickTime = now
                }
                phase.updateSeenRange(entry)
                self.phases[entry.messageId] = phase
            } else {
                self.phases[entry.messageId] = TrackingPhase(entry: entry, now: now)
            }
        }
        self.rescheduleCapTimer(now: now)
    }

    public func reportUserActivity() {
        assert(Queue.mainQueue().isCurrent())
        let now = MessageReadMetricsTracker.now()
        for (messageId, phase) in Array(self.phases) where phase.state == .tracking && (now - phase.phaseStartTime) >= MessageReadMetricsTracker.kMaxPhaseDuration {
            self.finalizePhase(messageId: messageId, now: now, rescheduleTimer: false)
            if now - self.lastActivityTime >= MessageReadMetricsTracker.kUserActivityTimeout {
                self.parked.insert(messageId)
            } else if let entry = self.visibleEntries.first(where: { $0.messageId == messageId }) {
                self.phases[messageId] = TrackingPhase(entry: entry, now: now)
            }
        }
        self.settleTrackingPhases(now: now)
        self.lastActivityTime = now
        if !self.parked.isEmpty {
            self.parked.removeAll()
            self.updateVisibleMessages(self.visibleEntries)
        }
        self.rescheduleCapTimer(now: now)
    }

    /// Inactive (the app left, the screen is hidden or covered): the reads under way end and are sent now. Active
    /// again: the posts of the last update start new ones at once, and the screen opening counts as the user's input.
    public func setIsActive(_ isActive: Bool) {
        assert(Queue.mainQueue().isCurrent())
        guard self.isActive != isActive else { return }
        self.isActive = isActive
        self.parked.removeAll()
        if isActive {
            self.lastActivityTime = MessageReadMetricsTracker.now()
            self.updateVisibleMessages(self.visibleEntries)
        } else {
            self.finalizeAll()
        }
    }

    private func settleTrackingPhases(now: Double) {
        for (messageId, phase) in self.phases where phase.state == .tracking {
            var phase = phase
            phase.tick(now: now, lastActivityTime: self.lastActivityTime)
            self.phases[messageId] = phase
        }
    }

    private func rescheduleCapTimer(now: Double = MessageReadMetricsTracker.now()) {
        let earliestDeadline = self.phases.values.filter { $0.state == .tracking }.map { $0.phaseStartTime + MessageReadMetricsTracker.kMaxPhaseDuration }.min()
        guard let earliestDeadline else {
            self.capTimer?.invalidate()
            self.capTimer = nil
            self.capTimerDeadline = nil
            return
        }
        if let existing = self.capTimerDeadline, self.capTimer != nil, abs(existing - earliestDeadline) < 0.001 {
            return
        }
        self.capTimer?.invalidate()
        self.capTimerDeadline = earliestDeadline
        let timer = SwiftSignalKit.Timer(timeout: max(0.0, earliestDeadline - now), repeat: false, completion: { [weak self] in
            self?.handleCapTimer()
        }, queue: Queue.mainQueue())
        self.capTimer = timer
        timer.start()
    }

    private func handleCapTimer() {
        self.capTimer = nil
        self.capTimerDeadline = nil
        let now = MessageReadMetricsTracker.now()
        for (messageId, phase) in Array(self.phases) where phase.state == .tracking && (now - phase.phaseStartTime) >= MessageReadMetricsTracker.kMaxPhaseDuration - 0.001 {
            self.finalizePhase(messageId: messageId, now: now, rescheduleTimer: false)
            // Still in view: its next phase starts now if the user is active, else it is parked until the next input.
            if now - self.lastActivityTime >= MessageReadMetricsTracker.kUserActivityTimeout {
                self.parked.insert(messageId)
            } else if let entry = self.visibleEntries.first(where: { $0.messageId == messageId }) {
                self.phases[messageId] = TrackingPhase(entry: entry, now: now)
            }
        }
        self.rescheduleCapTimer(now: now)
    }

    private func beginGraceEnd(messageId: EngineMessage.Id, now: Double) {
        guard var phase = self.phases[messageId] else { return }
        phase.tick(now: now, lastActivityTime: self.lastActivityTime, stop: true)
        phase.state = .graceEnd
        let timer = SwiftSignalKit.Timer(timeout: MessageReadMetricsTracker.kGracePeriod, repeat: false, completion: { [weak self] in
            guard let self, self.phases[messageId]?.state == .graceEnd else { return }
            self.finalizePhase(messageId: messageId, now: MessageReadMetricsTracker.now())
        }, queue: Queue.mainQueue())
        phase.graceTimer = timer
        self.phases[messageId] = phase
        timer.start()
        self.rescheduleCapTimer(now: now)
    }

    private func endPhase(messageId: EngineMessage.Id, now: Double, rescheduleTimer: Bool = true) -> TelegramMessageReadMetric? {
        guard var phase = self.phases.removeValue(forKey: messageId) else { return nil }
        phase.graceTimer?.invalidate()
        phase.tick(now: now, lastActivityTime: self.lastActivityTime, stop: true)
        if rescheduleTimer {
            self.rescheduleCapTimer(now: now)
        }
        return phase.buildMetric(surface: self.surface)
    }

    private func finalizePhase(messageId: EngineMessage.Id, now: Double, rescheduleTimer: Bool = true) {
        if let metric = self.endPhase(messageId: messageId, now: now, rescheduleTimer: rescheduleTimer) {
            self.pipe.putNext(metric)
        }
    }
}
