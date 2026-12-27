import Foundation
import UIKit
import AccountContext
import AppBundle
import Display
import GZip
import LottieBinding
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import WebPBinding

// telepath: chat export (telepath ▸ messages ▸ chat export). a chat's whole history, read through the requests the chat
// itself uses, rendered into a self-contained html page with the media picked in the export's sheet, and kept under
// "exported chats" (`TelepathExportedChatsStore`). runs in the background with a panel at the top of the chat.

public struct TelepathChatExportConfiguration: Equatable {
    public var includePhotos: Bool
    public var includeVideos: Bool
    public var includeVoiceMessages: Bool
    public var includeVideoMessages: Bool
    public var includeStickers: Bool
    public var includeGifs: Bool
    public var includeFiles: Bool
    /// a budget for the media of the whole export, not a per-file cap: attachments are picked
    /// smallest-first until the budget is used up and everything that no longer fits is left out of
    /// the archive. a per-file cap would let a chat full of ordinary-sized videos download many
    /// times the configured limit.
    public var mediaSizeLimit: Int64
    public var fromDate: Date?
    public var toDate: Date?
    /// the forum topics to export; nil exports every topic. ignored outside forums.
    public var topicIds: Set<Int64>?

    public init(
        includePhotos: Bool = true,
        includeVideos: Bool = false,
        includeVoiceMessages: Bool = false,
        includeVideoMessages: Bool = false,
        includeStickers: Bool = true,
        includeGifs: Bool = false,
        includeFiles: Bool = false,
        mediaSizeLimit: Int64 = 1024 * 1024 * 1024,
        fromDate: Date? = nil,
        toDate: Date? = nil,
        topicIds: Set<Int64>? = nil
    ) {
        self.includePhotos = includePhotos
        self.includeVideos = includeVideos
        self.includeVoiceMessages = includeVoiceMessages
        self.includeVideoMessages = includeVideoMessages
        self.includeStickers = includeStickers
        self.includeGifs = includeGifs
        self.includeFiles = includeFiles
        self.mediaSizeLimit = mediaSizeLimit
        self.fromDate = fromDate
        self.toDate = toDate
        self.topicIds = topicIds
    }
}

public struct TelepathChatExportState: Equatable {
    public enum Phase: Equatable {
        case collectingHistory
        case downloadingMedia
        case archiving
        case ready
    }

    public let phase: Phase
    public let completedItems: Int
    public let totalItems: Int
    public let receivedBytes: Int64
    public let totalBytes: Int64
    public let messageCount: Int

    public init(
        phase: Phase,
        completedItems: Int,
        totalItems: Int,
        receivedBytes: Int64,
        totalBytes: Int64,
        messageCount: Int
    ) {
        self.phase = phase
        self.completedItems = completedItems
        self.totalItems = totalItems
        self.receivedBytes = receivedBytes
        self.totalBytes = totalBytes
        self.messageCount = messageCount
    }
}

public struct TelepathChatExportOutcome {
    public let entry: TelepathExportedChat
    public let title: String
    public let size: Int64
    public let messageCount: Int

    public init(entry: TelepathExportedChat, title: String, size: Int64, messageCount: Int) {
        self.entry = entry
        self.title = title
        self.size = size
        self.messageCount = messageCount
    }
}

public enum TelepathChatExportError: Error {
    /// the export was cancelled (from its panel) while it ran.
    case cancelled
    case historyUnavailable
    case archiveFailed

    public func displayText(strings: PresentationStrings) -> String {
        let telepathStrings = TelepathStrings(strings)
        switch self {
        case .cancelled:
            return telepathStrings.exportCancelled
        case .historyUnavailable:
            return telepathStrings.exportHistoryUnavailable
        case .archiveFailed:
            return telepathStrings.exportArchiveFailed
        }
    }
}

/// cancels everything an export holds at once; asked from the export's background queues, so it is locked.
private final class TelepathChatExportCancellation {
    private let lock = NSLock()
    private var cancelled = false
    private var disposables: [Disposable] = []

    var isCancelled: Bool {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.cancelled
    }

    func add(_ disposable: Disposable) {
        self.lock.lock()
        if self.cancelled {
            self.lock.unlock()
            disposable.dispose()
            return
        }
        self.disposables.append(disposable)
        self.lock.unlock()
    }

    func dispose() {
        self.lock.lock()
        self.cancelled = true
        let disposables = self.disposables
        self.disposables.removeAll()
        self.lock.unlock()
        for disposable in disposables {
            disposable.dispose()
        }
    }
}

/// where a file of the export comes from: the app's bundle (a gift's animation) or the media cache, which may keep it
/// encrypted, so it is always read through the cache's own api.
private enum TelepathChatExportMediaSource {
    case localFile(String)
    case resource(EngineMediaResource.ResourceData)
}

private struct TelepathChatExportKey: Hashable {
    let accountId: AccountRecordId
    let peerId: EnginePeer.Id
}

private enum TelepathChatExportMediaKind {
    case photo
    case video
    case voice
    case videoMessage
    case sticker
    case gif
    case file
}

private enum TelepathChatExportMediaRole {
    case attachment
    case gift
    case customEmoji(fileId: Int64)
    /// a photo or file placed inside a rich message's page.
    case richMedia(id: EngineMedia.Id)
}

private enum TelepathChatExportMediaRendering: Equatable {
    case original
    case tgs
}

private struct TelepathChatExportMediaItem {
    let messageId: EngineMessage.Id
    let resource: TelegramMediaResource
    let reference: MediaResourceReference
    let kind: TelepathChatExportMediaKind
    let fileName: String
    let mimeType: String
    let size: Int64
    let role: TelepathChatExportMediaRole
    let rendering: TelepathChatExportMediaRendering
    let localPath: String?
}

private struct TelepathChatExportAttachment {
    let kind: TelepathChatExportMediaKind
    let path: String
    let fileName: String
    let mimeType: String
    let role: TelepathChatExportMediaRole
}

private enum TelepathChatExportServiceMessageKind {
    case standard
    case gift
}

private struct TelepathChatExportGiftAttribute {
    let title: String
    let value: String
}

private struct TelepathChatExportGiftAppearance {
    let ribbon: String?
    let innerColor: String?
    let outerColor: String?
    let textColor: String?
    let attributes: [TelepathChatExportGiftAttribute]
}

private struct TelepathChatExportServiceMessage {
    let kind: TelepathChatExportServiceMessageKind
    let title: String?
    let text: String
    let detail: String?
    let giftAppearance: TelepathChatExportGiftAppearance?
}

private struct TelepathChatExportReply {
    let messageId: Int32
    /// the quoted part of the message, or the header of a reply to another chat.
    let quote: String?
    let author: String?
}

private struct TelepathChatExportRenderableMessage {
    let id: Int32
    let timestamp: Int32
    let author: String
    /// the sender's id as the profile shows it (`-100…` for channels), for the message menu.
    let senderId: String?
    /// the forum topic the message belongs to; nil outside forums.
    let topicId: Int64?
    let forwardedFrom: String?
    let reply: TelepathChatExportReply?
    let text: String
    let textEntities: [MessageTextEntity]
    /// everything the message carries besides its text and downloaded attachments: polls,
    /// locations, contacts, link previews, and placeholders for media the export left out.
    let contentHTML: String
    /// a one-line description, for reply headers and the topic list.
    let summary: String
    let isEdited: Bool
    /// full dates for the message menu: when it was sent, last edited and (for a message kept by
    /// "save deleted messages") deleted. `deletedAt` is empty when the deletion time is unknown.
    let sentAt: String
    let editedAt: String?
    let deletedAt: String?
    /// a rich message's page, rendered.
    let richHTML: String?
    let incoming: Bool
    let attachments: [TelepathChatExportAttachment]
    let serviceMessage: TelepathChatExportServiceMessage?
}

private struct TelepathChatExportTopicRender {
    let id: Int64
    let title: String
    let color: String
    let isClosed: Bool
    let isPinned: Bool
}

private final class TelepathChatExportMediaDownload {
    let itemIndex: Int
    let disposables = DisposableSet()
    var currentBytes: Int64 = 0

    init(itemIndex: Int) {
        self.itemIndex = itemIndex
    }
}

private final class TelepathChatExportOperation {
    let key: TelepathChatExportKey
    let context: AccountContext
    let peerId: EnginePeer.Id
    let threadId: Int64?
    let peerTitle: String
    let configuration: TelepathChatExportConfiguration
    let completion: (Result<TelepathChatExportOutcome, TelepathChatExportError>) -> Void
    let presentationData: PresentationData
    let directory: URL
    let mediaDirectory: URL

    var messages: [EngineRawMessage] = []
    var seenMessageIds = Set<EngineMessage.Id>()
    /// whether the chat is a forum; its messages then carry a topic id and a whole-forum export
    /// opens on a list of topics.
    var isForum = false
    var topics: [Int64: TelepathChatExportTopic] = [:]
    /// what the history is read from, one after another: nil is the whole chat, a value one topic
    /// (or saved/direct-messages thread).
    var historySources: [Int64?] = []
    var historySourceIndex = 0
    var historyOffsetId: Int32 = 0
    var historyRetryCount = 0
    /// only the media that fits into `configuration.mediaSizeLimit`, in the original chat order.
    var mediaItems: [TelepathChatExportMediaItem] = []
    var attachments: [EngineMessage.Id: [TelepathChatExportAttachment]] = [:]
    /// further uses of a file already in `mediaItems` (the same sticker or custom emoji in many
    /// messages): downloaded and rendered once, then attached to each of these as well.
    var duplicateMediaItems: [String: [TelepathChatExportMediaItem]] = [:]
    var nextMediaIndex: Int = 0
    var completedMediaCount: Int = 0
    var activeMediaDownloads: [Int: TelepathChatExportMediaDownload] = [:]
    var completedBytes: Int64 = 0
    /// what the export still expects to weigh: the planned size of everything not downloaded yet
    /// plus the real size of everything already taken in. kept up to date as items complete or get
    /// dropped so the progress bar never promises more than the limit allows.
    var totalBytes: Int64 = 0
    var hasStartedArchiving = false
    var archiveURL: URL?
    var backgroundTaskIdentifier: UIBackgroundTaskIdentifier = .invalid

    let cancellation = TelepathChatExportCancellation()
    let historyDisposable = MetaDisposable()
    let sendDisposable = MetaDisposable()

    init(
        key: TelepathChatExportKey,
        context: AccountContext,
        peerId: EnginePeer.Id,
        threadId: Int64?,
        peerTitle: String,
        configuration: TelepathChatExportConfiguration,
        completion: @escaping (Result<TelepathChatExportOutcome, TelepathChatExportError>) -> Void
    ) throws {
        self.key = key
        self.context = context
        self.peerId = peerId
        self.threadId = threadId
        self.peerTitle = peerTitle
        self.configuration = configuration
        self.completion = completion
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }

        let baseDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("TelepathChatExports", isDirectory: true)
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        self.directory = baseDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        self.mediaDirectory = self.directory.appendingPathComponent("media", isDirectory: true)
        try FileManager.default.createDirectory(at: self.mediaDirectory, withIntermediateDirectories: true)
        self.cancellation.add(self.historyDisposable)
        self.cancellation.add(self.sendDisposable)
    }

    /// the bytes the downloads currently in flight are expected to account for. a download that
    /// turns out bigger than the size the server advertised counts with what it has already pulled.
    var inFlightBytes: Int64 {
        return self.activeMediaDownloads.values.reduce(Int64(0)) { partialResult, download in
            let plannedBytes = max(0, self.mediaItems[download.itemIndex].size)
            return partialResult + max(plannedBytes, download.currentBytes)
        }
    }

    /// how much the export may still take in before it hits the configured limit.
    var remainingBudget: Int64 {
        return max(0, self.configuration.mediaSizeLimit - self.completedBytes - self.inFlightBytes)
    }

    func dispose() {
        self.cancellation.dispose()
        self.historyDisposable.dispose()
        for download in self.activeMediaDownloads.values {
            download.disposables.dispose()
        }
        self.activeMediaDownloads.removeAll()
        self.sendDisposable.dispose()
        if let archiveURL = self.archiveURL {
            try? FileManager.default.removeItem(at: archiveURL)
        }
    }

    func endBackgroundTask() {
        if self.backgroundTaskIdentifier != .invalid {
            UIApplication.shared.endBackgroundTask(self.backgroundTaskIdentifier)
            self.backgroundTaskIdentifier = .invalid
        }
    }
}

public final class TelepathChatExportManager {
    public static let shared = TelepathChatExportManager()

    /// files fetched at once. with 1 MB parts most photos and stickers are a single request, so the
    /// export's speed is bound by round trips rather than bandwidth; a few more in flight keep the
    /// connection busy without starving the chat behind it.
    private let maximumConcurrentMediaDownloads = 6
    private let queue = Queue.mainQueue()
    private var operations: [TelepathChatExportKey: TelepathChatExportOperation] = [:]
    private var states: [TelepathChatExportKey: TelepathChatExportState] = [:]
    private let statesPromise = ValuePromise<[TelepathChatExportKey: TelepathChatExportState]>([:], ignoreRepeated: true)

    private init() {
        Queue.concurrentDefaultQueue().async {
            telepathCleanOldChatExports()
        }
    }

    public func state(context: AccountContext, peerId: EnginePeer.Id) -> Signal<TelepathChatExportState?, NoError> {
        let key = TelepathChatExportKey(accountId: context.account.id, peerId: peerId)
        return self.statesPromise.get()
        |> map { states in
            return states[key]
        }
        |> distinctUntilChanged
    }

    public func start(
        context: AccountContext,
        peerId: EnginePeer.Id,
        threadId: Int64?,
        peerTitle: String,
        configuration: TelepathChatExportConfiguration,
        completion: @escaping (Result<TelepathChatExportOutcome, TelepathChatExportError>) -> Void
    ) {
        self.queue.async {
            let key = TelepathChatExportKey(accountId: context.account.id, peerId: peerId)
            guard self.operations[key] == nil else {
                return
            }
            let operation: TelepathChatExportOperation
            do {
                operation = try TelepathChatExportOperation(
                    key: key,
                    context: context,
                    peerId: peerId,
                    threadId: threadId,
                    peerTitle: peerTitle,
                    configuration: configuration,
                    completion: completion
                )
            } catch {
                completion(.failure(.archiveFailed))
                return
            }
            self.operations[key] = operation
            operation.backgroundTaskIdentifier = UIApplication.shared.beginBackgroundTask(withName: "TelepathChatExport") { [weak self, weak operation] in
                guard let self, let operation else {
                    return
                }
                self.queue.async {
                    operation.endBackgroundTask()
                }
            }
            self.publish(operation: operation, phase: .collectingHistory)
            self.prepareHistory(operation: operation)
        }
    }

    public func cancel(context: AccountContext, peerId: EnginePeer.Id) {
        self.queue.async {
            let key = TelepathChatExportKey(accountId: context.account.id, peerId: peerId)
            self.removeOperation(key: key, removeFiles: true)
            // telepath: closing a finished export's panel, which outlives its operation for a moment.
            if self.operations[key] == nil, self.states.removeValue(forKey: key) != nil {
                self.statesPromise.set(self.states)
            }
        }
    }

    private func publish(operation: TelepathChatExportOperation, phase: TelepathChatExportState.Phase) {
        assert(self.queue.isCurrent())
        let activeBytes = operation.activeMediaDownloads.values.reduce(Int64(0)) { partialResult, download in
            return partialResult + download.currentBytes
        }
        self.states[operation.key] = TelepathChatExportState(
            phase: phase,
            completedItems: operation.completedMediaCount,
            totalItems: operation.mediaItems.count,
            receivedBytes: min(operation.totalBytes, operation.completedBytes + activeBytes),
            totalBytes: operation.totalBytes,
            messageCount: operation.messages.count
        )
        self.statesPromise.set(self.states)
    }

    private func removeOperation(key: TelepathChatExportKey, removeFiles: Bool) {
        assert(self.queue.isCurrent())
        guard let operation = self.operations.removeValue(forKey: key) else {
            return
        }
        operation.endBackgroundTask()
        operation.dispose()
        if removeFiles {
            try? FileManager.default.removeItem(at: operation.directory)
        }
        self.states.removeValue(forKey: key)
        self.statesPromise.set(self.states)
    }

    private func fail(operation: TelepathChatExportOperation, error: TelepathChatExportError) {
        assert(self.queue.isCurrent())
        guard self.operations[operation.key] === operation else {
            return
        }
        self.removeOperation(key: operation.key, removeFiles: true)
        operation.completion(.failure(error))
    }

    /// whether the export is still running: false once it was cancelled or replaced.
    private func requireActive(operation: TelepathChatExportOperation) -> Bool {
        guard self.operations[operation.key] === operation else { return false }
        guard !operation.cancellation.isCancelled else {
            self.fail(operation: operation, error: .cancelled)
            return false
        }
        return true
    }

    /// works out what to read: the chat itself, the one thread the export was started in, or the
    /// selected topics of a forum. a forum's topic list is loaded first so every topic has a name.
    private func prepareHistory(operation: TelepathChatExportOperation) {
        assert(self.queue.isCurrent())
        guard self.requireActive(operation: operation) else {
            return
        }
        operation.historyDisposable.set((operation.context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.Peer(id: operation.peerId)
        )
        |> deliverOn(self.queue)).startStrict(next: { [weak self, weak operation] peer in
            guard let self, let operation, self.requireActive(operation: operation) else {
                return
            }
            var isForum = false
            if let peer, case let .channel(channel) = peer, channel.flags.contains(.isForum) {
                isForum = true
            }
            operation.isForum = isForum

            if let threadId = operation.threadId {
                operation.historySources = [threadId]
            } else if isForum, let topicIds = operation.configuration.topicIds {
                operation.historySources = topicIds.sorted().map { Optional($0) }
            } else {
                operation.historySources = [nil]
            }

            guard isForum else {
                self.loadNextHistoryPage(operation: operation)
                return
            }
            operation.historyDisposable.set((operation.context.engine.messages.telepathChatExportForumTopics(peerId: operation.peerId)
            |> deliverOn(self.queue)).startStrict(next: { [weak self, weak operation] topics in
                guard let self, let operation, self.requireActive(operation: operation) else {
                    return
                }
                for topic in topics ?? [] {
                    operation.topics[topic.id] = topic
                }
                self.loadNextHistoryPage(operation: operation)
            }))
        }))
    }

    /// reads the history newest first, one page of 100 at a time, through the requests the chat
    /// itself uses — so service messages are part of the export.
    private func loadNextHistoryPage(operation: TelepathChatExportOperation) {
        assert(self.queue.isCurrent())
        guard self.requireActive(operation: operation) else {
            return
        }
        guard operation.historySourceIndex < operation.historySources.count else {
            operation.historyDisposable.set(nil)
            self.prepareMedia(operation: operation)
            return
        }

        let minDate = operation.configuration.fromDate.map { date in
            Int32(clamping: Int64(floor(date.timeIntervalSince1970)))
        }
        let maxDate = operation.configuration.toDate.map { date in
            Int32(clamping: Int64(floor(date.timeIntervalSince1970)))
        }
        let source = operation.historySources[operation.historySourceIndex]
        let offsetId = operation.historyOffsetId
        // `offset_date` returns what was sent before it, so the first page starts right after `toDate`.
        let offsetDate: Int32 = offsetId == 0 ? (maxDate.map { $0 &+ 1 } ?? 0) : 0

        operation.historyDisposable.set((operation.context.engine.messages.telepathChatExportHistoryPage(
            peerId: operation.peerId,
            threadId: source,
            offsetId: offsetId,
            offsetDate: offsetDate,
            limit: 100
        )
        |> deliverOn(self.queue)).startStrict(next: { [weak self, weak operation] page in
            guard let self, let operation, self.requireActive(operation: operation) else {
                return
            }
            guard let page else {
                operation.historyRetryCount += 1
                if operation.historyRetryCount > 5 {
                    self.fail(operation: operation, error: .historyUnavailable)
                } else {
                    let delay = Double(operation.historyRetryCount) * 1.5
                    self.queue.after(delay) { [weak self, weak operation] in
                        guard let self, let operation else {
                            return
                        }
                        self.loadNextHistoryPage(operation: operation)
                    }
                }
                return
            }
            operation.historyRetryCount = 0
            for (id, topic) in page.topics where operation.topics[id] == nil {
                operation.topics[id] = topic
            }

            var reachedStart = page.messages.isEmpty
            for message in page.messages {
                if let minDate, message.timestamp < minDate {
                    reachedStart = true
                    continue
                }
                if let maxDate, message.timestamp > maxDate {
                    continue
                }
                if operation.seenMessageIds.insert(message.id).inserted {
                    operation.messages.append(message)
                }
            }
            if let oldestId = page.messages.map({ $0.id.id }).min() {
                if offsetId != 0 && oldestId >= offsetId {
                    // the server did not move past the previous page; never loop on it.
                    reachedStart = true
                }
                operation.historyOffsetId = oldestId
            }
            self.publish(operation: operation, phase: .collectingHistory)

            if reachedStart {
                operation.historySourceIndex += 1
                operation.historyOffsetId = 0
            }
            self.loadNextHistoryPage(operation: operation)
        }))
    }

    private func prepareMedia(operation: TelepathChatExportOperation) {
        assert(self.queue.isCurrent())
        guard self.requireActive(operation: operation) else {
            return
        }
        operation.messages.sort { lhs, rhs in
            return lhs.index < rhs.index
        }

        var customEmojiFileIds = Set<Int64>()
        for message in operation.messages {
            customEmojiFileIds.formUnion(telepathChatExportCustomEmojiIds(message))
        }

        guard !customEmojiFileIds.isEmpty else {
            self.prepareMedia(operation: operation, customEmojiFiles: [:])
            return
        }
        operation.historyDisposable.set((operation.context.engine.stickers.resolveInlineStickers(
            fileIds: Array(customEmojiFileIds)
        )
        |> take(1)
        |> deliverOn(self.queue)).startStrict(next: { [weak self, weak operation] files in
            guard let self, let operation, self.requireActive(operation: operation) else {
                return
            }
            operation.historyDisposable.set(nil)
            self.prepareMedia(operation: operation, customEmojiFiles: files)
        }))
    }

    private func prepareMedia(
        operation: TelepathChatExportOperation,
        customEmojiFiles: [Int64: TelegramMediaFile]
    ) {
        assert(self.queue.isCurrent())
        guard self.requireActive(operation: operation) else {
            return
        }
        let candidates = telepathChatExportMediaItems(
            messages: operation.messages,
            configuration: operation.configuration,
            customEmojiFiles: customEmojiFiles
        )
        var uniqueCandidates: [TelepathChatExportMediaItem] = []
        var seenKeys = Set<String>()
        operation.duplicateMediaItems = [:]
        for candidate in candidates {
            let key = telepathChatExportMediaKey(candidate)
            if seenKeys.insert(key).inserted {
                uniqueCandidates.append(candidate)
            } else {
                operation.duplicateMediaItems[key, default: []].append(candidate)
            }
        }
        let selection = telepathChatExportSelectMediaItems(
            uniqueCandidates,
            limit: operation.configuration.mediaSizeLimit
        )
        operation.mediaItems = selection.items
        operation.totalBytes = selection.plannedBytes
        self.publish(operation: operation, phase: operation.mediaItems.isEmpty ? .archiving : .downloadingMedia)
        if operation.mediaItems.isEmpty {
            self.createArchive(operation: operation)
        } else {
            self.startMoreMediaDownloads(operation: operation)
        }
    }

    private func startMoreMediaDownloads(operation: TelepathChatExportOperation) {
        assert(self.queue.isCurrent())
        guard self.requireActive(operation: operation), !operation.hasStartedArchiving else {
            return
        }

        while operation.activeMediaDownloads.count < self.maximumConcurrentMediaDownloads && operation.nextMediaIndex < operation.mediaItems.count {
            guard self.requireActive(operation: operation) else { return }
            let itemIndex = operation.nextMediaIndex
            operation.nextMediaIndex += 1
            let item = operation.mediaItems[itemIndex]
            // the planning pass already fits the whole selection into the limit; this guard is what
            // holds when the advertised sizes turn out to be too optimistic, or are missing entirely.
            let plannedBytes = max(0, item.size)
            let remainingBudget = operation.remainingBudget
            if remainingBudget <= 0 || plannedBytes > remainingBudget {
                operation.totalBytes -= plannedBytes
                operation.completedMediaCount += 1
                continue
            }

            let download = TelepathChatExportMediaDownload(itemIndex: itemIndex)
            operation.cancellation.add(download.disposables)
            operation.activeMediaDownloads[itemIndex] = download
            self.startMediaDownload(operation: operation, download: download)
        }

        guard self.requireActive(operation: operation) else { return }
        self.publish(operation: operation, phase: .downloadingMedia)
        if operation.nextMediaIndex >= operation.mediaItems.count && operation.activeMediaDownloads.isEmpty {
            self.createArchive(operation: operation)
        }
    }

    private func startMediaDownload(operation: TelepathChatExportOperation, download: TelepathChatExportMediaDownload) {
        assert(self.queue.isCurrent())
        guard self.requireActive(operation: operation) else { return }
        let itemIndex = download.itemIndex
        let item = operation.mediaItems[itemIndex]

        if let localPath = item.localPath {
            self.copyMediaDownload(
                operation: operation,
                download: download,
                item: item,
                source: .localFile(localPath),
                downloadedBytes: item.size
            )
            return
        }

        let engineResource = EngineMediaResource(item.resource)
        download.disposables.add(operation.context.engine.resources.fetch(
            reference: item.reference,
            userLocation: .peer(operation.peerId),
            userContentType: telepathChatExportContentType(item.kind),
            // the export wants whole files, not a quick first byte: larger parts take far fewer round trips.
            preferLargeParts: true
        ).startStrict(error: { [weak self, weak operation] _ in
            guard let self, let operation else {
                return
            }
            self.queue.async {
                guard self.requireActive(operation: operation), operation.activeMediaDownloads[itemIndex] === download else {
                    return
                }
                self.completeMediaDownload(operation: operation, download: download, downloadedBytes: nil)
            }
        }))
        download.disposables.add((operation.context.engine.resources.status(resource: engineResource)
        |> deliverOn(self.queue)).startStrict(next: { [weak self, weak operation] status in
            guard let self, let operation, self.requireActive(operation: operation), operation.activeMediaDownloads[itemIndex] === download else {
                return
            }
            switch status {
            case let .Fetching(_, progress), let .Paused(progress):
                download.currentBytes = item.size > 0 ? Int64(Float(item.size) * progress) : 0
            case .Local:
                download.currentBytes = item.size
            case .Remote:
                break
            }
            self.publish(operation: operation, phase: .downloadingMedia)
        }))
        download.disposables.add((operation.context.engine.resources.data(
            resource: engineResource,
            waitUntilFetchStatus: true
        )
        |> filter { $0.isComplete }
        |> take(1)
        |> deliverOn(self.queue)).startStrict(next: { [weak self, weak operation] data in
            guard let self, let operation, self.requireActive(operation: operation), operation.activeMediaDownloads[itemIndex] === download else {
                return
            }

            // `completedBytes` only counts what actually made it into the archive, so this keeps the
            // exported media within the limit even when a file turned out bigger than advertised.
            let downloadedBytes = max(item.size, data.availableSize)
            guard operation.completedBytes + downloadedBytes <= operation.configuration.mediaSizeLimit else {
                self.completeMediaDownload(operation: operation, download: download, downloadedBytes: nil)
                return
            }
            switch item.rendering {
            case .original, .tgs:
                self.copyMediaDownload(
                    operation: operation,
                    download: download,
                    item: item,
                    source: .resource(data),
                    downloadedBytes: downloadedBytes
                )
            }
        }))
    }

    private func copyMediaDownload(
        operation: TelepathChatExportOperation,
        download: TelepathChatExportMediaDownload,
        item: TelepathChatExportMediaItem,
        source: TelepathChatExportMediaSource,
        downloadedBytes: Int64
    ) {
        assert(self.queue.isCurrent())
        let itemIndex = download.itemIndex
        let sequence = itemIndex + 1
        let safeName = telepathChatExportSafeFilename(item.fileName, fallback: "media_\(sequence)")
        let targetName = String(format: "%06d_%@", sequence, safeName)
        let targetURL = operation.mediaDirectory.appendingPathComponent(targetName)

        Queue.concurrentDefaultQueue().async {
            guard !operation.cancellation.isCancelled else {
                self.queue.async { self.fail(operation: operation, error: .cancelled) }
                return
            }
            let copied: Bool
            var path = "media/\(targetName)"
            var fileName = safeName
            var mimeType = item.mimeType
            if item.rendering == .tgs {
                // telepath: animated stickers, gifts and custom emoji are drawn here by the client's own lottie
                // renderer into an animated webp, which any browser plays; the archive keeps no tgs a page cannot play.
                // one that cannot be animated becomes a still png.
                let side: CGFloat
                if case .customEmoji = item.role {
                    side = 100.0
                } else {
                    side = 320.0
                }
                let webpName = ((targetName as NSString).deletingPathExtension as String) + ".webp"
                let pngName = ((targetName as NSString).deletingPathExtension as String) + ".png"
                let pngURL = operation.mediaDirectory.appendingPathComponent(pngName)
                let tgsData = telepathChatExportReadSource(source)
                if let tgsData, telepathChatExportRenderAnimatedSticker(
                    data: tgsData,
                    side: side,
                    outputURL: operation.mediaDirectory.appendingPathComponent(webpName),
                    isCancelled: { operation.cancellation.isCancelled }
                ) {
                    copied = true
                    path = "media/\(webpName)"
                    fileName = ((safeName as NSString).deletingPathExtension as String) + ".webp"
                    mimeType = "image/webp"
                } else if let tgsData, telepathChatExportRenderStickerStill(
                    data: tgsData,
                    side: side,
                    outputURL: pngURL
                ) {
                    copied = true
                    path = "media/\(pngName)"
                    fileName = ((safeName as NSString).deletingPathExtension as String) + ".png"
                    mimeType = "image/png"
                } else {
                    copied = telepathChatExportPlaceFile(source, to: targetURL)
                }
            } else {
                copied = telepathChatExportPlaceFile(source, to: targetURL)
            }
            self.queue.async {
                guard self.requireActive(operation: operation), operation.activeMediaDownloads[itemIndex] === download else {
                    return
                }
                if copied {
                    let uses = [item] + (operation.duplicateMediaItems[telepathChatExportMediaKey(item)] ?? [])
                    for use in uses {
                        var values = operation.attachments[use.messageId] ?? []
                        values.append(TelepathChatExportAttachment(
                            kind: use.kind,
                            path: path,
                            fileName: fileName,
                            mimeType: mimeType,
                            role: use.role
                        ))
                        operation.attachments[use.messageId] = values
                    }
                }
                self.completeMediaDownload(
                    operation: operation,
                    download: download,
                    downloadedBytes: copied ? downloadedBytes : nil
                )
            }
        }
    }

    private func completeMediaDownload(
        operation: TelepathChatExportOperation,
        download: TelepathChatExportMediaDownload,
        downloadedBytes: Int64?
    ) {
        assert(self.queue.isCurrent())
        guard self.requireActive(operation: operation), operation.activeMediaDownloads[download.itemIndex] === download else {
            return
        }
        operation.activeMediaDownloads.removeValue(forKey: download.itemIndex)
        download.disposables.dispose()
        let plannedBytes = max(0, operation.mediaItems[download.itemIndex].size)
        if let downloadedBytes {
            operation.completedBytes += downloadedBytes
            operation.totalBytes += downloadedBytes - plannedBytes
        } else {
            operation.totalBytes -= plannedBytes
        }
        operation.completedMediaCount += 1
        self.startMoreMediaDownloads(operation: operation)
    }

    private func createArchive(operation: TelepathChatExportOperation) {
        assert(self.queue.isCurrent())
        guard self.requireActive(operation: operation), !operation.hasStartedArchiving else {
            return
        }
        operation.hasStartedArchiving = true
        self.publish(operation: operation, phase: .archiving)

        let strings = operation.presentationData.strings
        let nameDisplayOrder = operation.presentationData.nameDisplayOrder
        let isForum = operation.isForum
        let fullDateFormatter = DateFormatter()
        fullDateFormatter.locale = Locale(identifier: "en_US_POSIX")
        fullDateFormatter.dateFormat = "MMM d, yyyy, HH:mm:ss"
        func fullDate(_ timestamp: Int32) -> String {
            return fullDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
        }
        let messages = operation.messages.map { message -> TelepathChatExportRenderableMessage in
            let engineMessage = EngineMessage(message)
            let author: String
            if let peer = engineMessage.author {
                author = peer.displayTitle(strings: strings, displayOrder: nameDisplayOrder)
            } else {
                author = operation.peerTitle
            }
            var forwardedFrom: String?
            if let forwardInfo = engineMessage.forwardInfo {
                if let peer = forwardInfo.author.flatMap(EnginePeer.init) ?? forwardInfo.source.flatMap(EnginePeer.init) {
                    forwardedFrom = peer.displayTitle(strings: strings, displayOrder: nameDisplayOrder)
                } else {
                    forwardedFrom = forwardInfo.authorSignature
                }
            } else {
                forwardedFrom = nil
            }
            if forwardedFrom == nil, let sourceAuthorInfo = message.attributes.first(where: { $0 is SourceAuthorInfoMessageAttribute }) as? SourceAuthorInfoMessageAttribute {
                if let originalAuthor = sourceAuthorInfo.originalAuthor, let peer = message.peers[originalAuthor] {
                    forwardedFrom = EnginePeer(peer).displayTitle(strings: strings, displayOrder: nameDisplayOrder)
                } else {
                    forwardedFrom = sourceAuthorInfo.originalAuthorName
                }
            }

            let topicId: Int64? = isForum ? (message.threadId ?? 1) : nil
            var reply: TelepathChatExportReply?
            if let attribute = message.attributes.first(where: { $0 is ReplyMessageAttribute }) as? ReplyMessageAttribute {
                // a forum message that starts a topic's conversation "replies" to the topic itself.
                let isTopicRoot = topicId.flatMap { Int32(clamping: $0) } == attribute.messageId.id && attribute.quote == nil
                if !isTopicRoot {
                    var quoteAuthor: String?
                    if let quoted = message.attributes.first(where: { $0 is QuotedReplyMessageAttribute }) as? QuotedReplyMessageAttribute {
                        if let peerId = quoted.peerId, let peer = message.peers[peerId] {
                            quoteAuthor = EnginePeer(peer).displayTitle(strings: strings, displayOrder: nameDisplayOrder)
                        } else {
                            quoteAuthor = quoted.authorName
                        }
                    }
                    reply = TelepathChatExportReply(
                        messageId: attribute.messageId.peerId == message.id.peerId ? attribute.messageId.id : 0,
                        quote: attribute.quote?.text.isEmpty == false ? attribute.quote?.text : nil,
                        author: quoteAuthor
                    )
                }
            }

            let attachments = operation.attachments[message.id] ?? []
            let serviceMessage = telepathChatExportServiceMessage(
                message: engineMessage,
                presentationData: operation.presentationData,
                accountPeerId: operation.context.account.peerId
            )
            let content = telepathChatExportContent(
                message: message,
                attachments: attachments,
                presentationData: operation.presentationData
            )
            let richPage = telepathChatExportRichPage(message)
            let richHTML = richPage.map { telepathChatExportRichHTML($0, attachments: attachments) }
            let summary: String
            if let serviceMessage {
                summary = serviceMessage.title.map { "\($0) — \(serviceMessage.text)" } ?? serviceMessage.text
            } else if message.text.isEmpty, let richPage {
                let text = telepathChatExportRichPlainText(richPage)
                summary = text.isEmpty ? TelepathStrings(operation.presentationData.strings).exportSummaryRichMessage : text
            } else {
                let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    summary = content.label.isEmpty ? TelepathStrings(operation.presentationData.strings).exportSummaryMessage : content.label
                } else if content.label.isEmpty {
                    summary = text
                } else {
                    summary = "\(content.label) · \(text)"
                }
            }
            return TelepathChatExportRenderableMessage(
                id: message.id.id,
                timestamp: message.timestamp,
                author: author,
                senderId: (message.author?.id).map(telepathChatExportPeerIdString),
                topicId: topicId,
                forwardedFrom: forwardedFrom,
                reply: reply,
                text: message.text,
                textEntities: message.textEntitiesAttribute?.entities ?? [],
                contentHTML: content.html,
                summary: String(summary.replacingOccurrences(of: "\n", with: " ").prefix(160)),
                isEdited: message.attributes.contains(where: { ($0 as? EditedMessageAttribute)?.isHidden == false }) && serviceMessage == nil,
                sentAt: fullDate(message.timestamp),
                editedAt: (message.attributes.first(where: { $0 is EditedMessageAttribute }) as? EditedMessageAttribute).map { fullDate($0.date) },
                // telepath: deleted messages are not kept, so none is marked as deleted.
                deletedAt: nil,
                richHTML: richHTML,
                incoming: message.flags.contains(.Incoming),
                attachments: attachments,
                serviceMessage: serviceMessage
            )
        }

        var topicRenders: [TelepathChatExportTopicRender]?
        if isForum {
            var createdTopics: [Int64: (title: String, iconColor: Int32)] = [:]
            for message in operation.messages {
                for media in message.media {
                    if let action = media as? TelegramMediaAction, case let .topicCreated(title, iconColor, _) = action.action {
                        createdTopics[Int64(message.id.id)] = (title, iconColor)
                    }
                }
            }
            var orderedTopicIds: [Int64] = []
            var seenTopicIds = Set<Int64>()
            for message in messages.reversed() {
                if let topicId = message.topicId, seenTopicIds.insert(topicId).inserted {
                    orderedTopicIds.append(topicId)
                }
            }
            if orderedTopicIds.count > 1 || operation.threadId == nil && operation.configuration.topicIds?.count != 1 {
                let allTopics = orderedTopicIds.map { topicId -> TelepathChatExportTopicRender in
                    let topic = operation.topics[topicId]
                    let title = topic?.title ?? createdTopics[topicId]?.title ?? (topicId == 1 ? TelepathStrings(operation.presentationData.strings).exportTopicGeneral : TelepathStrings(operation.presentationData.strings).exportTopicTitle(topicId))
                    let color = topic?.iconColor ?? createdTopics[topicId]?.iconColor ?? 0x6FB9F0
                    return TelepathChatExportTopicRender(
                        id: topicId,
                        title: title,
                        color: topicId == 1 ? "#8e8e93" : telepathChatExportCSSColor(color),
                        isClosed: topic?.isClosed ?? false,
                        isPinned: topic?.isPinned ?? false
                    )
                }
                // pinned topics first, the rest by their latest exported message.
                topicRenders = allTopics.filter(\.isPinned) + allTopics.filter { !$0.isPinned }
            }
        }
        let title = operation.peerTitle
        let messageCount = operation.messages.count
        let htmlURL = operation.directory.appendingPathComponent("index.html")
        let contentDirectory = operation.directory
        let accountId = operation.context.account.id.int64
        let peerIdValue = operation.peerId.toInt64()
        let userIdString = String(operation.peerId.id._internalGetInt64Value())
        let isSavedMessages = operation.peerId == operation.context.account.peerId
        let date = Int32(clamping: Int64(Date().timeIntervalSince1970))

        Queue.concurrentDefaultQueue().async {
            guard !operation.cancellation.isCancelled else {
                self.queue.async { self.fail(operation: operation, error: .cancelled) }
                return
            }
            let stored: TelepathExportedChat?
            do {
                let html = telepathChatExportHTML(title: title, messages: messages, topics: topicRenders)
                guard let data = html.data(using: .utf8) else {
                    throw TelepathChatExportError.archiveFailed
                }
                guard !operation.cancellation.isCancelled else { throw TelepathChatExportError.cancelled }
                try data.write(to: htmlURL, options: .atomic)
                stored = TelepathExportedChatsStore.shared.add(
                    accountId: accountId,
                    peerId: peerIdValue,
                    title: title,
                    userIdString: userIdString,
                    isSavedMessages: isSavedMessages,
                    date: date,
                    messageCount: messageCount,
                    contentDirectory: contentDirectory,
                    isCancelled: { operation.cancellation.isCancelled }
                )
            } catch {
                stored = nil
            }

            self.queue.async {
                guard self.requireActive(operation: operation) else {
                    return
                }
                if let stored {
                    operation.endBackgroundTask()
                    self.publish(operation: operation, phase: .ready)
                    let outcome = TelepathChatExportOutcome(
                        entry: stored,
                        title: stored.title,
                        size: stored.size,
                        messageCount: stored.messageCount
                    )
                    operation.completion(.success(outcome))
                    let readyState = self.states[operation.key]
                    self.removeOperation(key: operation.key, removeFiles: true)
                    // telepath: the panel shows the finished export for a moment before it goes.
                    if let readyState {
                        let key = operation.key
                        self.states[key] = readyState
                        self.statesPromise.set(self.states)
                        // the manager is a singleton, and the closures around this one hold it strongly too.
                        self.queue.after(2.5) {
                            guard self.operations[key] == nil, self.states[key]?.phase == .ready else {
                                return
                            }
                            self.states.removeValue(forKey: key)
                            self.statesPromise.set(self.states)
                        }
                    }
                } else {
                    self.fail(operation: operation, error: .archiveFailed)
                }
            }
        }
    }
}

/// identifies one file in the export: the same sticker or custom emoji in several messages is one
/// download and one rendition. custom emoji are rendered smaller, so they are keyed apart.
private func telepathChatExportMediaKey(_ item: TelepathChatExportMediaItem) -> String {
    let source = item.localPath ?? item.resource.id.stringRepresentation
    if case .customEmoji = item.role {
        return "emoji|\(source)"
    } else {
        return "media|\(source)"
    }
}

/// picks the media that fits into the export's size budget, smallest first — a chat's attachments
/// are wildly uneven in size, and taking the small ones first keeps the largest number of them in
/// the archive. everything past the budget is dropped, so the export downloads at most `limit`
/// instead of the sum of every attachment that happens to be smaller than it.
///
/// the result keeps the original chat order: attachment file names are numbered by position.
private func telepathChatExportSelectMediaItems(
    _ items: [TelepathChatExportMediaItem],
    limit: Int64
) -> (items: [TelepathChatExportMediaItem], plannedBytes: Int64) {
    guard limit > 0 else {
        return ([], 0)
    }

    let ascendingBySize = items.enumerated().sorted { lhs, rhs in
        if lhs.element.size != rhs.element.size {
            return lhs.element.size < rhs.element.size
        } else {
            return lhs.offset < rhs.offset
        }
    }

    var isSelected = [Bool](repeating: false, count: items.count)
    var plannedBytes: Int64 = 0
    for (index, item) in ascendingBySize {
        let itemBytes = max(0, item.size)
        if plannedBytes + itemBytes > limit {
            continue
        }
        plannedBytes += itemBytes
        isSelected[index] = true
    }

    var result: [TelepathChatExportMediaItem] = []
    for (index, item) in items.enumerated() where isSelected[index] {
        result.append(item)
    }
    return (result, plannedBytes)
}

private func telepathChatExportMediaItems(
    messages: [EngineRawMessage],
    configuration: TelepathChatExportConfiguration,
    customEmojiFiles: [Int64: TelegramMediaFile]
) -> [TelepathChatExportMediaItem] {
    var result: [TelepathChatExportMediaItem] = []

    func appendFile(
        message: EngineRawMessage,
        file: TelegramMediaFile,
        reference: MediaResourceReference,
        kind: TelepathChatExportMediaKind,
        role: TelepathChatExportMediaRole,
        fallbackBaseName: String
    ) {
        let rendering: TelepathChatExportMediaRendering
        let mimeType: String
        let fallbackExtension: String
        if file.isAnimatedSticker || file.mimeType.lowercased() == "application/x-tgsticker" {
            rendering = .tgs
            mimeType = "application/x-tgsticker"
            fallbackExtension = "tgs"
        } else {
            rendering = .original
            mimeType = file.mimeType
            fallbackExtension = telepathChatExportFileExtension(kind: kind, mimeType: file.mimeType)
        }
        let fallbackName = "\(fallbackBaseName)\(fallbackExtension.isEmpty ? "" : ".\(fallbackExtension)")"
        let fileName: String
        fileName = file.fileName ?? fallbackName
        result.append(TelepathChatExportMediaItem(
            messageId: message.id,
            resource: file.resource,
            reference: reference,
            kind: kind,
            fileName: fileName,
            mimeType: mimeType,
            size: file.size ?? file.resource.size ?? 0,
            role: role,
            rendering: rendering,
            localPath: nil
        ))
    }

    for message in messages {
        let media: [EngineRawMedia]
        if let paidContent = message.paidContent {
            media = paidContent.extendedMedia.compactMap { value in
                if case let .full(media) = value {
                    return media
                } else {
                    return nil
                }
            }
        } else {
            media = message.media
        }
        for value in media {
            if let image = value as? TelegramMediaImage,
               configuration.includePhotos,
               let representation = largestImageRepresentation(image.representations) {
                let reference = ImageMediaReference.message(
                    message: MessageReference(message),
                    media: image
                ).resourceReference(representation.resource)
                result.append(TelepathChatExportMediaItem(
                    messageId: message.id,
                    resource: representation.resource,
                    reference: reference,
                    kind: .photo,
                    fileName: "photo_\(message.id.id).jpg",
                    mimeType: "image/jpeg",
                    size: representation.resource.size ?? Int64(representation.progressiveSizes.last ?? 0),
                    role: .attachment,
                    rendering: .original,
                    localPath: nil
                ))
            } else if let file = value as? TelegramMediaFile,
                      let kind = telepathChatExportFileKind(file, configuration: configuration) {
                let reference = FileMediaReference.message(
                    message: MessageReference(message),
                    media: file
                ).resourceReference(file.resource)
                appendFile(
                    message: message,
                    file: file,
                    reference: reference,
                    kind: kind,
                    role: .attachment,
                    fallbackBaseName: "file_\(message.id.id)"
                )
            }
        }

        if let action = message.media.first(where: { $0 is TelegramMediaAction }) as? TelegramMediaAction,
           let giftFile = telepathChatExportGiftFile(action.action) {
            appendFile(
                message: message,
                file: giftFile,
                reference: FileMediaReference.message(
                    message: MessageReference(message),
                    media: giftFile
                ).resourceReference(giftFile.resource),
                kind: .sticker,
                role: .gift,
                fallbackBaseName: "gift_\(message.id.id)"
            )
        } else if let action = message.media.first(where: { $0 is TelegramMediaAction }) as? TelegramMediaAction,
                  let animationName = telepathChatExportLocalGiftAnimationName(action.action),
                  let path = getAppBundle().path(forResource: animationName, ofType: "tgs") {
            let attributes = try? FileManager.default.attributesOfItem(atPath: path)
            let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
            let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: size)
            result.append(TelepathChatExportMediaItem(
                messageId: message.id,
                resource: resource,
                reference: .standalone(resource: resource),
                kind: .sticker,
                fileName: "gift_\(message.id.id).tgs",
                mimeType: "application/x-tgsticker",
                size: size,
                role: .gift,
                rendering: .tgs,
                localPath: path
            ))
        }

        // a rich message keeps its photos and files inside its page.
        if message.media.isEmpty, let page = telepathChatExportRichPage(message) {
            for value in page.allMedia() {
                guard let mediaId = value.id else {
                    continue
                }
                if let image = value as? TelegramMediaImage,
                   configuration.includePhotos,
                   let representation = largestImageRepresentation(image.representations) {
                    let reference = ImageMediaReference.message(
                        message: MessageReference(message),
                        media: image
                    ).resourceReference(representation.resource)
                    result.append(TelepathChatExportMediaItem(
                        messageId: message.id,
                        resource: representation.resource,
                        reference: reference,
                        kind: .photo,
                        fileName: "photo_\(message.id.id)_\(mediaId.id).jpg",
                        mimeType: "image/jpeg",
                        size: representation.resource.size ?? Int64(representation.progressiveSizes.last ?? 0),
                        role: .richMedia(id: mediaId),
                        rendering: .original,
                        localPath: nil
                    ))
                } else if let file = value as? TelegramMediaFile,
                          let kind = telepathChatExportFileKind(file, configuration: configuration) {
                    appendFile(
                        message: message,
                        file: file,
                        reference: FileMediaReference.message(
                            message: MessageReference(message),
                            media: file
                        ).resourceReference(file.resource),
                        kind: kind,
                        role: .richMedia(id: mediaId),
                        fallbackBaseName: "file_\(message.id.id)_\(mediaId.id)"
                    )
                }
            }
        }

        for fileId in telepathChatExportCustomEmojiIds(message) {
            let file = (message.associatedMedia[EngineMedia.Id(namespace: Namespaces.Media.CloudFile, id: fileId)] as? TelegramMediaFile)
                ?? customEmojiFiles[fileId]
            guard let file else {
                continue
            }
            appendFile(
                message: message,
                file: file,
                reference: FileMediaReference.customEmoji(media: file).resourceReference(file.resource),
                kind: .sticker,
                role: .customEmoji(fileId: fileId),
                fallbackBaseName: "emoji_\(message.id.id)_\(fileId)"
            )
        }
    }
    return result
}

private func telepathChatExportGiftFile(_ action: TelegramMediaActionType) -> TelegramMediaFile? {
    let gift: StarGift?
    switch action {
    case let .starGift(value, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _):
        gift = value
    case let .starGiftUnique(value, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _):
        gift = value
    case let .starGiftPurchaseOffer(value, _, _, _, _):
        gift = value
    case let .starGiftPurchaseOfferDeclined(value, _, _):
        gift = value
    default:
        gift = nil
    }
    guard let gift else {
        return nil
    }
    switch gift {
    case let .generic(gift):
        return gift.file
    case let .unique(gift):
        for attribute in gift.attributes {
            if case let .model(_, file, _, _) = attribute {
                return file
            }
        }
        return nil
    }
}

private func telepathChatExportLocalGiftAnimationName(_ action: TelegramMediaActionType) -> String? {
    let tier: Int32
    switch action {
    case let .giftPremium(_, _, days, _, _, _, _):
        tier = max(3, Int32(round(Float(days) / 30.0)))
    case let .giftCode(_, _, _, _, months, _, _, _, _, _, _):
        tier = max(3, months)
    case let .giftStars(_, _, count, _, _, _), let .prizeStars(count, _, _, _, _):
        if count <= 1000 {
            tier = 3
        } else if count < 2500 {
            tier = 6
        } else {
            tier = 12
        }
    case let .giftTon(_, amount, _, _, _):
        if amount < 10_000_000_000 {
            return "GiftDiamond1"
        } else if amount < 50_000_000_000 {
            return "GiftDiamond2"
        } else {
            return "GiftDiamond3"
        }
    default:
        return nil
    }
    if tier >= 12 {
        return "Gift12"
    } else if tier >= 6 {
        return "Gift6"
    } else {
        return "Gift3"
    }
}

private func telepathChatExportFileKind(
    _ file: TelegramMediaFile,
    configuration: TelepathChatExportConfiguration
) -> TelepathChatExportMediaKind? {
    if file.isInstantVideo {
        return configuration.includeVideoMessages ? .videoMessage : nil
    } else if file.isVoice {
        return configuration.includeVoiceMessages ? .voice : nil
    } else if file.isSticker || file.isAnimatedSticker || file.isVideoSticker {
        return configuration.includeStickers ? .sticker : nil
    } else if file.isAnimated {
        return configuration.includeGifs ? .gif : nil
    } else if file.isVideo {
        return configuration.includeVideos ? .video : nil
    } else {
        return configuration.includeFiles ? .file : nil
    }
}

private func telepathChatExportContentType(_ kind: TelepathChatExportMediaKind) -> MediaResourceUserContentType {
    switch kind {
    case .photo:
        return .image
    case .video, .gif:
        return .video
    case .voice, .videoMessage:
        return .audioVideoMessage
    case .sticker:
        return .sticker
    case .file:
        return .file
    }
}

private func telepathChatExportFileExtension(kind: TelepathChatExportMediaKind, mimeType: String) -> String {
    if let slashIndex = mimeType.firstIndex(of: "/") {
        let value = String(mimeType[mimeType.index(after: slashIndex)...]).lowercased()
        if value.range(of: "^[a-z0-9]{1,8}$", options: .regularExpression) != nil {
            return value == "quicktime" ? "mov" : value
        }
    }
    switch kind {
    case .video, .videoMessage, .gif:
        return "mp4"
    case .voice:
        return "ogg"
    case .sticker:
        return "webp"
    case .photo:
        return "jpg"
    case .file:
        return ""
    }
}

private func telepathChatExportSafeFilename(_ value: String, fallback: String) -> String {
    let invalid = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_. ")).inverted
    let candidate = (value as NSString).lastPathComponent
        .components(separatedBy: invalid)
        .joined(separator: "_")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if candidate.isEmpty || candidate == "." || candidate == ".." {
        return fallback
    }
    return String(candidate.prefix(120))
}

/// the sender id as the profile shows it ("show profile ID"): channels and supergroups carry the
/// `-100` prefix of the bot API, basic groups a minus sign.
private func telepathChatExportPeerIdString(_ peerId: EnginePeer.Id) -> String {
    let rawId = peerId.id._internalGetInt64Value()
    switch peerId.namespace {
    case Namespaces.Peer.CloudChannel:
        return "-100\(rawId)"
    case Namespaces.Peer.CloudGroup:
        return "-\(rawId)"
    default:
        return "\(rawId)"
    }
}

private func telepathChatExportDurationString(_ seconds: Int) -> String {
    let value = max(0, seconds)
    if value >= 3600 {
        return String(format: "%d:%02d:%02d", value / 3600, (value / 60) % 60, value % 60)
    } else {
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

private func telepathChatExportByteString(_ bytes: Int64) -> String {
    return ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
}

private func telepathChatExportCard(icon: String, title: String, subtitle: String?, extraClass: String = "") -> String {
    var result = "<div class=\"card placeholder \(extraClass)\"><span class=\"card-icon\">\(icon)</span><span class=\"card-body\">"
    result.append("<span class=\"card-title\">\(telepathChatExportHTMLEscape(title))</span>")
    if let subtitle, !subtitle.isEmpty {
        result.append("<span class=\"card-sub\">\(telepathChatExportHTMLEscape(subtitle))</span>")
    }
    result.append("</span></div>")
    return result
}

/// describes everything a message carries besides its text: kinds the archive has no file for (a
/// poll, a location, a contact, a link preview…) and placeholders for media the export left out.
/// `label` is the short name used in reply headers and the topic list.
private func telepathChatExportContent(
    message: EngineRawMessage,
    attachments: [TelepathChatExportAttachment],
    presentationData: PresentationData
) -> (html: String, label: String) {
    let hasOrdinaryAttachment = attachments.contains(where: {
        if case .attachment = $0.role {
            return true
        } else {
            return false
        }
    })
    let dateFormatter = DateFormatter()
    dateFormatter.locale = Locale(identifier: "en_US_POSIX")
    dateFormatter.dateFormat = "MMM d, yyyy HH:mm"

    var html = ""
    var label = ""
    func setLabel(_ value: String) {
        if label.isEmpty {
            label = value
        }
    }

    var media: [EngineRawMedia] = message.media
    if let paidContent = message.paidContent {
        var fullMedia: [EngineRawMedia] = []
        var previewCount = 0
        for value in paidContent.extendedMedia {
            switch value {
            case let .full(item):
                fullMedia.append(item)
            case .preview:
                previewCount += 1
            }
        }
        media = fullMedia
        setLabel("Paid media")
        if previewCount > 0 {
            html.append(telepathChatExportCard(icon: "&#11088;", title: "Paid media", subtitle: "\(previewCount) item\(previewCount == 1 ? "" : "s") · \(paidContent.amount) Stars"))
        }
    }

    for value in media {
        if value is TelegramMediaAction {
            continue
        } else if value is TelegramMediaImage {
            setLabel("Photo")
            if !hasOrdinaryAttachment {
                html.append(telepathChatExportCard(icon: "&#128444;", title: "Photo", subtitle: "Not included in this export"))
            }
        } else if let file = value as? TelegramMediaFile {
            var duration: Int?
            var audioTitle: String?
            var audioPerformer: String?
            var stickerAlt: String?
            for attribute in file.attributes {
                switch attribute {
                case let .Video(videoDuration, _, _, _, _, _):
                    duration = Int(videoDuration)
                case let .Audio(_, audioDuration, title, performer, _):
                    duration = audioDuration
                    audioTitle = title
                    audioPerformer = performer
                case let .Sticker(displayText, _, _):
                    stickerAlt = displayText
                default:
                    break
                }
            }
            let durationText = duration.map(telepathChatExportDurationString)
            let sizeText = file.size.map(telepathChatExportByteString)
            let icon: String
            let title: String
            var subtitleParts: [String] = []
            if file.isInstantVideo {
                icon = "&#128249;"
                title = "Video message"
                if let durationText { subtitleParts.append(durationText) }
            } else if file.isVoice {
                icon = "&#127908;"
                title = "Voice message"
                if let durationText { subtitleParts.append(durationText) }
            } else if file.isSticker || file.isAnimatedSticker || file.isVideoSticker {
                icon = stickerAlt.flatMap { $0.isEmpty ? nil : telepathChatExportHTMLEscape($0) } ?? "&#128522;"
                title = "Sticker"
            } else if file.isAnimated {
                icon = "&#127902;"
                title = "GIF"
            } else if file.isVideo {
                icon = "&#127916;"
                title = "Video"
                if let durationText { subtitleParts.append(durationText) }
                if let sizeText { subtitleParts.append(sizeText) }
            } else if file.isMusic {
                icon = "&#127925;"
                let names = [audioPerformer, audioTitle].compactMap { value -> String? in
                    guard let value, !value.isEmpty else { return nil }
                    return value
                }
                title = names.isEmpty ? (file.fileName ?? "Audio") : names.joined(separator: " — ")
                if let durationText { subtitleParts.append(durationText) }
                if let sizeText { subtitleParts.append(sizeText) }
            } else {
                icon = "&#128196;"
                title = file.fileName ?? "File"
                if let sizeText { subtitleParts.append(sizeText) }
            }
            if file.isSticker || file.isAnimatedSticker || file.isVideoSticker {
                setLabel(stickerAlt.flatMap { $0.isEmpty ? nil : "\($0) Sticker" } ?? "Sticker")
            } else {
                setLabel(title)
            }
            if !hasOrdinaryAttachment {
                subtitleParts.append("Not included in this export")
                html.append(telepathChatExportCard(icon: icon, title: title, subtitle: subtitleParts.joined(separator: " · ")))
            }
        } else if let poll = value as? TelegramMediaPoll {
            let isQuiz: Bool
            if case .quiz = poll.kind {
                isQuiz = true
            } else {
                isQuiz = false
            }
            setLabel("\(isQuiz ? "Quiz" : "Poll"): \(poll.text)")
            let totalVoters = poll.results.totalVoters ?? 0
            var kindParts: [String] = []
            if case .anonymous = poll.publicity {
                kindParts.append(isQuiz ? "Anonymous quiz" : "Anonymous poll")
            } else {
                kindParts.append(isQuiz ? "Quiz" : "Public poll")
            }
            if poll.isClosed {
                kindParts.append("Final results")
            }
            html.append("<div class=\"card poll\"><div class=\"card-kind\">\(telepathChatExportHTMLEscape(kindParts.joined(separator: " · ")))</div>")
            html.append("<div class=\"card-title\">\(telepathChatExportHTMLEscape(poll.text))</div>")
            for option in poll.options {
                let voters = poll.results.voters?.first(where: { $0.opaqueIdentifier == option.opaqueIdentifier })
                let count = voters?.count
                var mark = ""
                if voters?.isCorrect == true {
                    mark = " &#10003;"
                } else if voters?.selected == true {
                    mark = " &#8226;"
                }
                html.append("<div class=\"poll-option\"><div class=\"poll-line\">")
                if let count, totalVoters > 0 {
                    let percent = Int((Double(count) / Double(totalVoters) * 100.0).rounded())
                    html.append("<span class=\"poll-percent\">\(percent)%</span>")
                    html.append("<span class=\"poll-text\">\(telepathChatExportHTMLEscape(option.text))\(mark)</span></div>")
                    html.append("<div class=\"poll-bar\" style=\"width:\(max(2, percent))%\"></div>")
                } else {
                    html.append("<span class=\"poll-text\">&#9675; \(telepathChatExportHTMLEscape(option.text))\(mark)</span></div>")
                }
                html.append("</div>")
            }
            if totalVoters > 0 {
                html.append("<div class=\"card-sub\">\(totalVoters) vote\(totalVoters == 1 ? "" : "s")</div>")
            } else {
                html.append("<div class=\"card-sub\">No votes</div>")
            }
            html.append("</div>")
        } else if let todo = value as? TelegramMediaTodo {
            setLabel("Checklist: \(todo.text)")
            let completedIds = Set(todo.completions.map(\.id))
            html.append("<div class=\"card todo\"><div class=\"card-kind\">Checklist · \(completedIds.count) of \(todo.items.count) done</div>")
            html.append("<div class=\"card-title\">\(telepathChatExportHTMLEscape(todo.text))</div>")
            for item in todo.items {
                let done = completedIds.contains(item.id)
                html.append("<div class=\"todo-item\(done ? " done" : "")\"><span class=\"todo-mark\">\(done ? "&#9745;" : "&#9744;")</span>\(telepathChatExportHTMLEscape(item.text))</div>")
            }
            html.append("</div>")
        } else if let map = value as? TelegramMediaMap {
            let isLive = map.liveBroadcastingTimeout != nil
            let title = map.venue?.title ?? (isLive ? "Live location" : "Location")
            setLabel(title)
            let coordinates = String(format: "%.6f, %.6f", map.latitude, map.longitude)
            var subtitle = map.venue?.address ?? ""
            subtitle = subtitle.isEmpty ? coordinates : "\(subtitle) · \(coordinates)"
            let query = (map.venue?.title ?? "Location").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "Location"
            let url = "https://maps.apple.com/?ll=\(map.latitude),\(map.longitude)&q=\(query)"
            html.append("<a class=\"card placeholder link-card\" href=\"\(telepathChatExportHTMLAttributeEscape(url))\"><span class=\"card-icon\">&#128205;</span><span class=\"card-body\"><span class=\"card-title\">\(telepathChatExportHTMLEscape(title))</span><span class=\"card-sub\">\(telepathChatExportHTMLEscape(subtitle))</span></span></a>")
        } else if let contact = value as? TelegramMediaContact {
            let name = [contact.firstName, contact.lastName].filter { !$0.isEmpty }.joined(separator: " ")
            setLabel("Contact: \(name)")
            var subtitle = contact.phoneNumber
            if let peerId = contact.peerId {
                subtitle = subtitle.isEmpty ? "ID \(peerId.id._internalGetInt64Value())" : "\(subtitle) · ID \(peerId.id._internalGetInt64Value())"
            }
            html.append(telepathChatExportCard(icon: "&#128100;", title: name.isEmpty ? "Contact" : name, subtitle: subtitle))
        } else if let dice = value as? TelegramMediaDice {
            setLabel(dice.emoji)
            html.append("<div class=\"dice\">\(telepathChatExportHTMLEscape(dice.emoji))</div>")
            if let value = dice.value {
                html.append("<div class=\"card-sub\">Result: \(value)</div>")
            }
        } else if let game = value as? TelegramMediaGame {
            setLabel("Game: \(game.title)")
            html.append(telepathChatExportCard(icon: "&#127918;", title: game.title, subtitle: game.description))
        } else if let invoice = value as? TelegramMediaInvoice {
            setLabel("Invoice: \(invoice.title)")
            let amount = invoice.currency == "XTR" ? "\(invoice.totalAmount) Stars" : formatCurrencyAmount(invoice.totalAmount, currency: invoice.currency)
            html.append("<div class=\"card\"><div class=\"card-kind\">Invoice · \(telepathChatExportHTMLEscape(amount))</div><div class=\"card-title\">\(telepathChatExportHTMLEscape(invoice.title))</div>")
            if !invoice.description.isEmpty {
                html.append("<div class=\"card-sub pre\">\(telepathChatExportHTMLEscape(invoice.description))</div>")
            }
            html.append("</div>")
        } else if let story = value as? TelegramMediaStory {
            let peerName = message.peers[story.storyId.peerId].map { EnginePeer($0).compactDisplayTitle } ?? ""
            let title = story.isMention ? "Story mention" : "Story"
            setLabel(title)
            html.append(telepathChatExportCard(icon: "&#9711;", title: title, subtitle: peerName.isEmpty ? nil : "from \(peerName)"))
        } else if let webpage = value as? TelegramMediaWebpage {
            if case let .Loaded(content) = webpage.content {
                setLabel(content.title ?? content.websiteName ?? "Link")
                html.append("<a class=\"card link-preview\" href=\"\(telepathChatExportHTMLAttributeEscape(content.url))\">")
                if let siteName = content.websiteName, !siteName.isEmpty {
                    html.append("<div class=\"card-kind\">\(telepathChatExportHTMLEscape(siteName))</div>")
                }
                if let title = content.title, !title.isEmpty {
                    html.append("<div class=\"card-title\">\(telepathChatExportHTMLEscape(title))</div>")
                }
                if let text = content.text, !text.isEmpty {
                    html.append("<div class=\"card-sub pre clamp\">\(telepathChatExportHTMLEscape(text))</div>")
                }
                html.append("</a>")
            }
        } else if let giveaway = value as? TelegramMediaGiveaway {
            let prize: String
            switch giveaway.prize {
            case let .premium(months):
                prize = "\(giveaway.quantity) × Telegram Premium for \(months) month\(months == 1 ? "" : "s")"
            case let .stars(amount):
                prize = "\(amount) Stars for \(giveaway.quantity) winner\(giveaway.quantity == 1 ? "" : "s")"
            }
            setLabel("Giveaway")
            var subtitle = "Until \(dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(giveaway.untilDate))))"
            if let description = giveaway.prizeDescription, !description.isEmpty {
                subtitle = "\(description) · \(subtitle)"
            }
            html.append(telepathChatExportCard(icon: "&#127873;", title: "Giveaway: \(prize)", subtitle: subtitle))
        } else if let results = value as? TelegramMediaGiveawayResults {
            setLabel("Giveaway results")
            var subtitle = "\(results.winnersCount) winner\(results.winnersCount == 1 ? "" : "s")"
            if results.unclaimedCount > 0 {
                subtitle.append(" · \(results.unclaimedCount) unclaimed")
            }
            html.append(telepathChatExportCard(icon: "&#127942;", title: "Giveaway results", subtitle: subtitle))
        } else if value is TelegramMediaExpiredContent {
            setLabel("Expired media")
            html.append(telepathChatExportCard(icon: "&#8987;", title: "Expired media", subtitle: "The self-destructing media is no longer available"))
        } else if value is TelegramMediaUnsupported {
            setLabel("Unsupported message")
            html.append(telepathChatExportCard(icon: "&#9888;", title: "Unsupported message", subtitle: "This message type is not supported"))
        }
    }
    return (html, label)
}

private func telepathChatExportServiceMessage(
    message: EngineMessage,
    presentationData: PresentationData,
    accountPeerId: EnginePeer.Id
) -> TelepathChatExportServiceMessage? {
    guard let action = message.media.first(where: { $0 is TelegramMediaAction }) as? TelegramMediaAction else {
        return nil
    }

    let serviceText: (Bool) -> String? = { forAdditionalServiceMessage in
        let value = universalServiceMessageString(
            presentationData: (presentationData.theme, presentationData.chatWallpaper),
            strings: presentationData.strings,
            nameDisplayOrder: presentationData.nameDisplayOrder,
            dateTimeFormat: presentationData.dateTimeFormat,
            message: message,
            accountPeerId: accountPeerId,
            forChatList: false,
            forForumOverview: false,
            forAdditionalServiceMessage: forAdditionalServiceMessage
        )?.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value, !value.isEmpty {
            return value
        } else {
            return nil
        }
    }

    if telepathChatExportIsGiftServiceAction(action.action) {
        let primaryText = serviceText(false)
        let additionalText = serviceText(true)
        return telepathChatExportGiftServiceMessage(
            action: action.action,
            message: message,
            presentationData: presentationData,
            accountPeerId: accountPeerId,
            primaryText: primaryText,
            additionalText: additionalText
        )
    } else {
        return TelepathChatExportServiceMessage(
            kind: .standard,
            title: nil,
            text: serviceText(false) ?? telepathChatExportServiceFallbackText(action.action, strings: TelepathStrings(presentationData.strings)),
            detail: nil,
            giftAppearance: nil
        )
    }
}

private func telepathChatExportGiftServiceMessage(
    action: TelegramMediaActionType,
    message: EngineMessage,
    presentationData: PresentationData,
    accountPeerId: EnginePeer.Id,
    primaryText: String?,
    additionalText: String?
) -> TelepathChatExportServiceMessage {
    let strings = presentationData.strings
    let incoming = message.flags.contains(.Incoming)
    var title = strings.Notification_Gift
    var text = additionalText ?? primaryText ?? title
    var detail: String?
    var ribbon: String?
    var innerColor: String?
    var outerColor: String?
    var textColor: String?
    var attributes: [TelepathChatExportGiftAttribute] = []

    func peerName(_ peerId: EnginePeer.Id?) -> String {
        guard let peerId, let peer = message.peers[peerId] else {
            return ""
        }
        return EnginePeer(peer).compactDisplayTitle
    }

    switch action {
    case let .giftPremium(_, _, days, _, _, giftText, _):
        let months = max(1, Int32(round(Float(days) / 30.0)))
        if days < 30 {
            title = strings.Notification_PremiumGift_DaysTitle(days)
        } else if months == 12 {
            title = strings.Notification_PremiumGift_YearsTitle(1)
        } else {
            title = strings.Notification_PremiumGift_MonthsTitle(months)
        }
        text = giftText?.isEmpty == false ? giftText! : strings.Notification_PremiumGift_SubscriptionDescription
    case let .giftCode(_, fromGiveaway, isUnclaimed, boostPeerId, months, _, _, _, _, giftText, _):
        if let boostPeerId {
            let channelName = peerName(boostPeerId)
            title = isUnclaimed ? strings.Notification_PremiumPrize_Unclaimed : strings.Notification_PremiumPrize_Title
            if isUnclaimed {
                text = strings.Notification_PremiumPrize_UnclaimedText(channelName, strings.Notification_PremiumPrize_Months(months)).string
            } else if fromGiveaway {
                text = strings.Notification_PremiumPrize_GiveawayText(channelName, strings.Notification_PremiumPrize_Months(months)).string
            } else {
                text = strings.Notification_PremiumPrize_GiftText(channelName, strings.Notification_PremiumPrize_Months(months)).string
            }
        } else {
            title = months == 12 ? strings.Notification_PremiumGift_YearsTitle(1) : strings.Notification_PremiumGift_MonthsTitle(months)
            text = giftText?.isEmpty == false ? giftText! : strings.Notification_PremiumGift_SubscriptionDescription
        }
    case let .giftStars(_, _, count, _, _, _):
        title = strings.Notification_StarsGift_Title(Int32(clamping: count))
        text = incoming ? strings.Notification_StarsGift_Subtitle : strings.Notification_StarsGift_SubtitleYou(peerName(message.id.peerId)).string
    case let .giftTon(_, _, _, cryptoAmount, _):
        title = "TON \(formatTonAmountText(cryptoAmount ?? 0, dateTimeFormat: presentationData.dateTimeFormat, maxDecimalPositions: 3))"
        text = incoming ? strings.Notification_Ton_Subtitle : strings.Notification_Ton_SubtitleYou(peerName(message.id.peerId)).string
    case let .prizeStars(amount, _, boostPeerId, _, _):
        title = strings.Notification_StarsGiveaway_Title
        let stars = strings.Notification_StarsGiveaway_Subtitle_Stars(Int32(clamping: amount))
        text = strings.Notification_StarsGiveaway_Subtitle(peerName(boostPeerId), stars).string
    case let .starGift(gift, _, giftText, _, _, _, _, _, _, _, _, _, _, _, senderPeerId, _, _, _, _, _, _, _):
        if case let .generic(gift) = gift {
            let senderName = peerName(senderPeerId) .isEmpty ? (message.author?.compactDisplayTitle ?? "") : peerName(senderPeerId)
            if message.id.peerId == accountPeerId {
                title = strings.Notification_StarGift_Purchased_Title
            } else if !senderName.isEmpty {
                title = strings.Notification_StarGift_Title(senderName).string
            } else {
                title = strings.Gift_View_Unknown_Title
            }
            text = giftText?.isEmpty == false ? giftText! : (additionalText ?? strings.Notification_StarGift_Bot_Subtitle)
            if let availability = gift.availability {
                ribbon = strings.Notification_StarGift_OneOf("\(availability.total)").string
            }
        }
    case let .starGiftUnique(gift, isUpgrade, _, _, _, _, _, _, _, _, _, _, _, _, _, _, fromOffer, _, _, _, _, _):
        if case let .unique(gift) = gift {
            if isUpgrade {
                title = strings.Notification_StarGift_Upgraded_Title
            } else if message.id.peerId == accountPeerId {
                title = strings.Notification_StarGift_Purchased_Title
            } else if let author = message.author?.compactDisplayTitle, !author.isEmpty {
                title = strings.Notification_StarGift_Title(author).string
            } else {
                title = strings.Notification_StarGift_TitleShort
            }
            text = "\(gift.title) #\(formatCollectibleNumber(gift.number, dateTimeFormat: presentationData.dateTimeFormat))"
            ribbon = fromOffer ? strings.Notification_StarGift_Sold : strings.Notification_StarGift_Gift
            for attribute in gift.attributes {
                switch attribute {
                case let .model(name, _, _, _):
                    attributes.append(TelepathChatExportGiftAttribute(title: strings.Notification_StarGift_Model, value: name))
                case let .backdrop(name, _, inner, outer, _, giftTextColor, _):
                    attributes.append(TelepathChatExportGiftAttribute(title: strings.Notification_StarGift_Backdrop, value: name))
                    innerColor = telepathChatExportCSSColor(inner)
                    outerColor = telepathChatExportCSSColor(outer)
                    textColor = telepathChatExportCSSColor(giftTextColor)
                case let .pattern(name, _, _):
                    attributes.append(TelepathChatExportGiftAttribute(title: strings.Notification_StarGift_Symbol, value: name))
                default:
                    break
                }
            }
        }
    case let .starGiftPurchaseOffer(gift, _, _, _, _), let .starGiftPurchaseOfferDeclined(gift, _, _):
        if case let .unique(gift) = gift {
            title = gift.title
            text = additionalText ?? primaryText ?? "#\(formatCollectibleNumber(gift.number, dateTimeFormat: presentationData.dateTimeFormat))"
            ribbon = strings.Notification_StarGift_Gift
        }
    default:
        break
    }

    if let primaryText, primaryText != text, primaryText != strings.Notification_Gift {
        detail = primaryText
    }
    return TelepathChatExportServiceMessage(
        kind: .gift,
        title: title,
        text: text,
        detail: detail,
        giftAppearance: TelepathChatExportGiftAppearance(
            ribbon: ribbon,
            innerColor: innerColor,
            outerColor: outerColor,
            textColor: textColor,
            attributes: attributes
        )
    )
}

private func telepathChatExportCSSColor(_ value: Int32) -> String {
    return String(format: "#%06x", UInt32(bitPattern: value) & 0x00ffffff)
}

private func telepathChatExportIsGiftServiceAction(_ action: TelegramMediaActionType) -> Bool {
    switch action {
    case .giftPremium, .giftCode, .giftStars, .prizeStars, .starGift, .starGiftUnique, .giftTon, .starGiftPurchaseOffer, .starGiftPurchaseOfferDeclined:
        return true
    default:
        return false
    }
}

private func telepathChatExportServiceFallbackText(_ action: TelegramMediaActionType, strings: TelepathStrings) -> String {
    switch action {
    case .historyCleared:
        return strings.exportServiceHistoryCleared
    case .channelMigratedFromGroup, .groupMigratedToChannel:
        return strings.exportServiceGroupUpgraded
    default:
        return strings.exportServiceMessage
    }
}

private func telepathChatExportMessageAttributes(_ message: TelepathChatExportRenderableMessage) -> String {
    var result = " id=\"message-\(message.id)\" data-mid=\"\(message.id)\""
    if let senderId = message.senderId {
        result.append(" data-sender=\"\(telepathChatExportHTMLAttributeEscape(senderId))\"")
    }
    if let topicId = message.topicId {
        result.append(" data-topic=\"\(topicId)\"")
    }
    result.append(" data-sent=\"\(telepathChatExportHTMLAttributeEscape(message.sentAt))\"")
    if let editedAt = message.editedAt {
        result.append(" data-edited=\"\(telepathChatExportHTMLAttributeEscape(editedAt))\"")
    }
    if let deletedAt = message.deletedAt {
        result.append(" data-deleted=\"\(telepathChatExportHTMLAttributeEscape(deletedAt))\"")
    }
    return result
}

/// renders one run of messages (a whole chat, or one forum topic) as rows with day separators.
private func telepathChatExportMessagesHTML(
    _ messages: [TelepathChatExportRenderableMessage],
    messagesById: [Int32: TelepathChatExportRenderableMessage],
    timeFormatter: DateFormatter,
    dayFormatter: DateFormatter
) -> String {
    var body = ""
    var previousDay = ""
    var previousAuthorKey = ""
    for message in messages {
        let date = Date(timeIntervalSince1970: TimeInterval(message.timestamp))
        let day = dayFormatter.string(from: date)
        if day != previousDay {
            previousDay = day
            previousAuthorKey = ""
            body.append("<div class=\"day\"><span>\(telepathChatExportHTMLEscape(day))</span></div>")
        }
        let attributes = telepathChatExportMessageAttributes(message)

        if let serviceMessage = message.serviceMessage {
            previousAuthorKey = ""
            body.append(telepathChatExportServiceMessageHTML(
                serviceMessage,
                attachments: message.attachments,
                attributes: attributes,
                time: timeFormatter.string(from: date)
            ))
            continue
        }

        let ordinaryAttachments = message.attachments.filter {
            if case .attachment = $0.role {
                return true
            } else {
                return false
            }
        }
        let text = message.text
        var contentHTML = message.contentHTML
        if text.isEmpty && ordinaryAttachments.isEmpty && contentHTML.isEmpty && message.richHTML == nil {
            contentHTML = "<div class=\"card placeholder\"><span class=\"card-icon\">&#9888;</span><span class=\"card-body\"><span class=\"card-title\">Unsupported message</span></span></div>"
        }

        let side = message.incoming ? "in" : "out"
        let authorKey = "\(message.incoming ? "i" : "o")-\(message.author)"
        let grouped = authorKey == previousAuthorKey
        previousAuthorKey = authorKey
        let showAuthor = message.incoming && !grouped

        let richClass = message.richHTML != nil ? " rich-bubble" : ""
        body.append("<div class=\"row \(side) \(grouped ? "grouped" : "first")\(message.deletedAt != nil ? " deleted" : "")\"\(attributes)>")
        body.append("<div class=\"bubble\(richClass)\">")
        if showAuthor {
            body.append("<div class=\"author\">\(telepathChatExportHTMLEscape(message.author))</div>")
        }
        if let forwardedFrom = message.forwardedFrom {
            body.append("<div class=\"forwarded\">Forwarded from \(telepathChatExportHTMLEscape(forwardedFrom))</div>")
        }
        if let reply = message.reply {
            let target = reply.messageId != 0 ? messagesById[reply.messageId] : nil
            let replyAuthor = reply.author ?? target?.author ?? "Message"
            let replyText = reply.quote ?? target?.summary ?? (reply.messageId != 0 ? "Message #\(reply.messageId)" : "")
            if target != nil {
                body.append("<a class=\"reply\" href=\"#message-\(reply.messageId)\" data-reply=\"\(reply.messageId)\">")
            } else {
                body.append("<div class=\"reply\">")
            }
            body.append("<div class=\"reply-author\">\(telepathChatExportHTMLEscape(replyAuthor))</div>")
            if !replyText.isEmpty {
                body.append("<div class=\"reply-text\">\(telepathChatExportHTMLEscape(replyText))</div>")
            }
            body.append(target != nil ? "</a>" : "</div>")
        }
        if !text.isEmpty {
            let textHTML = telepathChatExportMessageTextHTML(
                text,
                entities: message.textEntities,
                attachments: message.attachments
            )
            body.append("<div class=\"text\">\(textHTML)</div>")
        }
        if let richHTML = message.richHTML {
            body.append(richHTML)
        }
        for attachment in ordinaryAttachments {
            body.append(telepathChatExportAttachmentHTML(attachment))
        }
        body.append(contentHTML)
        let timeText = timeFormatter.string(from: date)
        body.append("<span class=\"time\">\(message.deletedAt != nil ? "<span class=\"deleted-mark\">deleted</span> " : "")\(message.isEdited ? "edited " : "")\(telepathChatExportHTMLEscape(timeText))</span>")
        body.append("</div></div>")
    }
    return body
}

private func telepathChatExportHTML(
    title: String,
    messages: [TelepathChatExportRenderableMessage],
    topics: [TelepathChatExportTopicRender]?
) -> String {
    let timeFormatter = DateFormatter()
    timeFormatter.locale = Locale(identifier: "en_US_POSIX")
    timeFormatter.dateFormat = "HH:mm:ss"
    let dayFormatter = DateFormatter()
    dayFormatter.locale = Locale(identifier: "en_US_POSIX")
    dayFormatter.dateFormat = "MMMM d, yyyy"
    let shortTimeFormatter = DateFormatter()
    shortTimeFormatter.locale = Locale(identifier: "en_US_POSIX")
    shortTimeFormatter.dateFormat = "HH:mm"
    let shortDayFormatter = DateFormatter()
    shortDayFormatter.locale = Locale(identifier: "en_US_POSIX")
    shortDayFormatter.dateFormat = "MMM d, yyyy"

    var messagesById: [Int32: TelepathChatExportRenderableMessage] = [:]
    for message in messages {
        messagesById[message.id] = message
    }

    func countText(_ count: Int) -> String {
        return "\(count) message\(count == 1 ? "" : "s")"
    }

    let summaryText = "\(countText(messages.count)) · exported by telepath"
    var body = ""
    if let topics, !topics.isEmpty {
        var messagesByTopic: [Int64: [TelepathChatExportRenderableMessage]] = [:]
        for message in messages {
            messagesByTopic[message.topicId ?? 1, default: []].append(message)
        }
        let calendar = Calendar(identifier: .gregorian)
        body.append("<section id=\"topic-list\" class=\"topic-list\">")
        for topic in topics {
            let topicMessages = messagesByTopic[topic.id] ?? []
            let lastMessage = topicMessages.last
            var dateText = ""
            if let lastMessage {
                let date = Date(timeIntervalSince1970: TimeInterval(lastMessage.timestamp))
                dateText = calendar.isDateInToday(date) ? shortTimeFormatter.string(from: date) : shortDayFormatter.string(from: date)
            }
            let iconText = topic.id == 1 ? "#" : telepathChatExportHTMLEscape(String(topic.title.prefix(1)).uppercased())
            body.append("<a class=\"topic\" href=\"#topic-\(topic.id)\">")
            body.append("<div class=\"topic-icon\(topic.id == 1 ? " general" : "")\" style=\"--c:\(topic.color)\">\(iconText)</div>")
            body.append("<div class=\"topic-body\"><div class=\"topic-top\"><span class=\"topic-title\">\(telepathChatExportHTMLEscape(topic.title))")
            if topic.isClosed {
                body.append(" <span class=\"topic-flag\" title=\"Closed\">&#128274;</span>")
            }
            if topic.isPinned {
                body.append(" <span class=\"topic-flag\" title=\"Pinned\">&#128204;</span>")
            }
            body.append("</span><span class=\"topic-date\">\(telepathChatExportHTMLEscape(dateText))</span></div>")
            if let lastMessage {
                body.append("<div class=\"topic-preview\">")
                if lastMessage.serviceMessage == nil {
                    body.append("<span class=\"topic-preview-author\">\(telepathChatExportHTMLEscape(lastMessage.author)): </span>")
                }
                body.append("\(telepathChatExportHTMLEscape(lastMessage.summary))</div>")
            }
            body.append("<div class=\"topic-count\">\(countText(topicMessages.count))</div>")
            body.append("</div></a>")
        }
        body.append("</section>")
        for topic in topics {
            let topicMessages = messagesByTopic[topic.id] ?? []
            body.append("<section class=\"chat\" id=\"chat-\(topic.id)\" data-topic=\"\(topic.id)\" data-title=\"\(telepathChatExportHTMLAttributeEscape(topic.title))\" data-summary=\"\(telepathChatExportHTMLAttributeEscape("\(title) · \(countText(topicMessages.count))"))\" hidden>")
            body.append(telepathChatExportMessagesHTML(topicMessages, messagesById: messagesById, timeFormatter: timeFormatter, dayFormatter: dayFormatter))
            body.append("</section>")
        }
    } else {
        body.append("<section class=\"chat\">")
        body.append(telepathChatExportMessagesHTML(messages, messagesById: messagesById, timeFormatter: timeFormatter, dayFormatter: dayFormatter))
        body.append("</section>")
    }

    let escapedTitle = telepathChatExportHTMLEscape(title)
    let hasTopicList = topics?.isEmpty == false
    return """
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
      <title>\(escapedTitle)</title>
      <style>
        :root {
          color-scheme: light dark;
          --bg:#ffffff; --text:#000000; --muted:#8a8a8e;
          --in-bg:#e9e9eb; --in-text:#000000;
          --out-bg:#3a83f7; --out-text:#ffffff;
          --author:#3a83f7;
          --sep:rgba(60,60,67,0.12);
          --pill-bg:rgba(120,120,128,0.14); --pill-text:#6a6a6e;
          --header-bg:rgba(255,255,255,0.72);
          --file-bg:rgba(120,120,128,0.12);
          --reply-bg:rgba(58,131,247,0.1);
          --menu-bg:rgba(249,249,249,0.86); --menu-press:rgba(0,0,0,0.08);
          --gift-bg:#fff9e8; --gift-border:#e4c56d; --gift-title:#8a6415;
        }
        @media (prefers-color-scheme:dark) {
          :root {
            --bg:#000000; --text:#ffffff; --muted:#98989f;
            --in-bg:#262628; --in-text:#ffffff;
            --out-bg:#3a83f7; --out-text:#ffffff;
            --author:#6ab0ff;
            --sep:rgba(84,84,88,0.4);
            --pill-bg:rgba(120,120,128,0.24); --pill-text:#b0b0b6;
            --header-bg:rgba(20,20,22,0.72);
            --file-bg:rgba(120,120,128,0.2);
            --reply-bg:rgba(106,176,255,0.12);
            --menu-bg:rgba(37,37,39,0.86); --menu-press:rgba(255,255,255,0.1);
            --gift-bg:#2d281d; --gift-border:#7c682f; --gift-title:#edcc70;
          }
        }
        * { box-sizing:border-box; -webkit-text-size-adjust:100%; -webkit-tap-highlight-color:transparent; }
        [hidden] { display:none !important; }
        body { margin:0; background:var(--bg); color:var(--text);
          font:16px/1.4 -apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Roboto,sans-serif; }
        header { position:sticky; top:0; z-index:2; background:var(--header-bg);
          -webkit-backdrop-filter:saturate(180%) blur(20px); backdrop-filter:saturate(180%) blur(20px);
          border-bottom:0.5px solid var(--sep); padding-top:env(safe-area-inset-top); }
        .header-inner { position:relative; max-width:720px; margin:auto; padding:12px 16px; }
        .header-inner.with-back { padding-left:92px; padding-right:92px; text-align:center; }
        .back { position:absolute; left:8px; top:50%; transform:translateY(-50%); color:var(--author);
          text-decoration:none; font-size:17px; padding:6px 8px; }
        h1 { margin:0; font-size:17px; font-weight:600; letter-spacing:-0.2px;
          white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
        .summary { margin-top:2px; color:var(--muted); font-size:13px;
          white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
        main { max-width:720px; margin:auto; padding:6px 10px calc(40px + env(safe-area-inset-bottom)); }
        .topic-list { padding:0 6px; }
        .topic { display:flex; align-items:center; gap:12px; padding:10px 0; color:inherit;
          text-decoration:none; border-bottom:0.5px solid var(--sep); }
        .topic:active { opacity:.6; }
        .topic-icon { flex:none; width:44px; height:44px; display:flex; align-items:center; justify-content:center;
          border-radius:50% 50% 50% 16%; background:var(--c); color:#fff; font-size:19px; font-weight:700; }
        .topic-icon.general { border-radius:50%; font-size:22px; }
        .topic-body { flex:1; min-width:0; }
        .topic-top { display:flex; align-items:baseline; justify-content:space-between; gap:8px; }
        .topic-title { font-weight:600; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
        .topic-flag { font-size:12px; }
        .topic-date { flex:none; color:var(--muted); font-size:13px; }
        .topic-preview { color:var(--muted); font-size:14px; line-height:1.3; margin-top:1px;
          display:-webkit-box; -webkit-line-clamp:2; -webkit-box-orient:vertical; overflow:hidden; }
        .topic-preview-author { color:var(--text); }
        .topic-count { color:var(--muted); font-size:12px; margin-top:2px; }
        .day { display:flex; justify-content:center; margin:16px 0 12px; }
        .day span { background:var(--pill-bg); color:var(--pill-text);
          font-size:12px; font-weight:600; padding:4px 12px; border-radius:20px; }
        .system { display:flex; justify-content:center; margin:8px 0; }
        .system.standard > span { background:var(--pill-bg); color:var(--pill-text);
          max-width:88%; padding:4px 12px; border-radius:20px; text-align:center;
          white-space:pre-wrap; overflow-wrap:anywhere; font-size:12px; }
        .system.gift { margin:12px 0; }
        .gift-card { position:relative; width:min(220px,calc(100vw - 40px)); min-height:240px;
          padding:8px 14px 10px; overflow:hidden; text-align:center;
          border:1px solid var(--gift-border); border-radius:18px; background:var(--gift-bg); }
        .gift-media { display:flex; align-items:center; justify-content:center; height:132px; }
        .gift-media img, .gift-media video { display:block; width:120px; height:120px; object-fit:contain; }
        .gift-placeholder { color:var(--gift-title); font-size:76px; line-height:1; }
        .gift-title { color:var(--gift-title); font-size:15px; font-weight:600; line-height:1.25; }
        .gift-text { margin-top:3px; white-space:pre-wrap; font-size:13px; line-height:1.3; }
        .gift-detail { margin-top:7px; white-space:pre-wrap; font-size:12px; line-height:1.3; opacity:.78; }
        .gift-attributes { display:grid; grid-template-columns:auto auto; justify-content:center;
          column-gap:6px; row-gap:3px; margin-top:9px; font-size:12px; }
        .gift-attribute-title { text-align:right; opacity:.68; }
        .gift-attribute-value { text-align:left; font-weight:600; }
        .gift-ribbon { position:absolute; top:17px; right:-34px; width:120px; padding:3px 0;
          transform:rotate(45deg); background:rgba(0,0,0,.18); color:inherit;
          font-size:10px; font-weight:700; }
        .gift-time { margin-top:6px; color:var(--muted); font-size:11px; }
        .row { display:flex; margin-top:2px; padding:0 4px; }
        .row.first { margin-top:10px; }
        .row.out { justify-content:flex-end; }
        .bubble { max-width:78%; padding:7px 11px 6px; border-radius:20px;
          background:var(--in-bg); color:var(--in-text); position:relative;
          overflow-wrap:anywhere; word-break:break-word; }
        .row.in .bubble { border-bottom-left-radius:7px; }
        .row.out .bubble { background:var(--out-bg); color:var(--out-text); border-bottom-right-radius:7px; }
        @media (hover:none) and (pointer:coarse) {
          [data-mid] .bubble, [data-mid] > span, [data-mid] .gift-card {
            -webkit-user-select:none; user-select:none; -webkit-touch-callout:none; }
          [data-mid] img, [data-mid] video { -webkit-touch-callout:none; }
        }
        .author { font-size:13px; font-weight:600; color:var(--author); margin-bottom:1px; }
        .forwarded { font-size:13px; font-weight:600; color:var(--author); margin-bottom:2px; }
        .reply { display:block; margin:2px 0 4px; padding:3px 8px; border-left:3px solid var(--author);
          border-radius:6px; background:var(--reply-bg); color:inherit; text-decoration:none; font-size:13px; line-height:1.3; }
        .reply-author { font-weight:600; color:var(--author); }
        .reply-text { opacity:.85; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
        .row.out .reply { border-left-color:#fff; background:rgba(255,255,255,0.18); }
        .row.out .reply-author { color:#fff; }
        .text { white-space:pre-wrap; font-size:16px; line-height:1.35; }
        .custom-emoji { display:inline-block; width:1.35em; height:1.35em; object-fit:contain;
          vertical-align:-0.3em; }
        .time { display:block; text-align:right; font-size:11px; color:var(--muted); margin-top:1px; }
        .row.out .time { color:rgba(255,255,255,0.72); }
        .media { display:block; margin-top:4px; border-radius:14px; overflow:hidden; line-height:0; }
        .media img, .media video { display:block; width:auto; max-width:100%; max-height:440px; }
        img.sticker, video.sticker { display:block; width:150px; height:150px;
          max-width:100%; object-fit:contain; background:transparent; }
        audio { display:block; width:min(100%,300px); margin-top:6px; }
        .file { display:flex; align-items:center; gap:8px; min-height:40px; margin-top:4px;
          padding:8px 12px; border-radius:12px; background:var(--file-bg);
          color:inherit; text-decoration:none; font-size:14px; overflow-wrap:anywhere; }
        .row.out .file { background:rgba(255,255,255,0.18); }
        .card { display:block; margin-top:4px; padding:8px 11px; border-radius:12px; background:var(--file-bg);
          color:inherit; text-decoration:none; font-size:14px; line-height:1.3; min-width:200px; }
        .row.out .card { background:rgba(255,255,255,0.18); }
        .card.placeholder { display:flex; align-items:center; gap:10px; }
        .card-icon { flex:none; font-size:24px; line-height:1; }
        .card-body { display:flex; flex-direction:column; min-width:0; }
        .card-kind { font-size:12px; font-weight:600; opacity:.7; margin-bottom:2px; }
        .card-title { font-weight:600; }
        .card-sub { font-size:13px; opacity:.75; margin-top:1px; }
        .card-sub.pre { white-space:pre-wrap; }
        .card-sub.clamp { display:-webkit-box; -webkit-line-clamp:4; -webkit-box-orient:vertical; overflow:hidden; }
        .link-preview { border-left:3px solid var(--author); border-radius:6px 12px 12px 6px; }
        .row.out .link-preview { border-left-color:#fff; }
        .poll-option { margin-top:8px; }
        .poll-line { display:flex; gap:8px; }
        .poll-percent { flex:none; min-width:36px; font-weight:600; }
        .poll-bar { height:4px; margin-top:3px; margin-left:44px; border-radius:2px; background:currentColor; opacity:.55; }
        .poll .card-sub { margin-top:8px; }
        .todo-item { margin-top:6px; }
        .todo-item.done { opacity:.7; text-decoration:line-through; }
        .todo-mark { margin-right:6px; }
        .dice { font-size:64px; line-height:1.1; text-align:center; }
        .text a, .rich a, .card-sub a { color:var(--author); }
        .row.out .text a, .row.out .rich a { color:#fff; text-decoration:underline; }
        .entity { color:var(--author); }
        .row.out .entity { color:#fff; text-decoration:underline; }
        code { font-family:ui-monospace,"SF Mono",Menlo,monospace; font-size:0.88em;
          padding:1px 4px; border-radius:5px; background:rgba(120,120,128,0.18); }
        pre.code-block { margin:4px 0; padding:8px 10px; border-radius:8px; background:rgba(120,120,128,0.16);
          white-space:pre-wrap; overflow-wrap:anywhere; font:13px/1.45 ui-monospace,"SF Mono",Menlo,monospace; }
        pre.code-block code { padding:0; background:none; font-size:inherit; }
        pre.code-block[data-lang]::before { content:attr(data-lang); display:block; margin-bottom:4px;
          font:600 11px/1.2 -apple-system,BlinkMacSystemFont,sans-serif; opacity:.7; }
        blockquote.quote { margin:4px 0; padding:4px 10px; border-left:3px solid var(--author);
          border-radius:6px; background:var(--reply-bg); white-space:pre-wrap; }
        .row.out blockquote.quote { border-left-color:#fff; background:rgba(255,255,255,0.16); }
        blockquote.quote.collapsed { max-height:4.3em; overflow:hidden; cursor:pointer; }
        blockquote.quote.collapsed.expanded { max-height:none; }
        blockquote.quote.pull { font-style:italic; }
        .spoiler:not(.revealed) { color:transparent; text-shadow:0 0 7px rgba(128,128,128,0.95);
          border-radius:4px; background:rgba(128,128,128,0.22); cursor:pointer; }
        .spoiler:not(.revealed) img, .spoiler:not(.revealed) video { filter:blur(6px); }
        .rich-bubble { max-width:88%; }
        .rich { font-size:16px; line-height:1.4; }
        .rich > :first-child { margin-top:0; }
        .rich p { margin:4px 0; white-space:pre-wrap; }
        .rich h2, .rich h3, .rich h4, .rich h5, .rich h6 { margin:8px 0 4px; line-height:1.25; }
        .rich h2 { font-size:20px; } .rich h3 { font-size:18px; } .rich h4, .rich h5, .rich h6 { font-size:16px; }
        .rich-subtitle, .rich-meta, .rich-kicker, .rich-footer { font-size:13px; opacity:.75; margin:2px 0; }
        .rich-kicker { text-transform:uppercase; font-weight:600; letter-spacing:.3px; }
        .rich ul, .rich ol { margin:4px 0; padding-left:22px; }
        .rich li { margin:2px 0; }
        .rich li.task { list-style:none; margin-left:-18px; }
        .rich li.task.done { opacity:.7; text-decoration:line-through; }
        .rich hr { border:none; border-top:0.5px solid currentColor; opacity:.3; margin:8px 0; }
        .rich mark { background:rgba(255,214,10,0.45); color:inherit; border-radius:3px; }
        .rich-caption { font-size:13px; opacity:.8; margin-top:3px; }
        .rich-credit { font-size:12px; opacity:.65; margin-top:2px; }
        .rich-inline-image { height:1.2em; vertical-align:middle; }
        .rich-buttons { display:flex; flex-wrap:wrap; gap:6px; margin:6px 0; }
        .rich-button { display:inline-block; padding:5px 12px; border-radius:14px; background:var(--file-bg);
          color:inherit !important; text-decoration:none !important; font-size:14px; font-weight:600; }
        .row.out .rich-button { background:rgba(255,255,255,0.2); }
        .rich-table-wrap { overflow-x:auto; margin:6px 0; }
        table.rich-table { border-collapse:collapse; font-size:14px; }
        table.rich-table caption { text-align:left; font-weight:600; margin-bottom:4px; }
        table.rich-table th, table.rich-table td { padding:4px 8px; text-align:left; vertical-align:top; }
        table.rich-table.bordered th, table.rich-table.bordered td { border:0.5px solid rgba(128,128,128,0.45); }
        table.rich-table.striped tr:nth-child(even) { background:rgba(128,128,128,0.1); }
        .rich-details { margin:6px 0; }
        .rich-details summary { font-weight:600; cursor:pointer; }
        .rich-details.thinking summary { opacity:.7; }
        .rich-details-body { padding:4px 0 0 12px; }
        .rich-collage { display:flex; flex-wrap:wrap; gap:4px; }
        .deleted-mark { color:#ff453a; font-weight:600; }
        .row.out .deleted-mark { color:#ffd3cf; }
        .row.deleted .bubble { box-shadow:inset 0 0 0 1px rgba(255,69,58,0.55); }
        .flash .bubble, .flash > span, .flash .gift-card { animation:flash 1.4s ease-out; }
        @keyframes flash { 0%,30% { filter:brightness(1.35) saturate(1.2); } 100% { filter:none; } }
        #ctx-overlay { position:fixed; inset:0; z-index:30; display:none; overflow-x:hidden; overflow-y:auto;
          overscroll-behavior:contain; -webkit-overflow-scrolling:touch; }
        #ctx-overlay::before { content:''; position:fixed; inset:0; background:rgba(0,0,0,0.22);
          -webkit-backdrop-filter:blur(14px); backdrop-filter:blur(14px); opacity:0; transition:opacity .2s ease; }
        #ctx-overlay.visible::before { opacity:1; }
        #ctx-content { position:relative; }
        .ctx-preview { position:absolute !important; display:block !important; margin:0 !important; padding:0 !important; }
        .ctx-preview, .ctx-preview * { -webkit-user-select:text !important; user-select:text !important;
          -webkit-touch-callout:default !important; }
        #ctx-safe-area { position:fixed; left:0; bottom:0; width:0; height:env(safe-area-inset-bottom);
          visibility:hidden; pointer-events:none; }
        #ctx-menu { position:absolute; z-index:1; min-width:240px; max-width:calc(100vw - 24px);
          border-radius:14px; overflow:hidden; background:var(--menu-bg);
          -webkit-backdrop-filter:saturate(180%) blur(30px); backdrop-filter:saturate(180%) blur(30px);
          box-shadow:0 12px 40px rgba(0,0,0,0.28);
          -webkit-user-select:none; user-select:none; }
        .ctx-item { display:flex; align-items:center; justify-content:space-between; gap:18px;
          padding:11px 16px; font-size:16px; cursor:pointer; border-top:0.5px solid var(--sep); }
        .ctx-item:first-child { border-top:none; }
        .ctx-item:active { background:var(--menu-press); }
        .ctx-value { color:var(--muted); font-size:14px; font-variant-numeric:tabular-nums;
          font-family:ui-monospace,"SF Mono",Menlo,monospace; }
        #ctx-toast { position:fixed; left:50%; bottom:calc(28px + env(safe-area-inset-bottom)); z-index:40;
          transform:translateX(-50%); padding:9px 16px; border-radius:18px; pointer-events:none;
          background:rgba(30,30,32,0.92); color:#fff; font-size:14px; opacity:0; transition:opacity .2s ease; }
        #ctx-toast.visible { opacity:1; }
      </style>
    </head>
    <body>
      <header><div class="header-inner\(hasTopicList ? " with-back" : "")"><a id="back" class="back" href="#" hidden>&#8249; Topics</a><h1 id="title">\(escapedTitle)</h1><div class="summary" id="summary">\(telepathChatExportHTMLEscape(summaryText))</div></div></header>
      <main>\(body)</main>
      <script>
      (function () {
        var topicList = document.getElementById('topic-list');
        var titleNode = document.getElementById('title');
        var summaryNode = document.getElementById('summary');
        var back = document.getElementById('back');
        var baseTitle = titleNode.textContent;
        var baseSummary = summaryNode.textContent;
        var pendingJump = null;

        function flash(node) {
          node.classList.remove('flash');
          void node.offsetWidth;
          node.classList.add('flash');
          setTimeout(function () { node.classList.remove('flash'); }, 1500);
        }

        function reveal(node) {
          node.scrollIntoView({ block: 'center' });
          flash(node);
        }

        function route() {
          if (!topicList) { return; }
          var match = /^#topic-(-?\\d+)$/.exec(location.hash);
          var target = match ? document.getElementById('chat-' + match[1]) : null;
          document.querySelectorAll('section.chat').forEach(function (section) {
            section.hidden = section !== target;
          });
          topicList.hidden = !!target;
          back.hidden = !target;
          titleNode.textContent = target ? target.getAttribute('data-title') : baseTitle;
          summaryNode.textContent = target ? target.getAttribute('data-summary') : baseSummary;
          document.title = titleNode.textContent;
          if (isMenuOpen()) { closeMenu(); }
          if (pendingJump) {
            var node = pendingJump;
            pendingJump = null;
            reveal(node);
          } else {
            window.scrollTo(0, 0);
          }
        }

        if (topicList) {
          window.addEventListener('hashchange', route);
          back.addEventListener('click', function (event) {
            event.preventDefault();
            location.hash = '';
          });
        }

        function jump(id) {
          if (isMenuOpen()) { closeMenu(); }
          var node = document.getElementById('message-' + id);
          if (!node) { return; }
          var section = node.closest('section.chat');
          if (topicList && section && section.hidden) {
            pendingJump = node;
            location.hash = 'topic-' + section.getAttribute('data-topic');
          } else {
            reveal(node);
          }
        }

        // The message menu, laid out the way the client's own context menu is
        // (ContextControllerExtractedPresentationNode): the message is lifted into a full-screen
        // scrollable layer at the place it was, with the menu under it. If the two do not fit,
        // they move up; if they are taller than the screen, the layer scrolls (starting at its
        // end, where the menu is) and scrolling never closes it. Only a tap on empty space does.
        // The lifted copy keeps its text selectable, so text is selected right there.
        var overlay = document.createElement('div');
        overlay.id = 'ctx-overlay';
        var content = document.createElement('div');
        content.id = 'ctx-content';
        var menu = document.createElement('div');
        menu.id = 'ctx-menu';
        var toast = document.createElement('div');
        toast.id = 'ctx-toast';
        var safeAreaProbe = document.createElement('div');
        safeAreaProbe.id = 'ctx-safe-area';
        overlay.appendChild(content);
        document.body.appendChild(overlay);
        document.body.appendChild(toast);
        document.body.appendChild(safeAreaProbe);
        var focused = null;
        var preview = null;
        var suppressClick = false;
        var toastTimer = null;

        function isMenuOpen() {
          return focused !== null;
        }

        // The client's spring (stiffness 900, damping 104, which Core Animation runs critically
        // damped) sampled into a CSS easing; open is 0.42 s on it, close 0.2 s ease-in-out.
        var springEasing = (function () {
          var omega = 30, duration = 0.42, points = [];
          for (var i = 0; i <= 24; i++) {
            var t = duration * i / 24;
            points.push(i === 24 ? '1' : (1 - (1 + omega * t) * Math.exp(-omega * t)).toFixed(4));
          }
          var value = 'linear(' + points.join(', ') + ')';
          return (window.CSS && CSS.supports && CSS.supports('animation-timing-function', value)) ? value : 'cubic-bezier(0.2, 0.9, 0.25, 1)';
        }());
        var closing = null;
        var animations = [];

        function cancelAnimations() {
          animations.forEach(function (animation) { try { animation.cancel(); } catch (_) {} });
          animations = [];
        }

        function finishClose() {
          if (!closing) { return; }
          var original = closing;
          closing = null;
          cancelAnimations();
          // The copy has reached the message's place: swap them in the same frame.
          original.style.visibility = '';
          overlay.style.display = 'none';
          content.innerHTML = '';
          preview = null;
        }

        function closeMenu() {
          if (!focused) { return; }
          var original = focused;
          focused = null;
          closing = original;
          var selection = window.getSelection();
          if (selection && preview && selection.anchorNode && preview.contains(selection.anchorNode)) {
            selection.removeAllRanges();
          }
          overlay.classList.remove('visible');
          cancelAnimations();
          if (!preview || !preview.animate) {
            finishClose();
            return;
          }
          // Back to where the message is, from wherever the layer has been scrolled to.
          var from = preview.getBoundingClientRect();
          var to = original.getBoundingClientRect();
          var dx = to.left - from.left;
          var dy = to.top - from.top;
          var options = { duration: 200, easing: 'ease-in-out', fill: 'forwards' };
          var contentAnimation = preview.animate([
            { transform: 'translate(0px, 0px)' },
            { transform: 'translate(' + dx + 'px, ' + dy + 'px)' }
          ], options);
          animations.push(contentAnimation);
          animations.push(menu.animate([
            { transform: 'translate(0px, 0px) scale(1)', opacity: 1 },
            { transform: 'translate(' + dx + 'px, ' + dy + 'px) scale(0.01)', opacity: 0 }
          ], options));
          contentAnimation.onfinish = finishClose;
          setTimeout(finishClose, 320);
        }

        function showToast(text) {
          toast.textContent = text;
          toast.classList.add('visible');
          clearTimeout(toastTimer);
          toastTimer = setTimeout(function () { toast.classList.remove('visible'); }, 1600);
        }

        function copy(text) {
          function fallback() {
            var area = document.createElement('textarea');
            area.value = text;
            area.setAttribute('readonly', '');
            area.style.position = 'fixed';
            area.style.opacity = '0';
            document.body.appendChild(area);
            area.select();
            area.setSelectionRange(0, text.length);
            try { document.execCommand('copy'); } catch (_) {}
            document.body.removeChild(area);
          }
          try {
            if (navigator.clipboard && navigator.clipboard.writeText) {
              navigator.clipboard.writeText(text).catch(fallback);
              return;
            }
          } catch (_) {}
          fallback();
        }

        function openMenu(holder) {
          if (focused) { return; }
          finishClose();
          var focus = holder.querySelector('.bubble, .gift-card') || holder.firstElementChild || holder;
          var items = [];
          function info(label, value) {
            items.push({ label: label, value: value });
          }
          var sender = holder.getAttribute('data-sender');
          if (sender) { info('Sender ID', sender); }
          info('Message ID', holder.getAttribute('data-mid'));
          var topic = holder.getAttribute('data-topic');
          if (topic) { info('Topic ID', topic); }
          var sent = holder.getAttribute('data-sent');
          if (sent) { info('Sent', sent); }
          var edited = holder.getAttribute('data-edited');
          if (edited) { info('Edited', edited); }
          if (holder.hasAttribute('data-deleted')) {
            info('Deleted', holder.getAttribute('data-deleted') || 'time unknown');
          }

          menu.innerHTML = '';
          items.forEach(function (item) {
            var row = document.createElement('div');
            row.className = 'ctx-item';
            var label = document.createElement('span');
            label.textContent = item.label;
            var value = document.createElement('span');
            value.className = 'ctx-value';
            value.textContent = item.value;
            row.appendChild(label);
            row.appendChild(value);
            row.addEventListener('click', function (event) {
              event.stopPropagation();
              copy(item.value);
              closeMenu();
              showToast(item.label + ' copied');
            });
            menu.appendChild(row);
          });

          var rect = focus.getBoundingClientRect();
          var row = document.createElement('div');
          row.className = holder.className + ' ctx-preview';
          var copyNode = focus.cloneNode(true);
          copyNode.style.visibility = '';
          copyNode.style.maxWidth = 'none';
          copyNode.style.width = rect.width + 'px';
          row.appendChild(copyNode);
          row.style.left = rect.left + 'px';
          row.style.width = rect.width + 'px';
          content.innerHTML = '';
          content.appendChild(row);
          content.appendChild(menu);
          preview = row;
          focused = focus;

          overlay.style.display = 'block';

          var viewportHeight = window.innerHeight;
          var viewportWidth = window.innerWidth;
          var header = document.querySelector('header');
          var topInset = (header ? header.getBoundingClientRect().bottom : 0) + 8;
          var bottomInset = 12 + safeAreaProbe.offsetHeight;
          var spacing = 10;
          var sideInset = 12;
          var previewHeight = row.offsetHeight;
          var menuHeight = menu.offsetHeight;
          var menuWidth = menu.offsetWidth;

          var y = rect.top;
          if (y < topInset) { y = topInset; }
          var combinedHeight = previewHeight + spacing + menuHeight;
          if (y + combinedHeight > viewportHeight - bottomInset) {
            y = viewportHeight - bottomInset - combinedHeight;
          }
          if (y < topInset) { y = topInset; }
          var contentHeight = Math.max(viewportHeight, y + combinedHeight + bottomInset);
          content.style.height = contentHeight + 'px';
          row.style.top = y + 'px';

          var isOut = holder.classList.contains('out');
          var isIn = holder.classList.contains('in');
          var left = isOut ? rect.right - menuWidth : (isIn ? rect.left : rect.left + (rect.width - menuWidth) / 2);
          left = Math.max(sideInset, Math.min(viewportWidth - menuWidth - sideInset, left));
          menu.style.left = left + 'px';
          menu.style.top = (y + previewHeight + spacing) + 'px';
          menu.style.transformOrigin = 'top ' + (isOut ? 'right' : (isIn ? 'left' : 'center'));
          // As in the client, a layer taller than the screen opens at its end, where the menu is.
          overlay.scrollTop = Math.max(0, contentHeight - viewportHeight);

          focus.style.visibility = 'hidden';
          // From the message's place to the lifted one on the client's spring; the menu grows out
          // of the message's bottom edge and fades in over the first 50 ms.
          var lifted = row.getBoundingClientRect();
          var startDy = rect.top - lifted.top;
          if (row.animate) {
            animations.push(row.animate([
              { transform: 'translate(0px, ' + startDy + 'px)' },
              { transform: 'translate(0px, 0px)' }
            ], { duration: 420, easing: springEasing }));
            animations.push(menu.animate([
              { transform: 'translate(0px, ' + startDy + 'px) scale(0.01)' },
              { transform: 'translate(0px, 0px) scale(1)' }
            ], { duration: 420, easing: springEasing }));
            animations.push(menu.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 50, easing: 'linear' }));
          }
          requestAnimationFrame(function () {
            overlay.classList.add('visible');
          });
        }

        overlay.addEventListener('click', function (event) {
          if (!event.target.closest('.ctx-preview, #ctx-menu')) {
            closeMenu();
          }
        });

        var pressTimer = null;
        var pressHolder = null;
        var startX = 0;
        var startY = 0;
        document.addEventListener('touchstart', function (event) {
          if (event.touches.length !== 1 || overlay.contains(event.target) || isMenuOpen()) { return; }
          var holder = event.target.closest('[data-mid]');
          if (!holder) { return; }
          pressHolder = holder;
          startX = event.touches[0].clientX;
          startY = event.touches[0].clientY;
          clearTimeout(pressTimer);
          pressTimer = setTimeout(function () {
            pressTimer = null;
            suppressClick = true;
            openMenu(pressHolder);
          }, 420);
        }, { passive: true });
        document.addEventListener('touchmove', function (event) {
          if (!pressTimer) { return; }
          var touch = event.touches[0];
          if (Math.abs(touch.clientX - startX) > 8 || Math.abs(touch.clientY - startY) > 8) {
            clearTimeout(pressTimer);
            pressTimer = null;
          }
        }, { passive: true });
        document.addEventListener('touchend', function (event) {
          if (pressTimer) {
            clearTimeout(pressTimer);
            pressTimer = null;
          } else if (suppressClick) {
            event.preventDefault();
            setTimeout(function () { suppressClick = false; }, 400);
          }
        }, { passive: false });
        document.addEventListener('touchcancel', function () {
          clearTimeout(pressTimer);
          pressTimer = null;
        });
        document.addEventListener('contextmenu', function (event) {
          if (overlay.contains(event.target)) { return; }
          var holder = event.target.closest('[data-mid]');
          if (!holder) { return; }
          event.preventDefault();
          openMenu(holder);
        });
        document.addEventListener('click', function (event) {
          if (suppressClick) {
            event.preventDefault();
            event.stopPropagation();
            suppressClick = false;
            return;
          }
          var spoiler = event.target.closest('.spoiler:not(.revealed)');
          if (spoiler) {
            event.preventDefault();
            event.stopPropagation();
            spoiler.classList.add('revealed');
            return;
          }
          var reply = event.target.closest('[data-reply]');
          if (reply) {
            event.preventDefault();
            jump(reply.getAttribute('data-reply'));
            return;
          }
          var quote = event.target.closest('blockquote.collapsed');
          if (quote && !event.target.closest('a')) {
            quote.classList.toggle('expanded');
          }
        }, true);

        if (topicList) { route(); }
      }());
      </script>
    </body>
    </html>
    """
}

private func telepathChatExportServiceMessageHTML(
    _ message: TelepathChatExportServiceMessage,
    attachments: [TelepathChatExportAttachment],
    attributes: String,
    time: String
) -> String {
    let text = telepathChatExportHTMLEscape(message.text)
    switch message.kind {
    case .standard:
        return "<div class=\"system standard\"\(attributes)><span>\(text)</span></div>"
    case .gift:
        let giftAttachment = attachments.first(where: {
            if case .gift = $0.role {
                return true
            } else {
                return false
            }
        })
        var style = ""
        if let appearance = message.giftAppearance {
            if let innerColor = appearance.innerColor, let outerColor = appearance.outerColor {
                style.append("--gift-bg:radial-gradient(circle at 50% 32%,\(innerColor),\(outerColor));--gift-border:\(innerColor);")
            }
            if let textColor = appearance.textColor {
                style.append("--gift-title:\(textColor);color:\(textColor);")
            }
        }
        var content = "<div class=\"system gift\"\(attributes)><div class=\"gift-card\" style=\"\(telepathChatExportHTMLAttributeEscape(style))\">"
        if let ribbon = message.giftAppearance?.ribbon, !ribbon.isEmpty {
            content.append("<div class=\"gift-ribbon\">\(telepathChatExportHTMLEscape(ribbon))</div>")
        }
        content.append("<div class=\"gift-media\">")
        if let giftAttachment {
            let path = telepathChatExportHTMLAttributeEscape(giftAttachment.path)
            if giftAttachment.mimeType.lowercased().contains("webm") || giftAttachment.mimeType.lowercased().hasPrefix("video/") {
                content.append("<video autoplay loop muted playsinline src=\"\(path)\"></video>")
            } else {
                content.append("<img loading=\"lazy\" src=\"\(path)\" alt=\"\(telepathChatExportHTMLAttributeEscape(message.title ?? "Gift"))\">")
            }
        } else {
            content.append("<div class=\"gift-placeholder\">&#9733;</div>")
        }
        content.append("</div>")
        if let title = message.title {
            content.append("<div class=\"gift-title\">\(telepathChatExportHTMLEscape(title))</div>")
        }
        content.append("<div class=\"gift-text\">\(text)</div>")
        if let detail = message.detail {
            content.append("<div class=\"gift-detail\">\(telepathChatExportHTMLEscape(detail))</div>")
        }
        if let attributes = message.giftAppearance?.attributes, !attributes.isEmpty {
            content.append("<div class=\"gift-attributes\">")
            for attribute in attributes {
                content.append("<div class=\"gift-attribute-title\">\(telepathChatExportHTMLEscape(attribute.title))</div>")
                content.append("<div class=\"gift-attribute-value\">\(telepathChatExportHTMLEscape(attribute.value))</div>")
            }
            content.append("</div>")
        }
        content.append("<div class=\"gift-time\">\(telepathChatExportHTMLEscape(time))</div>")
        content.append("</div></div>")
        return content
    }
}

private func telepathChatExportCustomEmojiHTML(
    fileId: Int64,
    fallback: String,
    attachments: [TelepathChatExportAttachment]
) -> String {
    let attachment = attachments.first(where: {
        if case let .customEmoji(value) = $0.role {
            return value == fileId
        } else {
            return false
        }
    })
    guard let attachment else {
        return telepathChatExportHTMLEscape(fallback)
    }
    let path = telepathChatExportHTMLAttributeEscape(attachment.path)
    let alt = telepathChatExportHTMLAttributeEscape(fallback)
    if attachment.mimeType.lowercased().contains("webm") || attachment.mimeType.lowercased().hasPrefix("video/") {
        return "<video class=\"custom-emoji\" autoplay loop muted playsinline src=\"\(path)\" aria-label=\"\(alt)\"></video>"
    } else {
        return "<img class=\"custom-emoji\" loading=\"lazy\" decoding=\"async\" src=\"\(path)\" alt=\"\(alt)\">"
    }
}

private func telepathChatExportDateEntityText(_ date: Int32) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "MMM d, yyyy, HH:mm:ss"
    return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(date)))
}

/// a message's text with its formatting: bold, italic, underline, strikethrough, spoilers, inline
/// code and code blocks, quotes, links, mentions, hashtags, dates and custom emoji. entities may
/// overlap, so the text is cut at every entity edge and each piece is wrapped in the tags of the
/// entities covering it, reopened in a fixed order so the HTML always nests correctly.
private func telepathChatExportMessageTextHTML(
    _ text: String,
    entities: [MessageTextEntity],
    attachments: [TelepathChatExportAttachment]
) -> String {
    let nsText = text as NSString
    let textLength = nsText.length

    struct Span {
        let index: Int
        let range: NSRange
        let rank: Int
        let open: String
        let close: String
    }

    var spans: [Span] = []
    var customEmoji: [(range: NSRange, fileId: Int64)] = []
    for (index, entity) in entities.enumerated() {
        let range = NSRange(location: entity.range.startIndex, length: entity.range.count)
        guard range.location >= 0, range.length > 0, NSMaxRange(range) <= textLength else {
            continue
        }
        let entityText = nsText.substring(with: range)
        var rank = 0
        var open = ""
        var close = ""
        switch entity.type {
        case let .BlockQuote(isCollapsed):
            rank = 0
            open = "<blockquote class=\"quote\(isCollapsed ? " collapsed" : "")\">"
            close = "</blockquote>"
        case let .Pre(language):
            rank = 1
            if let language, !language.isEmpty {
                open = "<pre class=\"code-block\" data-lang=\"\(telepathChatExportHTMLAttributeEscape(language))\"><code>"
            } else {
                open = "<pre class=\"code-block\"><code>"
            }
            close = "</code></pre>"
        case .Url:
            let href = entityText.contains("://") ? entityText : "https://\(entityText)"
            rank = 2
            open = "<a href=\"\(telepathChatExportHTMLAttributeEscape(href))\">"
            close = "</a>"
        case let .TextUrl(url):
            rank = 2
            open = "<a href=\"\(telepathChatExportHTMLAttributeEscape(url))\">"
            close = "</a>"
        case .Email:
            rank = 2
            open = "<a href=\"mailto:\(telepathChatExportHTMLAttributeEscape(entityText))\">"
            close = "</a>"
        case .PhoneNumber:
            rank = 2
            open = "<a href=\"tel:\(telepathChatExportHTMLAttributeEscape(entityText))\">"
            close = "</a>"
        case .Mention:
            let username = entityText.hasPrefix("@") ? String(entityText.dropFirst()) : entityText
            rank = 2
            open = "<a href=\"https://t.me/\(telepathChatExportHTMLAttributeEscape(username))\">"
            close = "</a>"
        case let .TextMention(peerId):
            rank = 2
            open = "<span class=\"entity mention\" title=\"ID \(peerId.id._internalGetInt64Value())\">"
            close = "</span>"
        case .Hashtag, .BotCommand, .BankCard, .TonAddress, .Custom:
            rank = 2
            open = "<span class=\"entity\">"
            close = "</span>"
        case let .FormattedDate(_, date):
            rank = 2
            open = "<span class=\"entity date\" title=\"\(telepathChatExportHTMLAttributeEscape(telepathChatExportDateEntityText(date)))\">"
            close = "</span>"
        case .Bold:
            rank = 3
            open = "<b>"
            close = "</b>"
        case .Italic:
            rank = 4
            open = "<i>"
            close = "</i>"
        case .Underline:
            rank = 5
            open = "<u>"
            close = "</u>"
        case .Strikethrough:
            rank = 6
            open = "<s>"
            close = "</s>"
        case .Spoiler:
            rank = 7
            open = "<span class=\"spoiler\">"
            close = "</span>"
        case .Code:
            rank = 8
            open = "<code>"
            close = "</code>"
        case let .CustomEmoji(_, fileId):
            customEmoji.append((range, fileId))
            continue
        case .Unknown:
            continue
        }
        spans.append(Span(index: index, range: range, rank: rank, open: open, close: close))
    }
    customEmoji.sort { $0.range.location < $1.range.location }

    var boundaries = Set<Int>([0, textLength])
    for span in spans {
        boundaries.insert(span.range.location)
        boundaries.insert(NSMaxRange(span.range))
    }
    for emoji in customEmoji {
        boundaries.insert(emoji.range.location)
        boundaries.insert(NSMaxRange(emoji.range))
    }
    let points = boundaries.sorted()

    func ordered(_ values: [Span]) -> [Span] {
        return values.sorted { lhs, rhs in
            if lhs.rank != rhs.rank {
                return lhs.rank < rhs.rank
            }
            if lhs.range.location != rhs.range.location {
                return lhs.range.location < rhs.range.location
            }
            return lhs.index < rhs.index
        }
    }

    var result = ""
    var stack: [Span] = []
    var emojiIndex = 0
    var position = 0
    while position < points.count - 1 {
        let start = points[position]
        let end = points[position + 1]
        position += 1
        guard end > start else {
            continue
        }
        let active = ordered(spans.filter { $0.range.location <= start && NSMaxRange($0.range) >= end })
        var common = 0
        while common < stack.count && common < active.count && stack[common].index == active[common].index {
            common += 1
        }
        for span in stack[common...].reversed() {
            result.append(span.close)
        }
        for span in active[common...] {
            result.append(span.open)
        }
        stack = active

        while emojiIndex < customEmoji.count && NSMaxRange(customEmoji[emojiIndex].range) <= start {
            emojiIndex += 1
        }
        if emojiIndex < customEmoji.count, customEmoji[emojiIndex].range.location <= start, NSMaxRange(customEmoji[emojiIndex].range) >= end {
            // inside a custom emoji: draw it once, at its first piece.
            if customEmoji[emojiIndex].range.location == start {
                let emoji = customEmoji[emojiIndex]
                result.append(telepathChatExportCustomEmojiHTML(
                    fileId: emoji.fileId,
                    fallback: nsText.substring(with: emoji.range),
                    attachments: attachments
                ))
            }
            continue
        }
        result.append(telepathChatExportHTMLEscape(nsText.substring(with: NSRange(location: start, length: end - start))))
    }
    for span in stack.reversed() {
        result.append(span.close)
    }
    return result
}

/// the custom emoji a message shows: its text's entities and, for a rich message, the page's inline
/// custom emoji.
private func telepathChatExportCustomEmojiIds(_ message: EngineRawMessage) -> [Int64] {
    var result: [Int64] = []
    var seen = Set<Int64>()
    for entity in message.textEntitiesAttribute?.entities ?? [] {
        if case let .CustomEmoji(_, fileId) = entity.type, seen.insert(fileId).inserted {
            result.append(fileId)
        }
    }
    if let page = telepathChatExportRichPage(message) {
        func visitText(_ text: RichText) {
            switch text {
            case let .textCustomEmoji(fileId, _):
                if seen.insert(fileId).inserted {
                    result.append(fileId)
                }
            case let .bold(value), let .italic(value), let .underline(value), let .strikethrough(value), let .fixed(value), let .subscript(value), let .superscript(value), let .marked(value), let .textAutoEmail(value), let .textAutoPhone(value), let .textAutoUrl(value), let .textBankCard(value), let .textTonAddress(value), let .textBotCommand(value), let .textCashtag(value), let .textHashtag(value), let .textMention(value), let .textSpoiler(value):
                visitText(value)
            case let .url(value, _, _), let .email(value, _), let .phone(value, _), let .anchor(value, _), let .textMentionName(value, _), let .textDate(value, _, _):
                visitText(value)
            case let .concat(values):
                values.forEach(visitText)
            case let .textButton(button):
                visitText(button.text)
            default:
                break
            }
        }
        func visitBlock(_ block: InstantPageBlock) {
            switch block {
            case let .title(text), let .subtitle(text), let .header(text), let .subheader(text), let .paragraph(text), let .footer(text), let .kicker(text), let .thinking(text):
                visitText(text)
            case let .heading(text, _), let .preformatted(text, _):
                visitText(text)
            case let .pullQuote(text, caption):
                visitText(text)
                visitText(caption)
            case let .blockQuote(blocks, caption, _):
                blocks.forEach(visitBlock)
                visitText(caption)
            case let .details(title, blocks, _):
                visitText(title)
                blocks.forEach(visitBlock)
            case let .list(items, _):
                for item in items {
                    switch item {
                    case let .text(text, _, _):
                        visitText(text)
                    case let .blocks(blocks, _, _):
                        blocks.forEach(visitBlock)
                    case .unknown:
                        break
                    }
                }
            case let .table(title, rows, _, _, _):
                visitText(title)
                for row in rows {
                    for cell in row.cells {
                        if let text = cell.text {
                            visitText(text)
                        }
                    }
                }
            case let .buttonRow(_, buttons):
                buttons.forEach { visitText($0.text) }
            case let .cover(block):
                visitBlock(block)
            case let .collage(items, _), let .slideshow(items, _):
                items.forEach(visitBlock)
            default:
                break
            }
        }
        page.blocks.forEach(visitBlock)
    }
    return result
}

private func telepathChatExportRichPage(_ message: EngineRawMessage) -> InstantPage? {
    guard let attribute = message.attributes.first(where: { $0 is RichTextMessageAttribute }) as? RichTextMessageAttribute else {
        return nil
    }
    return attribute.fullInstantPage ?? attribute.instantPage
}

/// a rich message's text without markup, for reply headers and the topic list.
private func telepathChatExportRichPlainText(_ page: InstantPage) -> String {
    func plain(_ text: RichText) -> String {
        switch text {
        case .empty, .image, .formula:
            return ""
        case let .plain(value):
            return value
        case let .textCustomEmoji(_, alt):
            return alt
        case let .bold(value), let .italic(value), let .underline(value), let .strikethrough(value), let .fixed(value), let .subscript(value), let .superscript(value), let .marked(value), let .textAutoEmail(value), let .textAutoPhone(value), let .textAutoUrl(value), let .textBankCard(value), let .textTonAddress(value), let .textBotCommand(value), let .textCashtag(value), let .textHashtag(value), let .textMention(value), let .textSpoiler(value):
            return plain(value)
        case let .url(value, _, _), let .email(value, _), let .phone(value, _), let .anchor(value, _), let .textMentionName(value, _), let .textDate(value, _, _):
            return plain(value)
        case let .concat(values):
            return values.map(plain).joined()
        case let .textButton(button):
            return plain(button.text)
        default:
            return ""
        }
    }
    var parts: [String] = []
    for block in page.blocks {
        switch block {
        case let .title(text), let .subtitle(text), let .header(text), let .subheader(text), let .paragraph(text), let .kicker(text):
            parts.append(plain(text))
        case let .heading(text, _), let .preformatted(text, _):
            parts.append(plain(text))
        case let .list(items, _):
            for item in items {
                if case let .text(text, _, _) = item {
                    parts.append(plain(text))
                }
            }
        default:
            break
        }
        if parts.joined(separator: " ").count > 200 {
            break
        }
    }
    return parts.filter { !$0.isEmpty }.joined(separator: " ")
}

/// renders a rich message (an instant page carried by the message) as HTML: headings, paragraphs,
/// lists and checklists, quotes, code, tables, details, buttons and its media.
private func telepathChatExportRichHTML(
    _ page: InstantPage,
    attachments: [TelepathChatExportAttachment]
) -> String {
    func mediaAttachment(_ id: EngineMedia.Id) -> TelepathChatExportAttachment? {
        return attachments.first(where: {
            if case let .richMedia(value) = $0.role {
                return value == id
            } else {
                return false
            }
        })
    }

    func inline(_ text: RichText) -> String {
        switch text {
        case .empty:
            return ""
        case let .plain(value):
            return telepathChatExportHTMLEscape(value)
        case let .bold(value):
            return "<b>\(inline(value))</b>"
        case let .italic(value):
            return "<i>\(inline(value))</i>"
        case let .underline(value):
            return "<u>\(inline(value))</u>"
        case let .strikethrough(value):
            return "<s>\(inline(value))</s>"
        case let .fixed(value):
            return "<code>\(inline(value))</code>"
        case let .url(value, url, _):
            return "<a href=\"\(telepathChatExportHTMLAttributeEscape(url))\">\(inline(value))</a>"
        case let .email(value, email):
            return "<a href=\"mailto:\(telepathChatExportHTMLAttributeEscape(email))\">\(inline(value))</a>"
        case let .phone(value, phone):
            return "<a href=\"tel:\(telepathChatExportHTMLAttributeEscape(phone))\">\(inline(value))</a>"
        case let .concat(values):
            return values.map(inline).joined()
        case let .subscript(value):
            return "<sub>\(inline(value))</sub>"
        case let .superscript(value):
            return "<sup>\(inline(value))</sup>"
        case let .marked(value):
            return "<mark>\(inline(value))</mark>"
        case let .image(id, _):
            if let attachment = mediaAttachment(id) {
                return "<img class=\"rich-inline-image\" loading=\"lazy\" decoding=\"async\" src=\"\(telepathChatExportHTMLAttributeEscape(attachment.path))\" alt=\"\">"
            }
            return ""
        case let .anchor(value, name):
            return "<a id=\"\(telepathChatExportHTMLAttributeEscape(name))\">\(inline(value))</a>"
        case let .formula(latex):
            return "<code class=\"formula\">\(telepathChatExportHTMLEscape(latex))</code>"
        case let .textCustomEmoji(fileId, alt):
            return telepathChatExportCustomEmojiHTML(fileId: fileId, fallback: alt, attachments: attachments)
        case let .textAutoEmail(value):
            let plain = telepathChatExportRichInlinePlain(value)
            return "<a href=\"mailto:\(telepathChatExportHTMLAttributeEscape(plain))\">\(inline(value))</a>"
        case let .textAutoPhone(value):
            let plain = telepathChatExportRichInlinePlain(value)
            return "<a href=\"tel:\(telepathChatExportHTMLAttributeEscape(plain))\">\(inline(value))</a>"
        case let .textAutoUrl(value):
            let plain = telepathChatExportRichInlinePlain(value)
            let href = plain.contains("://") ? plain : "https://\(plain)"
            return "<a href=\"\(telepathChatExportHTMLAttributeEscape(href))\">\(inline(value))</a>"
        case let .textMention(value):
            let plain = telepathChatExportRichInlinePlain(value)
            let username = plain.hasPrefix("@") ? String(plain.dropFirst()) : plain
            return "<a href=\"https://t.me/\(telepathChatExportHTMLAttributeEscape(username))\">\(inline(value))</a>"
        case let .textBankCard(value), let .textTonAddress(value), let .textBotCommand(value), let .textCashtag(value), let .textHashtag(value):
            return "<span class=\"entity\">\(inline(value))</span>"
        case let .textMentionName(value, peerId):
            return "<span class=\"entity mention\" title=\"ID \(peerId)\">\(inline(value))</span>"
        case let .textSpoiler(value):
            return "<span class=\"spoiler\">\(inline(value))</span>"
        case let .textDate(value, date, _):
            return "<span class=\"entity date\" title=\"\(telepathChatExportHTMLAttributeEscape(telepathChatExportDateEntityText(date)))\">\(inline(value))</span>"
        case let .textButton(button):
            return buttonHTML(button)
        default:
            return ""
        }
    }

    func buttonHTML(_ button: InstantPageButton) -> String {
        let label = inline(button.text)
        switch button.action {
        case let .url(url), let .urlAuth(url, _), let .openWebView(url, _):
            return "<a class=\"rich-button\" href=\"\(telepathChatExportHTMLAttributeEscape(url))\">\(label)</a>"
        default:
            return "<span class=\"rich-button\">\(label)</span>"
        }
    }

    func caption(_ value: InstantPageCaption) -> String {
        let text = inline(value.text)
        let credit = inline(value.credit)
        if text.isEmpty && credit.isEmpty {
            return ""
        }
        var result = "<div class=\"rich-caption\">\(text)"
        if !credit.isEmpty {
            result.append("<div class=\"rich-credit\">\(credit)</div>")
        }
        result.append("</div>")
        return result
    }

    func mediaHTML(_ id: EngineMedia.Id, title: String, caption captionValue: InstantPageCaption) -> String {
        var result: String
        if let attachment = mediaAttachment(id) {
            result = telepathChatExportAttachmentHTML(attachment)
        } else {
            result = telepathChatExportCard(icon: "&#128444;", title: title, subtitle: "Not included in this export")
        }
        result.append(caption(captionValue))
        return result
    }

    func block(_ value: InstantPageBlock) -> String {
        switch value {
        case .unsupported:
            return telepathChatExportCard(icon: "&#9888;", title: "Unsupported block", subtitle: nil)
        case let .title(text):
            return "<h2 class=\"rich-title\">\(inline(text))</h2>"
        case let .subtitle(text):
            return "<div class=\"rich-subtitle\">\(inline(text))</div>"
        case let .authorDate(author, date):
            var parts = [inline(author)].filter { !$0.isEmpty }
            if date != 0 {
                parts.append(telepathChatExportHTMLEscape(telepathChatExportDateEntityText(date)))
            }
            return "<div class=\"rich-meta\">\(parts.joined(separator: " · "))</div>"
        case let .header(text):
            return "<h3 class=\"rich-h\">\(inline(text))</h3>"
        case let .subheader(text):
            return "<h4 class=\"rich-h\">\(inline(text))</h4>"
        case let .heading(text, level):
            let tag = "h\(min(6, max(2, Int(level) + 1)))"
            return "<\(tag) class=\"rich-h\">\(inline(text))</\(tag)>"
        case let .kicker(text):
            return "<div class=\"rich-kicker\">\(inline(text))</div>"
        case let .formula(latex):
            return "<pre class=\"code-block formula\"><code>\(telepathChatExportHTMLEscape(latex))</code></pre>"
        case let .paragraph(text):
            return "<p>\(inline(text))</p>"
        case let .preformatted(text, language):
            let lang = language.flatMap { $0.isEmpty ? nil : " data-lang=\"\(telepathChatExportHTMLAttributeEscape($0))\"" } ?? ""
            return "<pre class=\"code-block\"\(lang)><code>\(inline(text))</code></pre>"
        case let .footer(text):
            return "<div class=\"rich-footer\">\(inline(text))</div>"
        case .divider:
            return "<hr>"
        case let .anchor(name):
            return "<a id=\"\(telepathChatExportHTMLAttributeEscape(name))\"></a>"
        case let .list(items, ordered):
            var result = ordered ? "<ol>" : "<ul>"
            for item in items {
                switch item {
                case let .text(text, number, checked):
                    result.append(listItemOpen(number: number, checked: checked) + inline(text) + "</li>")
                case let .blocks(blocks, number, checked):
                    result.append(listItemOpen(number: number, checked: checked) + blocks.map(block).joined() + "</li>")
                case .unknown:
                    break
                }
            }
            result.append(ordered ? "</ol>" : "</ul>")
            return result
        case let .blockQuote(blocks, captionText, collapsed):
            var result = "<blockquote class=\"quote\(collapsed == true ? " collapsed" : "")\">\(blocks.map(block).joined())"
            let captionHTML = inline(captionText)
            if !captionHTML.isEmpty {
                result.append("<div class=\"rich-credit\">\(captionHTML)</div>")
            }
            result.append("</blockquote>")
            return result
        case let .pullQuote(text, captionText):
            var result = "<blockquote class=\"quote pull\">\(inline(text))"
            let captionHTML = inline(captionText)
            if !captionHTML.isEmpty {
                result.append("<div class=\"rich-credit\">\(captionHTML)</div>")
            }
            result.append("</blockquote>")
            return result
        case let .image(id, captionValue, _, _, _):
            return mediaHTML(id, title: "Photo", caption: captionValue)
        case let .video(id, captionValue, _, _, _):
            return mediaHTML(id, title: "Video", caption: captionValue)
        case let .audio(id, captionValue):
            return mediaHTML(id, title: "Audio", caption: captionValue)
        case let .document(id, captionValue):
            return mediaHTML(id, title: "File", caption: captionValue)
        case let .buttonRow(_, buttons):
            return "<div class=\"rich-buttons\">\(buttons.map(buttonHTML).joined())</div>"
        case let .cover(inner):
            return block(inner)
        case let .webEmbed(url, _, _, captionValue, _, _, _):
            var result = ""
            if let url {
                result = "<a class=\"card link-preview\" href=\"\(telepathChatExportHTMLAttributeEscape(url))\"><div class=\"card-kind\">Embedded content</div><div class=\"card-sub\">\(telepathChatExportHTMLEscape(url))</div></a>"
            } else {
                result = telepathChatExportCard(icon: "&#128279;", title: "Embedded content", subtitle: nil)
            }
            return result + caption(captionValue)
        case let .postEmbed(url, _, _, author, date, blocks, captionValue):
            var result = "<blockquote class=\"quote\"><div class=\"rich-meta\"><a href=\"\(telepathChatExportHTMLAttributeEscape(url))\">\(telepathChatExportHTMLEscape(author))</a>"
            if date != 0 {
                result.append(" · \(telepathChatExportHTMLEscape(telepathChatExportDateEntityText(date)))")
            }
            result.append("</div>\(blocks.map(block).joined())</blockquote>")
            return result + caption(captionValue)
        case let .collage(items, captionValue), let .slideshow(items, captionValue):
            return "<div class=\"rich-collage\">\(items.map(block).joined())</div>" + caption(captionValue)
        case let .channelBanner(channel):
            let title = channel?.title ?? "Channel"
            return telepathChatExportCard(icon: "&#128226;", title: title, subtitle: channel?.addressName.map { "@\($0)" })
        case let .thinking(text):
            return "<details class=\"rich-details thinking\"><summary>Thinking</summary><div class=\"rich-details-body\">\(inline(text))</div></details>"
        case let .table(title, rows, bordered, striped, _):
            var result = "<div class=\"rich-table-wrap\"><table class=\"rich-table\(bordered ? " bordered" : "")\(striped ? " striped" : "")\">"
            let titleHTML = inline(title)
            if !titleHTML.isEmpty {
                result.append("<caption>\(titleHTML)</caption>")
            }
            for row in rows {
                result.append("<tr>")
                for cell in row.cells {
                    let tag = cell.header ? "th" : "td"
                    var attributes = ""
                    if cell.colspan > 1 {
                        attributes.append(" colspan=\"\(cell.colspan)\"")
                    }
                    if cell.rowspan > 1 {
                        attributes.append(" rowspan=\"\(cell.rowspan)\"")
                    }
                    switch cell.alignment {
                    case .center:
                        attributes.append(" style=\"text-align:center\"")
                    case .right:
                        attributes.append(" style=\"text-align:right\"")
                    case .left:
                        break
                    }
                    result.append("<\(tag)\(attributes)>\(cell.text.map(inline) ?? "")</\(tag)>")
                }
                result.append("</tr>")
            }
            result.append("</table></div>")
            return result
        case let .details(title, blocks, expanded):
            return "<details class=\"rich-details\"\(expanded ? " open" : "")><summary>\(inline(title))</summary><div class=\"rich-details-body\">\(blocks.map(block).joined())</div></details>"
        case let .relatedArticles(title, articles):
            var result = "<div class=\"card\"><div class=\"card-kind\">\(inline(title))</div>"
            for article in articles {
                result.append("<div><a href=\"\(telepathChatExportHTMLAttributeEscape(article.url))\">\(telepathChatExportHTMLEscape(article.title ?? article.url))</a></div>")
            }
            result.append("</div>")
            return result
        case let .map(latitude, longitude, _, _, captionValue):
            let url = "https://maps.apple.com/?ll=\(latitude),\(longitude)"
            return "<a class=\"card placeholder link-card\" href=\"\(telepathChatExportHTMLAttributeEscape(url))\"><span class=\"card-icon\">&#128205;</span><span class=\"card-body\"><span class=\"card-title\">Location</span><span class=\"card-sub\">\(String(format: "%.6f, %.6f", latitude, longitude))</span></span></a>" + caption(captionValue)
        default:
            return ""
        }
    }

    func listItemOpen(number: String?, checked: Bool?) -> String {
        if let checked {
            return "<li class=\"task\(checked ? " done" : "")\"><span class=\"todo-mark\">\(checked ? "&#9745;" : "&#9744;")</span>"
        }
        if let number, !number.isEmpty {
            return "<li data-number=\"\(telepathChatExportHTMLAttributeEscape(number))\">"
        }
        return "<li>"
    }

    return "<div class=\"rich\">\(page.blocks.map(block).joined())</div>"
}

private func telepathChatExportRichInlinePlain(_ text: RichText) -> String {
    switch text {
    case let .plain(value):
        return value
    case let .concat(values):
        return values.map(telepathChatExportRichInlinePlain).joined()
    case let .bold(value), let .italic(value), let .underline(value), let .strikethrough(value), let .fixed(value), let .subscript(value), let .superscript(value), let .marked(value), let .textAutoEmail(value), let .textAutoPhone(value), let .textAutoUrl(value), let .textBankCard(value), let .textTonAddress(value), let .textBotCommand(value), let .textCashtag(value), let .textHashtag(value), let .textMention(value), let .textSpoiler(value):
        return telepathChatExportRichInlinePlain(value)
    case let .url(value, _, _), let .email(value, _), let .phone(value, _), let .anchor(value, _), let .textMentionName(value, _), let .textDate(value, _, _):
        return telepathChatExportRichInlinePlain(value)
    case let .textCustomEmoji(_, alt):
        return alt
    default:
        return ""
    }
}

private func telepathChatExportAttachmentHTML(_ attachment: TelepathChatExportAttachment) -> String {
    let path = telepathChatExportHTMLAttributeEscape(attachment.path)
    let name = telepathChatExportHTMLEscape(attachment.fileName)
    let fileExtension = (attachment.fileName as NSString).pathExtension.lowercased()
    switch attachment.kind {
    case .photo:
        return "<a class=\"media\" href=\"\(path)\"><img loading=\"lazy\" src=\"\(path)\" alt=\"\(name)\"></a>"
    case .video, .videoMessage:
        return "<span class=\"media\"><video controls preload=\"metadata\" src=\"\(path)\"></video></span>"
    case .voice:
        return "<audio controls preload=\"metadata\" src=\"\(path)\"></audio>"
    case .gif:
        if attachment.mimeType.lowercased().contains("gif") {
            return "<a class=\"media\" href=\"\(path)\"><img loading=\"lazy\" src=\"\(path)\" alt=\"\(name)\"></a>"
        } else {
            return "<span class=\"media\"><video autoplay loop muted playsinline src=\"\(path)\"></video></span>"
        }
    case .sticker:
        if attachment.mimeType.lowercased().contains("webp") || attachment.mimeType.lowercased().contains("image") || ["webp", "png", "jpg", "jpeg"].contains(fileExtension) {
            return "<a href=\"\(path)\"><img class=\"sticker\" loading=\"lazy\" src=\"\(path)\" alt=\"\(name)\"></a>"
        } else if attachment.mimeType.lowercased().contains("webm") || attachment.mimeType.lowercased().hasPrefix("video/") || fileExtension == "webm" {
            return "<video class=\"sticker\" autoplay loop muted playsinline src=\"\(path)\"></video>"
        } else {
            return "<a class=\"file\" href=\"\(path)\">\(name)</a>"
        }
    case .file:
        return "<a class=\"file\" href=\"\(path)\">\(name)</a>"
    }
}

private func telepathChatExportHTMLEscape(_ value: String) -> String {
    return value
        .replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "'", with: "&#39;")
}

private func telepathChatExportHTMLAttributeEscape(_ value: String) -> String {
    return telepathChatExportHTMLEscape(value)
}

/// puts a file into the export. a bundled file is hard-linked when possible (instant, and it takes no space of its own)
/// and copied otherwise; a cached one is exported through the media cache, which may keep it encrypted on disk.
private func telepathChatExportPlaceFile(_ source: TelepathChatExportMediaSource, to targetURL: URL) -> Bool {
    switch source {
    case let .localFile(path):
        let sourceURL = URL(fileURLWithPath: path)
        if (try? FileManager.default.linkItem(at: sourceURL, to: targetURL)) != nil {
            return true
        }
        do {
            try FileManager.default.copyItem(at: sourceURL, to: targetURL)
            return true
        } catch {
            return false
        }
    case let .resource(data):
        return data.export(to: targetURL.path)
    }
}

/// the bytes of a file of the export, for rendering it.
private func telepathChatExportReadSource(_ source: TelepathChatExportMediaSource) -> Data? {
    switch source {
    case let .localFile(path):
        return try? Data(contentsOf: URL(fileURLWithPath: path), options: [.mappedIfSafe])
    case let .resource(data):
        return data.read()
    }
}

/// renders a TGS (lottie) animation with the client's own renderer into a looping animated webp, at most `side` pixels.
/// at most 30 frames a second are kept (every other one of a 60 fps sticker) and at most 300 in all. returns false when
/// the file cannot be read or encoded.
private func telepathChatExportRenderAnimatedSticker(
    data compressed: Data,
    side: CGFloat,
    outputURL: URL,
    isCancelled: () -> Bool
) -> Bool {
    guard let json = TGGUnzipData(compressed, 8 * 1024 * 1024),
          let instance = makeLottieInstance(data: json, fitzModifier: .none, colorReplacements: nil) else {
        return false
    }
    let dimensions = instance.dimensions
    var size = CGSize(width: side, height: side)
    if dimensions.width > 0.0 && dimensions.height > 0.0 {
        let scale = side / max(dimensions.width, dimensions.height)
        size = CGSize(width: max(1.0, floor(dimensions.width * scale)), height: max(1.0, floor(dimensions.height * scale)))
    }
    guard let context = DrawingContext(size: size, scale: 1.0, clear: true),
          let encoder = WebPAnimatedEncoder(width: Int32(size.width), height: Int32(size.height), quality: 82.0) else {
        return false
    }
    let frameRate = Double(max(1, instance.frameRate))
    let frameCount = max(1, Int(instance.frameCount))
    let step = max(1, Int((frameRate / 30.0).rounded(.up)))
    let bytes = context.bytes.assumingMemoryBound(to: UInt8.self)
    var frameIndex = 0
    var encodedCount = 0
    while frameIndex < frameCount && encodedCount < 300 {
        if isCancelled() {
            return false
        }
        memset(context.bytes, 0, context.length)
        instance.renderFrame(
            with: Int32(frameIndex),
            into: bytes,
            width: Int32(size.width),
            height: Int32(size.height),
            bytesPerRow: Int32(context.bytesPerRow)
        )
        guard encoder.addFrame(withBytes: bytes, bytesPerRow: Int32(context.bytesPerRow), timestampMs: Int32((Double(frameIndex) * 1000.0 / frameRate).rounded())) else {
            return false
        }
        encodedCount += 1
        frameIndex += step
    }
    let duration = Int32((Double(min(frameIndex, frameCount)) * 1000.0 / frameRate).rounded())
    guard let data = encoder.finish(withTimestampMs: max(1, duration)) else {
        return false
    }
    return (try? data.write(to: outputURL, options: .atomic)) != nil
}

/// renders a TGS (lottie) animation with the client's own renderer into a png of its middle frame, at most `side`
/// pixels. returns false when the file cannot be read or drawn.
private func telepathChatExportRenderStickerStill(
    data compressed: Data,
    side: CGFloat,
    outputURL: URL
) -> Bool {
    guard let json = TGGUnzipData(compressed, 8 * 1024 * 1024),
          let instance = makeLottieInstance(data: json, fitzModifier: .none, colorReplacements: nil) else {
        return false
    }
    let dimensions = instance.dimensions
    var size = CGSize(width: side, height: side)
    if dimensions.width > 0.0 && dimensions.height > 0.0 {
        let scale = side / max(dimensions.width, dimensions.height)
        size = CGSize(width: max(1.0, floor(dimensions.width * scale)), height: max(1.0, floor(dimensions.height * scale)))
    }
    guard let context = DrawingContext(size: size, scale: 1.0, clear: true) else {
        return false
    }
    let frameCount = max(1, Int(instance.frameCount))
    memset(context.bytes, 0, context.length)
    instance.renderFrame(
        with: Int32(frameCount / 2),
        into: context.bytes.assumingMemoryBound(to: UInt8.self),
        width: Int32(size.width),
        height: Int32(size.height),
        bytesPerRow: Int32(context.bytesPerRow)
    )
    guard let image = context.generateImage(), let pngData = image.pngData() else {
        return false
    }
    do {
        try pngData.write(to: outputURL, options: .atomic)
        return true
    } catch {
        return false
    }
}

private func telepathCleanOldChatExports() {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("TelepathChatExports", isDirectory: true)
    guard let values = try? FileManager.default.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: [.contentModificationDateKey],
        options: [.skipsHiddenFiles]
    ) else {
        return
    }
    let cutoff = Date().addingTimeInterval(-3.0 * 24.0 * 60.0 * 60.0)
    for value in values {
        let modificationDate = try? value.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if modificationDate == nil || modificationDate! < cutoff {
            try? FileManager.default.removeItem(at: value)
        }
    }
}
