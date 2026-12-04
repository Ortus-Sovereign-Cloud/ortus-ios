import XCTest
@testable import OrtusKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What the phones' Next UI screens read and work out: Today, the
/// calendar's kinds, calls going on, files in chat, search's kinds.
final class TodayTests: XCTestCase {
    let body = ##"{"needs":[{"kind":"review","title":"Flood response plan 2026","detail":"Taras Bondar","at":1795700000000,"due":1795784400000,"path":"/docs?review=rv1"},{"kind":"mail","title":"Gauge report","detail":"Anna Kowalska","at":1795700000000,"path":"/mail?thread=t1","count":2},{"kind":"mention","title":"“Can we show the renders?”","detail":"#harbour-library · Daniel Okafor","at":1795700000000,"path":"/chat?room=r1&message=m1"},{"kind":"comments","title":"Competition brief","detail":"","at":1795700000000,"path":"/docs?doc=d1","count":2},{"kind":"task","title":"Order sandbags","detail":"Depot","at":1,"path":"/tasks?project=p&task=k"}],"next":[{"title":"Client review","start":1795784400000,"end":1795787100000,"path":"/calendar?event=e1","call":"/calls?room=r9","people":6}],"recent":[]}"##

    func testItAsksAndReads() async throws {
        let box = Recorded.Box()
        let client = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Recorded(status: 200, body: body, seen: box))
        let today = try await client.today()
        XCTAssertEqual("https://ortus.example/api/v1/today", box.requests[0].url?.absoluteString)
        XCTAssertEqual(5, today.needs.count)
        XCTAssertTrue(today.needs[0].decides, "a signing step is an approval")
        XCTAssertEqual(.approvals, today.needs[0].place)
        XCTAssertNotNil(today.needs[0].dueDate)
        XCTAssertEqual(.thread("t1"), today.needs[1].place)
        XCTAssertEqual(.room("r1"), today.needs[2].place)
        XCTAssertEqual("#harbour-library", today.needs[2].placeAndWho.place)
        XCTAssertEqual("Daniel Okafor", today.needs[2].placeAndWho.who)
        XCTAssertEqual(.doc("d1"), today.needs[3].place)
        XCTAssertEqual(2, today.needs[3].count)
        XCTAssertEqual(.web("/tasks?project=p&task=k"), today.needs[4].place)
        XCTAssertEqual("r9", today.next[0].callRoom)
        XCTAssertEqual(6, today.next[0].people)
    }

    func testAnOlderOrEmptyAnswer() throws {
        let today = try JSONDecoder().decode(Today.self, from: Data(#"{"needs":[{"kind":"x","title":"t","path":"/x"}]}"#.utf8))
        XCTAssertEqual("", today.needs[0].detail)
        XCTAssertEqual([], today.next)
        XCTAssertNil(Today(needs: [], next: [], recent: []).joinable(now: Date()))
    }

    func testTheJoinBanner() throws {
        let today = try JSONDecoder().decode(Today.self, from: Data(body.utf8))
        let start = Date(timeIntervalSince1970: 1_795_784_400)
        // 1 h 8 min before: offered, with the minutes to say.
        let before = start.addingTimeInterval(-68 * 60)
        XCTAssertEqual("Client review", today.joinable(now: before)?.title)
        XCTAssertEqual(68, Today.minutes(until: start, now: before))
        // Three hours before: not yet.
        XCTAssertNil(today.joinable(now: start.addingTimeInterval(-3 * 3600)))
        // Going on: still; over: no more.
        XCTAssertNotNil(today.joinable(now: start.addingTimeInterval(600)))
        XCTAssertEqual(0, Today.minutes(until: start, now: start.addingTimeInterval(600)))
        XCTAssertNil(today.joinable(now: start.addingTimeInterval(3600)))
        // No call: no banner.
        let plain = Today(next: [Today.Next(title: "Lunch", start: 1_795_784_400_000, end: 1_795_787_100_000)])
        XCTAssertNil(plain.joinable(now: before))
    }
}

final class CalendarKindTests: XCTestCase {
    func event(_ kind: String?, focus: Bool? = nil, start: Int64, minutes: Int64, call: String? = nil) -> Event {
        Event(id: UUID().uuidString, summary: "e", start: start * 1000, end: (start + minutes * 60) * 1000, kind: kind, focus: focus, call: call)
    }

    func testKindsAndCalls() async throws {
        let json = #"{"events":[{"id":"e1","summary":"Client review","start":2000,"end":3000,"kind":"meeting","call":"/calls?room=r1","organizer":"a@x","attendees":[{"email":"b@x"},{"email":"A@x"}]},{"id":"e2","summary":"Write","start":1000,"end":1500,"focus":true}]}"#
        let box = Recorded.Box()
        let client = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Recorded(status: 200, body: json, seen: box))
        let events = try await client.events(from: Date(timeIntervalSince1970: 0), to: Date(timeIntervalSince1970: 86_400))
        XCTAssertEqual(["e2", "e1"], events.map(\.id))
        XCTAssertEqual("focus", events[0].kindName, "an older installation's focus flag")
        XCTAssertEqual("meeting", events[1].kindName)
        XCTAssertEqual("r1", events[1].callRoom)
        XCTAssertNil(events[0].callRoom)
        XCTAssertEqual(2, events[1].people)
        XCTAssertEqual("meeting", event("party", start: 0, minutes: 1).kindName, "an unknown kind")
    }

    func testTheDaysSummaryAndNow() {
        let nine: Int64 = 9 * 3600
        let events = [
            event("focus", start: nine, minutes: 60),
            event("meeting", start: nine + 7200, minutes: 30),
            event("focus", start: nine + 4 * 3600, minutes: 120),
            event("meeting", start: nine + 6 * 3600, minutes: 45, call: "/calls?room=r"),
            event("deadline", start: nine + 8 * 3600, minutes: 0),
        ]
        // At 13:30: the first focus is over, the second (13:00-15:00) half gone.
        let now = Date(timeIntervalSince1970: Double(nine + 4 * 3600 + 1800))
        let s = DaySummary(events, now: now)
        XCTAssertEqual(2, s.meetings)
        XCTAssertEqual(90 * 60, s.focusLeft)
        XCTAssertEqual(3, DaySummary.nowIndex(events, now: now))
        XCTAssertTrue(events[1].done(now: now))
        XCTAssertFalse(events[2].done(now: now))
        XCTAssertEqual(0, DaySummary.nowIndex(events, now: Date(timeIntervalSince1970: 0)))
        XCTAssertEqual(5, DaySummary.nowIndex(events, now: Date(timeIntervalSince1970: 86_000)))
    }

    func testANewEvent() async throws {
        let box = Recorded.Box()
        let client = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Recorded(status: 200, body: #"{"id":"e1"}"#, seen: box))
        try await client.addEvent(summary: " Site visit ", start: Date(timeIntervalSince1970: 1000), end: Date(timeIntervalSince1970: 2800), kind: "focus", attendees: Client.addresses("anna@x.example, olena@y.example;nobody"), call: true, timeZone: "Europe/Warsaw")
        let r = box.requests[0]
        XCTAssertEqual("POST", r.httpMethod)
        XCTAssertEqual("https://ortus.example/api/v1/calendar/events", r.url?.absoluteString)
        let sent = try XCTUnwrap(try JSONSerialization.jsonObject(with: r.httpBody!) as? [String: Any])
        XCTAssertEqual("Site visit", sent["summary"] as? String)
        XCTAssertEqual(1_000_000, sent["start"] as? Int)
        XCTAssertEqual(2_800_000, sent["end"] as? Int)
        XCTAssertEqual("focus", sent["kind"] as? String)
        XCTAssertEqual(true, sent["focus"] as? Bool)
        XCTAssertEqual(true, sent["call"] as? Bool)
        XCTAssertEqual(["anna@x.example", "olena@y.example"], sent["attendees"] as? [String])
        XCTAssertEqual("Europe/Warsaw", sent["tz"] as? String)
    }
}

final class LiveCallTests: XCTestCase {
    func testCallsGoingOn() async throws {
        let box = Recorded.Box()
        let body = #"{"live":[{"room":"r1","name":"harbour-library","kind":"channel","startedAt":1795784400000,"people":[{"id":"u1","name":"Jonas Berg"},{"id":"u2","name":"Sofia Reyes"}]}]}"#
        let client = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Recorded(status: 200, body: body, seen: box))
        let live = try await client.liveCalls()
        XCTAssertEqual("https://ortus.example/api/v1/calls/live", box.requests[0].url?.absoluteString)
        XCTAssertEqual("r1", live[0].id)
        XCTAssertEqual(2, live[0].people?.count)
        XCTAssertEqual(Date(timeIntervalSince1970: 1_795_784_400), live[0].startDate)
    }

    func testTheCallsClockAndPeople() throws {
        let info = try JSONDecoder().decode(CallInfo.self, from: Data(#"{"id":"c","room":"r","startedAt":1000,"sessions":[{"session":"s1","user":"u1"},{"session":"s2","user":"u1"},{"session":"s3","user":"u2"}],"people":{}}"#.utf8))
        XCTAssertEqual(2, info.peopleCount, "one person on two devices is one")
        XCTAssertEqual(Date(timeIntervalSince1970: 1), info.startDate)
        XCTAssertEqual("0:00", CallClock.elapsed(-5))
        XCTAssertEqual("4:05", CallClock.elapsed(245))
        XCTAssertEqual("24:18", CallClock.elapsed(24 * 60 + 18))
        XCTAssertEqual("1:02:03", CallClock.elapsed(3723))
    }

    func testTheSpeakerAndTheStrip() {
        let all = ["s1", "s2", "s3"]
        XCTAssertEqual("s2", CallClock.speaker(levels: ["s1": 0.01, "s2": 0.4, "s3": 0.2], current: "s1", everyone: all))
        XCTAssertEqual("s3", CallClock.speaker(levels: ["s1": 0.01], current: "s3", everyone: all), "quiet: whoever spoke last")
        XCTAssertEqual("s1", CallClock.speaker(levels: [:], current: "gone", everyone: all), "else the first")
        XCTAssertNil(CallClock.speaker(levels: ["x": 1], current: nil, everyone: []))
        XCTAssertEqual(["a", "b", "c"], CallClock.strip(["a", "b", "c"]).shown)
        let four = CallClock.strip(["a", "b", "c", "d"])
        XCTAssertEqual(["a", "b"], four.shown)
        XCTAssertEqual(2, four.more)
    }
}

final class ChatFileTests: XCTestCase {
    func testFilesInMessagesAndTheRoomsPeople() async throws {
        let messages = try JSONDecoder().decode(Messages.self, from: Data(#"{"messages":[{"id":"$1","sender":"@u:o","text":"facade-v4.png","at":1,"file":{"id":"f1","name":"facade-v4.png","mime":"image/png"}},{"id":"$2","sender":"@u:o","text":"See plan.pdf","at":2,"file":{"id":"f2","name":"plan.pdf","mime":"application/pdf"}},{"id":"$3","sender":"@u:o","text":"hi","at":3}],"people":{}}"#.utf8))
        XCTAssertTrue(messages.messages[0].file?.isImage == true)
        XCTAssertEqual("", messages.messages[0].shownText, "the name is not said twice")
        XCTAssertEqual("See plan.pdf", messages.messages[1].shownText)
        XCTAssertEqual("PDF", messages.messages[1].file?.badge)
        XCTAssertNil(messages.messages[2].file)
        let box = Recorded.Box()
        let client = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Recorded(status: 200, body: #"{"id":"r1","members":[{"id":"@a:o","state":"join"},{"id":"@b:o","state":"join"},{"id":"@c:o","state":"invite"}]}"#, seen: box))
        let room = try await client.room("r1")
        XCTAssertEqual(2, room.people)
        XCTAssertEqual("https://ortus.example/api/v1/chat/rooms/r1", box.requests[0].url?.absoluteString)
    }

    func testDays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let d = { (h: Double) in Date(timeIntervalSince1970: h * 3600) }
        XCTAssertEqual([0, 2], ChatDays.starts([d(1), d(5), d(25), d(26)], calendar: cal))
        XCTAssertEqual([], ChatDays.starts([], calendar: cal))
    }

    func testAFileGoesUpIntoChatFilesThenIntoTheRoom() async throws {
        let box = Recorded.Box()
        let bodies = [
            #"{"items":[{"id":"x","name":"Chat files","kind":"file"}],"path":[]}"#,
            #"{"id":"folder1","name":"Chat files","kind":"folder"}"#,
            #"{"id":"up1","partSize":4}"#,
            "{}", "{}", "{}",
            #"{"id":"file1","name":"a.txt","kind":"file"}"#,
            #"{"id":"$m"}"#,
        ]
        let client = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Scripted(bodies: bodies, seen: box))
        let folder = try await client.topFolder(["Chat files"])
        XCTAssertEqual("folder1", folder, "a file of that name is not the folder: one is made")
        let id = try await client.upload(name: "a.txt", mime: "text/plain", data: Data("0123456789".utf8), into: folder)
        XCTAssertEqual("file1", id)
        try await client.sayFile(id, in: "r1")
        let r = box.requests
        XCTAssertEqual("/api/v1/drive/folders", r[1].url?.path)
        let started = try XCTUnwrap(try JSONSerialization.jsonObject(with: r[2].httpBody!) as? [String: Any])
        XCTAssertEqual(10, started["size"] as? Int)
        XCTAssertEqual("folder1", started["parent"] as? String)
        // Three parts of at most four bytes, numbered from 0.
        XCTAssertEqual(["PUT", "PUT", "PUT"], r[3...5].map { $0.httpMethod ?? "" })
        XCTAssertEqual(["/api/v1/drive/uploads/up1/parts/0", "/api/v1/drive/uploads/up1/parts/1", "/api/v1/drive/uploads/up1/parts/2"], r[3...5].map { $0.url?.path ?? "" })
        XCTAssertEqual(["0123", "4567", "89"], r[3...5].map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) })
        XCTAssertEqual("application/octet-stream", r[3].value(forHTTPHeaderField: "Content-Type"))
        XCTAssertEqual("ortus", r[3].value(forHTTPHeaderField: "X-Requested-With"))
        XCTAssertEqual("/api/v1/drive/uploads/up1/finish", r[6].url?.path)
        let said = try XCTUnwrap(try JSONSerialization.jsonObject(with: r[7].httpBody!) as? [String: Any])
        XCTAssertEqual("file1", said["file"] as? String)
        XCTAssertEqual("", said["text"] as? String)
    }

    func testNeverIntoASealedRoom() async throws {
        let box = Recorded.Box()
        let client = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Recorded(status: 200, body: "{}", seen: box))
        client.markSealed(["r1"])
        do {
            try await client.sayFile("f1", in: "r1")
            XCTFail("sent into a sealed room")
        } catch let e as SealedRoom {
            XCTAssertEqual("r1", e.room)
        }
        XCTAssertTrue(box.requests.isEmpty)
    }

    func testAThumbnailIsBytes() async throws {
        let box = Recorded.Box()
        let client = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Recorded(status: 200, body: "PNG", seen: box))
        let data = try await client.thumbnail("f 1")
        XCTAssertEqual(Data("PNG".utf8), data)
        XCTAssertEqual("https://ortus.example/api/v1/drive/items/f%201/thumbnail", box.requests[0].url?.absoluteString)
        XCTAssertEqual("Bearer t", box.requests[0].value(forHTTPHeaderField: "Authorization"))
        let failing = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Recorded(status: 404, body: #"{"error":{"code":"not_found","message":"No preview."}}"#, seen: box))
        do {
            _ = try await failing.thumbnail("f1")
            XCTFail("no thumbnail")
        } catch let e as APIError {
            XCTAssertEqual(404, e.status)
        }
    }
}

final class SearchKindTests: XCTestCase {
    func hit(_ app: String, _ id: String) -> SearchHit {
        try! JSONDecoder().decode(SearchHit.self, from: Data(#"{"app":"\#(app)","id":"\#(id)","title":"t"}"#.utf8))
    }

    func testChipsAndGroups() async throws {
        let hits = [hit("mail", "m1"), hit("people", "p1"), hit("calendar", "e1"), hit("drive", "f1"), hit("chat", "r1"), hit("docs", "d1"), hit("mail", "m2")]
        XCTAssertEqual(["rooms", "files", "people", "mail", "calendar"], SearchKind.all.grouped(hits).map(\.group))
        XCTAssertEqual(["f1", "d1"], SearchKind.all.grouped(hits)[1].hits.map(\.id))
        XCTAssertEqual(["mail"], SearchKind.mail.grouped(hits).map(\.group))
        XCTAssertEqual(["m1", "m2"], SearchKind.mail.grouped(hits)[0].hits.map(\.id))
        XCTAssertEqual([], SearchKind.people.grouped([hit("mail", "m1")]).map(\.group))
        XCTAssertTrue(SearchKind.rooms.admits(hit("chat", "r")))
        XCTAssertFalse(SearchKind.files.admits(hit("people", "p")))

        let box = Recorded.Box()
        let client = Client(server: URL(string: "https://ortus.example")!, token: "t", transport: Recorded(status: 200, body: #"{"results":[],"words":["harbour"]}"#, seen: box))
        let answer = try await client.find("harbour from:anna")
        XCTAssertEqual(["harbour"], answer.words)
    }

    func testHighlights() {
        let text = "Re: Harbour Library, harbour slab"
        let ranges = Highlight.ranges(in: text, words: ["harbour"])
        XCTAssertEqual(["Harbour", "harbour"], ranges.map { String(text[$0]) })
        let overlapping = Highlight.ranges(in: "Façade renders", words: ["facade", "ade ren"])
        XCTAssertEqual(["Façade ren"], overlapping.map { String("Façade renders"[$0]) })
        XCTAssertEqual([], Highlight.ranges(in: "x", words: [""]))
        XCTAssertEqual(["gauge", "report"], Highlight.words(" gauge  report from:anna "))
    }

    func testRecentSearches() throws {
        var list: [String] = []
        for w in ["a", "b", "c", "d", "e", "f", "g", "h", "i"] { list = RecentSearches.adding(w, to: list) }
        XCTAssertEqual(["i", "h", "g", "f", "e", "d", "c", "b"], list, "the last eight, newest first")
        list = RecentSearches.adding(" E ", to: list)
        XCTAssertEqual(["E", "i", "h", "g", "f", "d", "c", "b"], list, "once each")
        XCTAssertEqual(list, RecentSearches.adding("  ", to: list))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ortus-recent-\(UUID().uuidString)"))
        XCTAssertEqual([], RecentSearches.load(defaults))
        _ = RecentSearches.add("gauge", defaults)
        XCTAssertEqual(["lintel", "gauge"], RecentSearches.add("lintel", defaults))
        XCTAssertEqual(["lintel", "gauge"], RecentSearches.load(defaults))
        RecentSearches.clear(defaults)
        XCTAssertEqual([], RecentSearches.load(defaults))
    }
}
