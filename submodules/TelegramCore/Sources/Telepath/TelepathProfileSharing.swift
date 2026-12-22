import Foundation
import SwiftSignalKit

/// telepath: publishes profiles of telepath's options on telepath's server and reads published ones. the server knows a
/// profile by a random code and says nothing about who published it.
public enum TelepathProfileSharing {
    public enum Failure: Error {
        /// no such profile, or its link has expired.
        case notFound
        /// the server could not be reached or did not answer as it should.
        case unavailable
    }

    /// a published profile: the code others open it by, the token that removes it, and when it stops working.
    public struct Published: Codable, Equatable {
        public var code: String
        public var token: String
        public var expires: Int64

        public var isValid: Bool {
            return self.expires > Int64(Date().timeIntervalSince1970)
        }

        public var link: String {
            return "tp://profile/" + self.code
        }
    }

    private static let alphabet = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let codeLength = 12
    private static let maximumResponseSize = 256 * 1024

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 30.0
        return URLSession(configuration: configuration)
    }()

    /// `text` as a code, with the letters people misread put right; nil when it is not one.
    private static func code(_ text: String) -> String? {
        var result = ""
        for character in text.uppercased() {
            switch character {
            case "I", "L":
                result.append("1")
            case "O":
                result.append("0")
            case "U":
                result.append("V")
            case "-", " ":
                continue
            default:
                guard alphabet.contains(character) else {
                    return nil
                }
                result.append(character)
            }
        }
        return result.count == codeLength ? result : nil
    }

    /// the code in a tp://profile link; nil for any other text.
    public static func parseLink(_ url: String) -> String? {
        guard let components = URLComponents(string: url), components.scheme?.lowercased() == "tp", components.host?.lowercased() == "profile" else {
            return nil
        }
        guard components.user == nil, components.password == nil, components.port == nil, components.query == nil, components.fragment == nil else {
            return nil
        }
        let parts = components.path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 1 else {
            return nil
        }
        return code(String(parts[0]))
    }

    /// the code in what a person typed or pasted: a link or the code itself.
    public static func parseInput(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return parseLink(trimmed) ?? code(trimmed)
    }

    /// publishes a profile; `body` is its json: `{"name": …, "values": {…}}`.
    public static func publish(body: Data) -> Signal<Published, Failure> {
        return perform(path: "/v1/profiles", method: "POST", body: body)
        |> mapToSignal { data -> Signal<Published, Failure> in
            guard let published = try? JSONDecoder().decode(Published.self, from: data), code(published.code) == published.code else {
                return .fail(.unavailable)
            }
            return .single(published)
        }
    }

    /// the json of the profile published under `code`.
    public static func fetch(code: String) -> Signal<Data, Failure> {
        return perform(path: "/v1/profile/" + code, method: "GET", body: nil)
    }

    /// removes a published profile; its link stops working.
    public static func revoke(_ published: Published) -> Signal<Void, Failure> {
        guard let body = try? JSONEncoder().encode(["code": published.code, "token": published.token]) else {
            return .fail(.unavailable)
        }
        return perform(path: "/v1/profile/revoke", method: "POST", body: body)
        |> map { _ -> Void in
            return Void()
        }
    }

    private static func perform(path: String, method: String, body: Data?) -> Signal<Data, Failure> {
        return Signal { subscriber in
            guard let request = TelepathServerClient.request(path: path, method: method, body: body) else {
                subscriber.putError(.unavailable)
                return EmptyDisposable
            }
            let task = session.dataTask(with: request, completionHandler: { data, response, _ in
                guard let data, let response = response as? HTTPURLResponse else {
                    subscriber.putError(.unavailable)
                    return
                }
                if response.statusCode == 404 {
                    subscriber.putError(.notFound)
                } else if response.statusCode == 200 && data.count <= maximumResponseSize {
                    subscriber.putNext(data)
                    subscriber.putCompletion()
                } else {
                    subscriber.putError(.unavailable)
                }
            })
            task.resume()
            return ActionDisposable {
                task.cancel()
            }
        }
    }
}
