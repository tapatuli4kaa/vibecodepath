import Foundation
import ZipArchive

// telepath: the exported chats. each export is kept on disk as an unzipped content directory (index.html + media/) and a
// small meta.json, so it opens in a web view and is zipped again on demand to share or send. listed under telepath ▸
// messages ▸ exported chats.

public struct TelepathExportedChat: Equatable {
    public let id: String
    public let accountId: Int64
    public let peerId: Int64
    public let title: String
    public let userIdString: String?
    public let isSavedMessages: Bool
    public let date: Int32
    public let messageCount: Int
    public let size: Int64
    public let directory: URL

    public var contentDirectory: URL {
        return self.directory.appendingPathComponent("content", isDirectory: true)
    }

    public var htmlURL: URL {
        return self.contentDirectory.appendingPathComponent("index.html")
    }
}

private struct TelepathExportedChatMeta: Codable {
    let id: String
    let accountId: Int64
    let peerId: Int64
    let title: String
    let userIdString: String?
    let isSavedMessages: Bool
    let date: Int32
    let messageCount: Int
    let size: Int64

    init(
        id: String,
        accountId: Int64,
        peerId: Int64,
        title: String,
        userIdString: String?,
        isSavedMessages: Bool,
        date: Int32,
        messageCount: Int,
        size: Int64
    ) {
        self.id = id
        self.accountId = accountId
        self.peerId = peerId
        self.title = title
        self.userIdString = userIdString
        self.isSavedMessages = isSavedMessages
        self.date = date
        self.messageCount = messageCount
        self.size = size
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.accountId = try container.decode(Int64.self, forKey: .accountId)
        self.peerId = try container.decode(Int64.self, forKey: .peerId)
        self.title = try container.decode(String.self, forKey: .title)
        self.userIdString = try container.decodeIfPresent(String.self, forKey: .userIdString)
        self.isSavedMessages = try container.decodeIfPresent(Bool.self, forKey: .isSavedMessages) ?? false
        self.date = try container.decode(Int32.self, forKey: .date)
        self.messageCount = try container.decode(Int.self, forKey: .messageCount)
        self.size = try container.decode(Int64.self, forKey: .size)
    }
}

public final class TelepathExportedChatsStore {
    public static let shared = TelepathExportedChatsStore()

    private let queue = DispatchQueue(label: "telepath.exportedChatsStore")

    private init() {
    }

    private var baseDirectory: URL {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        var directory = support.appendingPathComponent("TelepathExportedChats", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // exports hold whole chats with their media: keep them out of icloud and device backups.
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? directory.setResourceValues(resourceValues)
        return directory
    }

    private func metaURL(in directory: URL) -> URL {
        return directory.appendingPathComponent("meta.json")
    }

    private func directorySize(_ url: URL, isCancelled: () -> Bool = { false }) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let item as URL in enumerator {
            if isCancelled() { return 0 }
            let values = try? item.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
            if let allocated = values?.totalFileAllocatedSize {
                total += Int64(allocated)
            } else if let size = values?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    private func entry(from directory: URL) -> TelepathExportedChat? {
        guard let data = try? Data(contentsOf: self.metaURL(in: directory)),
              let meta = try? JSONDecoder().decode(TelepathExportedChatMeta.self, from: data) else {
            return nil
        }
        return TelepathExportedChat(
            id: meta.id,
            accountId: meta.accountId,
            peerId: meta.peerId,
            title: meta.title,
            userIdString: meta.userIdString,
            isSavedMessages: meta.isSavedMessages,
            date: meta.date,
            messageCount: meta.messageCount,
            size: meta.size,
            directory: directory
        )
    }

    /// moves an already-built content directory (index.html + media/) into the store and records its
    /// descriptor. returns the stored entry, or nil on failure.
    @discardableResult
    public func add(
        accountId: Int64,
        peerId: Int64,
        title: String,
        userIdString: String?,
        isSavedMessages: Bool = false,
        date: Int32,
        messageCount: Int,
        contentDirectory: URL,
        isCancelled: () -> Bool = { false }
    ) -> TelepathExportedChat? {
        return self.queue.sync {
            guard !isCancelled() else { return nil }
            let id = UUID().uuidString
            let directory = self.baseDirectory.appendingPathComponent(id, isDirectory: true)
            let destinationContent = directory.appendingPathComponent("content", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: contentDirectory, to: destinationContent)
            } catch {
                try? FileManager.default.removeItem(at: directory)
                return nil
            }
            let size = self.directorySize(destinationContent, isCancelled: isCancelled)
            guard !isCancelled() else {
                try? FileManager.default.removeItem(at: directory)
                return nil
            }
            let meta = TelepathExportedChatMeta(
                id: id,
                accountId: accountId,
                peerId: peerId,
                title: title,
                userIdString: userIdString,
                isSavedMessages: isSavedMessages,
                date: date,
                messageCount: messageCount,
                size: size
            )
            guard let data = try? JSONEncoder().encode(meta) else {
                try? FileManager.default.removeItem(at: directory)
                return nil
            }
            do {
                try data.write(to: self.metaURL(in: directory), options: .atomic)
            } catch {
                try? FileManager.default.removeItem(at: directory)
                return nil
            }
            guard !isCancelled() else {
                try? FileManager.default.removeItem(at: directory)
                return nil
            }
            return TelepathExportedChat(
                id: id,
                accountId: accountId,
                peerId: peerId,
                title: title,
                userIdString: userIdString,
                isSavedMessages: isSavedMessages,
                date: date,
                messageCount: messageCount,
                size: size,
                directory: directory
            )
        }
    }

    public func list() -> [TelepathExportedChat] {
        return self.queue.sync {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: self.baseDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else {
                return []
            }
            let entries = contents.compactMap { self.entry(from: $0) }
            return entries
                .sorted { $0.date > $1.date }
        }
    }

    public func remove(id: String) {
        self.queue.sync {
            let directory = self.baseDirectory.appendingPathComponent(id, isDirectory: true)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// builds a temporary .zip archive of the export's content directory and returns its URL.
    /// the file name embeds the export time and the peer id.
    public func makeZip(for entry: TelepathExportedChat) -> URL? {
        let safeTitle = telepathExportedChatSafeFilename(entry.title, fallback: "Chat")
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let dateString = dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(entry.date)))
        var name = "\(safeTitle)_\(dateString)"
        if let userIdString = entry.userIdString, !userIdString.isEmpty {
            name += "_id\(userIdString)"
        }
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("TelepathExportedChatShares", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        let zipURL = tempDirectory.appendingPathComponent("\(name).zip")
        try? FileManager.default.removeItem(at: zipURL)
        let created = SSZipArchive.createZipFile(
            atPath: zipURL.path,
            withContentsOfDirectory: entry.contentDirectory.path,
            keepParentDirectory: false
        )
        return created ? zipURL : nil
    }

    public func zipFileName(for entry: TelepathExportedChat) -> String {
        return self.makeZipFileName(for: entry)
    }

    private func makeZipFileName(for entry: TelepathExportedChat) -> String {
        let safeTitle = telepathExportedChatSafeFilename(entry.title, fallback: "Chat")
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let dateString = dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(entry.date)))
        var name = "\(safeTitle)_\(dateString)"
        if let userIdString = entry.userIdString, !userIdString.isEmpty {
            name += "_id\(userIdString)"
        }
        return "\(name).zip"
    }
}

func telepathExportedChatSafeFilename(_ value: String, fallback: String) -> String {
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
