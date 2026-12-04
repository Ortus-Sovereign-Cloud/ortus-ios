// The bell and search.
import Foundation

public struct Notice: Decodable, Equatable, Identifiable {
    public let id: String
    public let app: String
    public let kind: String
    public let title: String
    public let detail: String?
    public let path: String?
    public let at: Int64
    public let read: Bool
    public var date: Date { Date(timeIntervalSince1970: Double(at) / 1000) }
}

public struct SearchHit: Decodable, Equatable, Identifiable {
    /// What the app that indexed it adds: where it opens on the web, and
    /// when an event starts (an older installation may send none).
    public struct Meta: Decodable, Equatable {
        public let path: String?
        public let start: Int64?
        public let from: String?
    }
    public let app: String
    public let id: String
    public let title: String
    public let snippet: String?
    public let at: Int64?
    public let meta: Meta?
    public var key: String { app + ":" + id }
    /// Where it opens: the web's path, or the app's own page as the web does.
    public var place: Place { Place(path: meta?.path ?? "/" + app, start: meta?.start) }
}

/// Where a web path (a search result's, a notification's) opens on the
/// phone: one of the app's screens, or else the web page itself.
public enum Place: Hashable, Sendable {
    case thread(String)
    case room(String)
    case doc(String)
    case folder(String)
    case file(String)
    /// An event, on its day.
    case event(String, start: Int64)
    /// Approvals at one's turn (a review's notification).
    case approvals
    /// No screen of its own on the phone.
    case web(String)

    /// `start`: an event's, which its search result carries.
    public init(path: String, start: Int64? = nil) {
        let parts = URLComponents(string: path)
        let value = { (name: String) in parts?.queryItems?.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        switch parts?.path {
        case "/mail": if let t = value("thread") { self = .thread(t); return }
        case "/chat": if let r = value("room") { self = .room(r); return }
        case "/docs":
            if let d = value("doc") { self = .doc(d); return }
            if value("review") != nil { self = .approvals; return }
        case "/approvals": self = .approvals; return
        case "/calendar": if let e = value("event"), let start { self = .event(e, start: start); return }
        case "/drive":
            if let f = value("folder") { self = .folder(f); return }
            if let f = value("file") { self = .file(f); return }
        default: break
        }
        self = .web(path)
    }

    /// The page on the installation, for a place the phone has no screen
    /// for: only a path on it (never another site a result might name).
    /// The page, signed in: an address with a one-time ticket (it works
    /// once, within a minute, after the person's yes on the page); the
    /// plain page when no ticket can be had.
    public func webAddress(with client: Client) async -> URL? {
        guard let plain = webURL(on: client.server), case let .web(path) = self else { return nil }
        struct Made: Decodable { let url: String }
        guard let made: Made = try? await client.call("POST", "/me/web-ticket", json: ["next": path]), let url = URL(string: made.url) else { return plain }
        return url
    }

    public func webURL(on server: URL) -> URL? {
        guard case let .web(path) = self, path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("\\") else { return nil }
        return URL(string: server.absoluteString + path)
    }
}

extension Client {
    public func notices() async throws -> [Notice] {
        struct Answer: Decodable { let items: [Notice] }
        let a: Answer = try await call("GET", "/notifications")
        return a.items
    }

    /// How many notifications are unread: the number on the bell, as the
    /// web's bell counts them.
    public func unreadNotices() async throws -> Int {
        struct Answer: Decodable { let unread: Int? }
        let a: Answer = try await call("GET", "/notifications")
        return a.unread ?? 0
    }

    public func markNoticesRead() async throws {
        struct Ignored: Decodable {}
        let _: Ignored = try await call("POST", "/notifications/read", json: ["all": true])
    }

    public func search(_ words: String) async throws -> [SearchHit] {
        try await find(words).results
    }

    /// The results, and the words the installation searched for (to
    /// highlight them).
    public func find(_ words: String) async throws -> SearchAnswer {
        let q = words.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+#"))) ?? ""
        return try await call("GET", "/search?q=\(q)")
    }
}

public struct SearchAnswer: Decodable, Equatable {
    public let results: [SearchHit]
    public let words: [String]?
}

/// Search's chips: everything, or one kind, by the app that found it.
public enum SearchKind: String, CaseIterable, Sendable {
    case all, people, files, mail, rooms

    /// The apps a kind shows (nil: all).
    public var apps: Set<String>? {
        switch self {
        case .all: nil
        case .people: ["people"]
        case .files: ["drive", "docs"]
        case .mail: ["mail"]
        case .rooms: ["chat"]
        }
    }

    public func admits(_ hit: SearchHit) -> Bool { apps?.contains(hit.app) ?? true }

    /// The group a result is shown in: rooms, files, people, mail, then
    /// the app's own (events, tasks…).
    public static func group(of hit: SearchHit) -> String {
        switch hit.app {
        case "chat": "rooms"
        case "drive", "docs": "files"
        case "people": "people"
        case "mail": "mail"
        default: hit.app
        }
    }

    /// The results of this kind in groups, in the order the boards show
    /// them, each group keeping the installation's order.
    public func grouped(_ hits: [SearchHit]) -> [(group: String, hits: [SearchHit])] {
        let order = ["rooms", "files", "people", "mail"]
        var groups: [String: [SearchHit]] = [:]
        var seen: [String] = []
        for h in hits where admits(h) {
            let g = Self.group(of: h)
            if groups[g] == nil { seen.append(g) }
            groups[g, default: []].append(h)
        }
        let sorted = order.filter { groups[$0] != nil } + seen.filter { !order.contains($0) }
        return sorted.map { ($0, groups[$0] ?? []) }
    }
}

/// Where the words searched for are in a text (ignoring case and
/// accents), in order and not overlapping.
public enum Highlight {
    public static func ranges(in text: String, words: [String]) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for word in words where !word.isEmpty {
            var from = text.startIndex
            while from < text.endIndex, let r = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex) {
                found.append(r)
                from = r.upperBound
            }
        }
        found.sort { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = []
        for r in found {
            if let last = merged.last, r.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, r.upperBound)
            } else {
                merged.append(r)
            }
        }
        return merged
    }

    /// The words of a search as typed (for an installation that does not
    /// say which it used).
    public static func words(_ typed: String) -> [String] {
        typed.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { !$0.contains(":") }
    }
}

/// Searches made on this phone, newest first, at most eight (kept on the
/// phone only).
public enum RecentSearches {
    public static let most = 8
    public static let key = "ortus.recentSearches"

    public static func adding(_ words: String, to list: [String]) -> [String] {
        let w = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return list }
        return Array(([w] + list.filter { $0.caseInsensitiveCompare(w) != .orderedSame }).prefix(most))
    }

    public static func load(_ defaults: UserDefaults = .standard) -> [String] {
        Array((defaults.stringArray(forKey: key) ?? []).prefix(most))
    }

    public static func add(_ words: String, _ defaults: UserDefaults = .standard) -> [String] {
        let list = adding(words, to: load(defaults))
        defaults.set(list, forKey: key)
        return list
    }

    public static func clear(_ defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key) }
}

extension Client {
    /// One file or folder.
    public func item(_ id: String) async throws -> DriveItem {
        let safe = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return try await call("GET", "/drive/items/" + safe)
    }
}
