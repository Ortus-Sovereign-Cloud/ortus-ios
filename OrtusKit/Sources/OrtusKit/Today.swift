// Today: what needs the person across apps, what comes next (with its
// call) and what they had open lately, as core's start page has it
// (GET /today). The phone's Mail tab opens on "Needs you".
import Foundation

public struct Today: Decodable, Equatable {
    /// Something waiting for the person: an approval or a signature
    /// ("approval", "review"), mail to answer, a mention, comments for
    /// them, a task due, an invitation.
    public struct Item: Decodable, Equatable, Identifiable {
        public let kind: String
        public let title: String
        /// Who and what, short ("Sofia Reyes", "#room · Daniel Okafor").
        public let detail: String
        public let at: Int64
        public let due: Int64?
        /// Where it opens on the web.
        public let path: String
        /// How many (comments, attachments), when that is the point.
        public let count: Int64?

        public var id: String { kind + " " + path }
        public var date: Date { Date(timeIntervalSince1970: Double(at) / 1000) }
        public var dueDate: Date? { due.map { Date(timeIntervalSince1970: Double($0) / 1000) } }
        /// Where it opens on the phone.
        public var place: Place { Place(path: path) }
        /// An approval or a signature (docs names a signing step "review").
        public var decides: Bool { kind == "approval" || kind == "review" }

        /// A mention's room and author ("#room · Name"), or only the
        /// author (a direct message).
        public var placeAndWho: (place: String?, who: String) {
            let parts = detail.components(separatedBy: " · ")
            guard parts.count >= 2 else { return (nil, detail) }
            return (parts[0], parts.dropFirst().joined(separator: " · "))
        }

        public init(kind: String, title: String, detail: String = "", at: Int64 = 0, due: Int64? = nil, path: String, count: Int64? = nil) {
            (self.kind, self.title, self.detail, self.at, self.due, self.path, self.count) = (kind, title, detail, at, due, path, count)
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
            detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
            at = try c.decodeIfPresent(Int64.self, forKey: .at) ?? 0
            due = try c.decodeIfPresent(Int64.self, forKey: .due)
            path = try c.decodeIfPresent(String.self, forKey: .path) ?? "/"
            count = try c.decodeIfPresent(Int64.self, forKey: .count)
        }

        enum CodingKeys: String, CodingKey { case kind, title, detail, at, due, path, count }
    }

    /// Something coming up: an event, with its call when it has one.
    public struct Next: Decodable, Equatable {
        public let title: String
        public let start: Int64
        public let end: Int64
        public let path: String?
        /// Where its call is joined ("/calls?room=…"), if it has one.
        public let call: String?
        public let people: Int64?
        public let place: String?

        public var startDate: Date { Date(timeIntervalSince1970: Double(start) / 1000) }
        public var endDate: Date { Date(timeIntervalSince1970: Double(end) / 1000) }
        /// The room its call is in.
        public var callRoom: String? { Push.callRoom(call) }

        public init(title: String, start: Int64, end: Int64, path: String? = nil, call: String? = nil, people: Int64? = nil, place: String? = nil) {
            (self.title, self.start, self.end, self.path, self.call, self.people, self.place) = (title, start, end, path, call, people, place)
        }
    }

    public let needs: [Item]
    public let next: [Next]
    public let recent: [Item]

    public init(needs: [Item] = [], next: [Next] = [], recent: [Item] = []) {
        (self.needs, self.next, self.recent) = (needs, next, recent)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        needs = try c.decodeIfPresent([Item].self, forKey: .needs) ?? []
        next = try c.decodeIfPresent([Next].self, forKey: .next) ?? []
        recent = try c.decodeIfPresent([Item].self, forKey: .recent) ?? []
    }

    enum CodingKeys: String, CodingKey { case needs, next, recent }

    /// The call to offer above the tab bar: the next event's, when it has
    /// a call and starts within `within` seconds (or has started and not
    /// ended).
    public func joinable(now: Date, within: TimeInterval = 2 * 3600) -> Next? {
        guard let first = next.first, first.callRoom != nil, first.endDate > now,
              first.startDate.timeIntervalSince(now) <= within else { return nil }
        return first
    }

    /// Whole minutes until `date` (0 once it has come).
    public static func minutes(until date: Date, now: Date) -> Int {
        max(0, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
    }
}

extension Client {
    public func today() async throws -> Today {
        try await call("GET", "/today")
    }
}
