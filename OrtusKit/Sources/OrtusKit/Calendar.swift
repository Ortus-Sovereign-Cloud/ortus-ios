// One's events, repeats expanded, as the calendar app answers them.
import Foundation

public struct Attendee: Decodable, Equatable {
    public let email: String
    public let name: String?
    public let answer: String?
}

public struct Event: Decodable, Equatable, Identifiable {
    public let id: String
    public let summary: String
    public let start: Int64
    public let end: Int64
    public let allDay: Bool?
    public let location: String?
    public let organizer: String?
    public let attendees: [Attendee]?
    public let answer: String?
    public let mine: Bool?
    public let calendar: String?
    /// meeting, focus, deadline or room (an older installation sends
    /// only `focus`).
    public let kind: String?
    public let focus: Bool?
    /// Where its call is joined ("/calls?room=…"), if it has one.
    public let call: String?

    public var startDate: Date { Date(timeIntervalSince1970: Double(start) / 1000) }
    public var endDate: Date { Date(timeIntervalSince1970: Double(end) / 1000) }
    /// An invitation still waiting for one's answer.
    public var waiting: Bool { mine != true && answer == "NEEDS-ACTION" }
    /// Its kind, for its colour: meeting unless it says otherwise.
    public var kindName: String {
        if let kind, Self.kinds.contains(kind) { return kind }
        return focus == true ? "focus" : "meeting"
    }
    /// The room of its call.
    public var callRoom: String? { Push.callRoom(call) }
    /// How many people: those invited, and the organiser.
    public var people: Int {
        var all = Set((attendees ?? []).map { $0.email.lowercased() })
        if let organizer, !organizer.isEmpty { all.insert(organizer.lowercased()) }
        return all.count
    }
    /// Over by `now`.
    public func done(now: Date) -> Bool { endDate <= now }

    public static let kinds = ["meeting", "focus", "deadline", "room"]

    public init(id: String, summary: String, start: Int64, end: Int64, allDay: Bool? = nil, location: String? = nil, organizer: String? = nil, attendees: [Attendee]? = nil, answer: String? = nil, mine: Bool? = nil, calendar: String? = nil, kind: String? = nil, focus: Bool? = nil, call: String? = nil) {
        (self.id, self.summary, self.start, self.end, self.allDay, self.location, self.organizer) = (id, summary, start, end, allDay, location, organizer)
        (self.attendees, self.answer, self.mine, self.calendar, self.kind, self.focus, self.call) = (attendees, answer, mine, calendar, kind, focus, call)
    }
}

/// A day at a glance: its meetings, and the focus time still ahead.
public struct DaySummary: Equatable {
    public let meetings: Int
    /// Seconds of focus time left after `now`.
    public let focusLeft: TimeInterval

    public init(_ events: [Event], now: Date) {
        meetings = events.filter { $0.kindName == "meeting" && $0.allDay != true }.count
        focusLeft = events.filter { $0.kindName == "focus" && $0.allDay != true }.reduce(0) { sum, e in
            sum + max(0, e.endDate.timeIntervalSince(max(e.startDate, now)))
        }
    }

    /// Where the Now line goes among events in time order: before the
    /// first that has not started.
    public static func nowIndex(_ events: [Event], now: Date) -> Int {
        events.firstIndex { $0.startDate > now } ?? events.count
    }
}

extension Client {
    /// Events between two times (at most 62 days apart).
    public func events(from: Date, to: Date) async throws -> [Event] {
        struct Answer: Decodable { let events: [Event] }
        let ms = { (d: Date) in Int64(d.timeIntervalSince1970 * 1000) }
        let a: Answer = try await call("GET", "/calendar/events?from=\(ms(from))&to=\(ms(to))")
        return a.events.sorted { $0.start < $1.start }
    }

    public func answer(_ event: Event, _ answer: String) async throws {
        struct Ignored: Decodable {}
        let _: Ignored = try await call("POST", "/calendar/events/\(event.id)/rsvp", json: ["answer": answer])
    }

    /// A new event in one's calendar; the people (addresses) are invited.
    /// `call`: its own room for a call. `focus` goes too, for an
    /// installation that knows only that.
    public func addEvent(summary: String, start: Date, end: Date, kind: String, attendees: [String], call: Bool, timeZone: String? = TimeZone.current.identifier) async throws {
        struct Ignored: Decodable {}
        let ms = { (d: Date) in Int64(d.timeIntervalSince1970 * 1000) }
        var body: [String: Any] = [
            "summary": summary.trimmingCharacters(in: .whitespacesAndNewlines),
            "start": ms(start),
            "end": ms(end),
            "kind": kind,
            "focus": kind == "focus",
            "attendees": attendees,
            "call": call,
        ]
        if let timeZone { body["tz"] = timeZone }
        let _: Ignored = try await self.call("POST", "/calendar/events", json: body)
    }

    /// Addresses as typed (commas, spaces or new lines between them).
    public static func addresses(_ typed: String) -> [String] {
        typed.components(separatedBy: CharacterSet(charactersIn: ",; \n\t")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains("@") }
    }
}
