import Foundation
import CryptoKit
import Postbox
import SwiftSignalKit

/// what the badge server answers about the account's own arrangement.
public enum TelepathOwnBadgesResult {
    /// the arrangement the server keeps (hidden badges included), and every badge granted to the account, with titles.
    case success(TelepathOwnBadgeArrangement, granted: [TelepathBadge])
    /// the request did not get through, or the server did not accept it.
    case failed
    /// the server could not confirm the account's key (the bot did not hear from the account).
    case otherDevice
}

/// the badge server's side of the "my badges" page: reading and writing the account's arrangement
/// (`TelepathOwnBadgeArrangement`), which the server then applies in the signed answers everyone gets.
///
/// every request is signed with the account's own ed25519 key, which each device of the account derives from the
/// account's access hash for itself: a secret telegram gives only to the account's own sessions (anybody else sees a
/// different access hash for it). so every device of an account signs with the same key and nobody else can make it.
/// the server takes the key only after telegram itself has said whose it is: the first time, the account sends the
/// telepath bot a code without showing anything (`bind`).
public final class TelepathOwnBadges {
    public static let shared = TelepathOwnBadges()

    private static let ownPath = "/v1/own"
    private static let bindStatusPath = "/v1/bind/status"

    private let session: URLSession
    private let lock = NSLock()
    // the requests waiting on the binding of each account's key that is on its way: one binding, and every request
    // that met a 401 meanwhile goes on with its outcome (a second one used to fail at once, which emptied the page).
    private var bindWaiters: [Int64: [(Bool) -> Void]] = [:]

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20.0
        self.session = URLSession(configuration: configuration)
    }

    /// the arrangement the server keeps for `account`.
    public func load(account: Account, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        self.send(account: account, op: "get", arrangement: nil, completion: completion)
    }

    /// writes `arrangement` for `account` and answers with what the server now keeps.
    public func save(account: Account, _ arrangement: TelepathOwnBadgeArrangement, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        self.send(account: account, op: "set", arrangement: arrangement, completion: completion)
    }

    /// confirms the account's key as soon as the account has badges, so that "my badges" opens ready: asked at every
    /// launch until it has worked once (one small request, nothing when the account has no badges yet).
    public func bindIfNeeded(account: Account) {
        let userId = account.peerId.id._internalGetInt64Value()
        let flagKey = "telepath.badges.bound.\(userId)"
        if UserDefaults.standard.bool(forKey: flagKey) {
            return
        }
        self.send(account: account, op: "get", arrangement: nil, completion: { result in
            switch result {
            case .success:
                UserDefaults.standard.set(true, forKey: flagKey)
            case .failed, .otherDevice:
                break
            }
        })
    }

    /// the account's key, or nil while its own user (with its access hash) is not known yet.
    private static func accountKey(userId: Int64, accessHash: Int64) -> Curve25519.Signing.PrivateKey? {
        let seed = SHA256.hash(data: Data("telepath-own-key-v1:\(userId):\(accessHash)".utf8))
        return try? Curve25519.Signing.PrivateKey(rawRepresentation: Data(seed))
    }

    private func send(account: Account, op: String, arrangement: TelepathOwnBadgeArrangement?, completion: @escaping (TelepathOwnBadgesResult) -> Void) {
        let peerId = account.peerId
        let _ = (account.postbox.transaction { transaction -> Int64? in
            return (transaction.getPeer(peerId) as? TelegramUser)?.accessHash?.value
        }).start(next: { [weak self] accessHash in
            guard let self else {
                return
            }
            let userId = peerId.id._internalGetInt64Value()
            guard let accessHash, accessHash != 0, let key = TelepathOwnBadges.accountKey(userId: userId, accessHash: accessHash) else {
                completion(.failed)
                return
            }
            self.post(key: key, userId: userId, op: op, arrangement: arrangement, completion: { [weak self] status, data in
                guard let self else {
                    return
                }
                if status == 401 {
                    // the key is not confirmed yet: confirm it through the bot, then ask once more.
                    self.bind(account: account, key: key, userId: userId, completion: { [weak self] bound in
                        guard let self, bound else {
                            completion(.failed)
                            return
                        }
                        self.post(key: key, userId: userId, op: op, arrangement: arrangement, completion: { status, data in
                            completion(TelepathOwnBadges.result(status: status, data: data, userId: userId))
                        })
                    })
                } else {
                    completion(TelepathOwnBadges.result(status: status, data: data, userId: userId))
                }
            })
        })
    }

    private static func result(status: Int, data: Data?, userId: Int64) -> TelepathOwnBadgesResult {
        if status == 401 || status == 409 {
            return .otherDevice
        }
        guard status == 200, let data, let result = TelepathOwnBadges.parse(data: data) else {
            return .failed
        }
        if case let .success(_, granted) = result {
            // every badge granted, hidden ones included: what the account's own badges are drawn from until a lookup
            // asked after this answer comes back (`TelepathOwnBadgeArrangementStorage.arranged`).
            TelepathOwnBadgeArrangementStorage.shared.setGranted(granted, userId: userId)
        }
        return result
    }

    /// confirms the account's key: asks the server for a code, sends "/start <code>" to the telepath bot from the account
    /// (telegram then tells the bot who sent it, which is what the server trusts), waits for the server to say the key is
    /// bound, and deletes the chat with the bot, so the person sees nothing of it. one at a time per account: a request
    /// that needs it while it is on its way waits for its outcome.
    private func bind(account: Account, key: Curve25519.Signing.PrivateKey, userId: Int64, completion: @escaping (Bool) -> Void) {
        self.lock.lock()
        if self.bindWaiters[userId] != nil {
            self.bindWaiters[userId]?.append(completion)
            self.lock.unlock()
            return
        }
        self.bindWaiters[userId] = [completion]
        self.lock.unlock()
        let finish: (Bool) -> Void = { [weak self] bound in
            guard let self else {
                completion(bound)
                return
            }
            self.lock.lock()
            let waiters = self.bindWaiters.removeValue(forKey: userId) ?? []
            self.lock.unlock()
            for waiter in waiters {
                waiter(bound)
            }
        }

        self.post(key: key, userId: userId, op: "bind", arrangement: nil, completion: { [weak self] status, data in
            guard let self, status == 200, let data, let answer = try? JSONDecoder().decode(BindAnswer.self, from: data) else {
                finish(false)
                return
            }
            let engine = TelegramEngine(account: account)
            let _ = (engine.peers.resolvePeerByName(name: answer.bot, referrer: nil)
            |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
                switch result {
                case .progress:
                    return .complete()
                case let .result(peer):
                    return .single(peer)
                }
            }
            |> take(1)
            |> deliverOnMainQueue).start(next: { [weak self] peer in
                guard let self, let peer, case .user = peer else {
                    finish(false)
                    return
                }
                let botPeerId = peer.id
                let _ = engine.messages.requestStartBot(botPeerId: botPeerId, payload: answer.code).start()
                self.waitForBinding(code: answer.code, attempt: 0, completion: { bound in
                    // the chat with the bot goes away either way: it was only ever the account's word to the bot.
                    Queue.mainQueue().after(1.0, {
                        let _ = engine.peers.removePeerChat(peerId: botPeerId, reportChatSpam: false, deleteGloballyIfPossible: true).start()
                    })
                    finish(bound)
                })
            })
        })
    }

    private func waitForBinding(code: String, attempt: Int, completion: @escaping (Bool) -> Void) {
        if attempt >= 20 {
            completion(false)
            return
        }
        guard let bodyData = try? JSONSerialization.data(withJSONObject: ["code": code], options: []), let request = TelepathServerClient.request(path: TelepathOwnBadges.bindStatusPath, method: "POST", body: bodyData) else {
            completion(false)
            return
        }
        Queue.concurrentDefaultQueue().after(1.0, { [weak self] in
            guard let self else {
                return
            }
            let task = self.session.dataTask(with: request, completionHandler: { [weak self] data, response, _ in
                guard let self else {
                    return
                }
                if (response as? HTTPURLResponse)?.statusCode == 200, let data, let answer = try? JSONDecoder().decode(BindStatus.self, from: data), answer.bound {
                    completion(true)
                } else if (response as? HTTPURLResponse)?.statusCode == 404 {
                    completion(false)
                } else {
                    self.waitForBinding(code: code, attempt: attempt + 1, completion: completion)
                }
            })
            task.resume()
        })
    }

    private struct BindAnswer: Decodable {
        let code: String
        let bot: String
    }

    private struct BindStatus: Decodable {
        let bound: Bool
    }

    private func post(key: Curve25519.Signing.PrivateKey, userId: Int64, op: String, arrangement: TelepathOwnBadgeArrangement?, completion: @escaping (Int, Data?) -> Void) {
        var payload: [String: Any] = [
            "v": 1,
            "pub": key.publicKey.rawRepresentation.base64EncodedString(),
            "userId": userId,
            "ts": Int(Date().timeIntervalSince1970),
            "nonce": UUID().uuidString,
            "op": op
        ]
        if let arrangement {
            var encoded: [String: Any] = [
                "left": arrangement.left.map { "\($0)" },
                "right": arrangement.right.map { "\($0)" },
                "hidden": arrangement.hidden.map { "\($0)" }
            ]
            if let descriptionFileId = arrangement.descriptionFileId {
                encoded["desc"] = "\(descriptionFileId)"
            } else {
                encoded["desc"] = NSNull()
            }
            payload["arrangement"] = encoded
        }
        guard let payloadData = try? JSONSerialization.data(withJSONObject: payload, options: []), let signature = try? key.signature(for: payloadData) else {
            completion(0, nil)
            return
        }
        let body: [String: Any] = [
            "payload": payloadData.base64EncodedString(),
            "sig": signature.base64EncodedString()
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body, options: []), let request = TelepathServerClient.request(path: TelepathOwnBadges.ownPath, method: "POST", body: bodyData) else {
            completion(0, nil)
            return
        }
        let task = self.session.dataTask(with: request, completionHandler: { data, response, _ in
            completion((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        })
        task.resume()
    }

    private struct Answer: Decodable {
        struct Item: Decodable {
            let emoji: String
            let placement: String?
            let title: String?
        }
        struct Arrangement: Decodable {
            let left: [String]?
            let right: [String]?
            let hidden: [String]?
            let desc: String?
        }
        let items: [Item]
        let arrangement: Arrangement?
    }

    private static func parse(data: Data) -> TelepathOwnBadgesResult? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            return nil
        }
        var granted: [TelepathBadge] = []
        for item in answer.items {
            guard let fileId = Int64(item.emoji), fileId > 0 else {
                continue
            }
            let placement = item.placement.flatMap(TelepathBadge.Placement.init(rawValue:)) ?? .right
            granted.append(TelepathBadge(customEmojiFileId: fileId, placement: placement, title: item.title))
        }
        let arrangement: TelepathOwnBadgeArrangement
        if let stored = answer.arrangement {
            func ids(_ values: [String]?) -> [Int64] {
                return (values ?? []).compactMap { Int64($0) }
            }
            arrangement = TelepathOwnBadgeArrangement(left: ids(stored.left), right: ids(stored.right), hidden: ids(stored.hidden), descriptionFileId: stored.desc.flatMap { Int64($0) }).normalized(badges: granted)
        } else {
            arrangement = TelepathOwnBadgeArrangement(badges: granted)
        }
        return .success(arrangement, granted: granted)
    }
}
