import Foundation
import SwiftSignalKit

/// telepath: the options the notification extension needs, mirrored into the app group.
///
/// `TelepathFlags` lives in the app's own user defaults, which an extension cannot read. so the app writes the values
/// the extension acts on (hidden money notifications, disabled spoilers) to a small file beside the accounts' data,
/// whenever they change and once at launch, and the extension reads that file for every push. reaction and mention
/// pushes are not hidden by the extension, so their options are not mirrored; a file written by an older build that
/// still has them decodes all the same (unknown keys are ignored).
public enum TelepathSharedFlags {
    public struct Values: Codable, Equatable {
        public var hideMoneyNotifications: Bool
        public var disableTextSpoilers: Bool
        public var disableMediaSpoilers: Bool

        public init(hideMoneyNotifications: Bool = false, disableTextSpoilers: Bool = false, disableMediaSpoilers: Bool = false) {
            self.hideMoneyNotifications = hideMoneyNotifications
            self.disableTextSpoilers = disableTextSpoilers
            self.disableMediaSpoilers = disableMediaSpoilers
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.hideMoneyNotifications = try container.decodeIfPresent(Bool.self, forKey: .hideMoneyNotifications) ?? false
            self.disableTextSpoilers = try container.decodeIfPresent(Bool.self, forKey: .disableTextSpoilers) ?? false
            self.disableMediaSpoilers = try container.decodeIfPresent(Bool.self, forKey: .disableMediaSpoilers) ?? false
        }

        /// the app's current options, the master switch applied.
        static var current: Values {
            return Values(
                hideMoneyNotifications: TelepathFlags.effectiveHideMoneyNotifications,
                disableTextSpoilers: TelepathFlags.disableTextSpoilers,
                disableMediaSpoilers: TelepathFlags.disableMediaSpoilers
            )
        }
    }

    private static let lock = NSLock()
    private static var rootPath: String?
    private static var lastStored: Values?
    private static var updatesDisposable: Disposable?

    private static func path(rootPath: String) -> String {
        return rootPath + "/telepath-shared-flags.json"
    }

    /// called by the app with the app group's data path (`SharedAccountContext.basePath`): writes the current values and
    /// keeps the file current from now on, also after options change behind the setters' back (a settings profile).
    public static func configure(rootPath: String) {
        lock.lock()
        let isNew = self.rootPath != rootPath
        self.rootPath = rootPath
        if isNew {
            self.lastStored = nil
        }
        let needsSubscription = self.updatesDisposable == nil
        lock.unlock()

        if needsSubscription {
            let disposable = TelepathFlags.updated.start(next: { _ in
                TelepathSharedFlags.store()
            })
            lock.lock()
            self.updatesDisposable = disposable
            lock.unlock()
        }
        store()
    }

    /// writes the current values if they differ from the ones written last. does nothing before `configure`.
    public static func store() {
        let values = Values.current
        lock.lock()
        guard let rootPath = self.rootPath, self.lastStored != values else {
            lock.unlock()
            return
        }
        self.lastStored = values
        lock.unlock()

        guard let data = try? JSONEncoder().encode(values) else {
            return
        }
        let _ = try? data.write(to: URL(fileURLWithPath: path(rootPath: rootPath)), options: [.atomic])
    }

    /// the values the app wrote last, for the notification extension; the defaults when there is no file.
    public static func load(rootPath: String) -> Values {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path(rootPath: rootPath))), let values = try? JSONDecoder().decode(Values.self, from: data) else {
            return Values()
        }
        return values
    }
}
