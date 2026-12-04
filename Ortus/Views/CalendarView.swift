import OrtusKit
import SwiftUI

/// MobileCalendar: the day's weekday, its date with the meetings and the
/// focus time left; This week and New event; the week as a strip of days;
/// the day as a timeline in time order, Now marked, each event coloured
/// by its kind (meetings accent, focus lime, deadlines orange, rooms
/// teal), past ones done, Join for an event's call, invitations to answer.
struct CalendarView: View {
    @EnvironmentObject var model: AppModel
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var events: [Event] = []
    @State private var failure: String?
    @State private var creating = false
    @State private var showingWeek = false
    @State private var joining: AnsweredCall?

    private var week: [Date] {
        let cal = Calendar.current
        let start = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    /// "2 December · 3 meetings · 2 h focus left".
    private var summary: String {
        let s = DaySummary(events, now: .now)
        var parts = [day.formatted(.dateTime.day().month(.wide)), String(localized: "calendar.meetings \(s.meetings)")]
        if s.focusLeft >= 60 { parts.append(String(localized: "calendar.focusLeft \(span(s.focusLeft))")) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.formatted(.dateTime.weekday(.wide))).font(.largeTitle.bold()).foregroundStyle(Theme.text)
                            .accessibilityAddTraits(.isHeader)
                        Text(summary).font(.subheadline).foregroundStyle(Theme.muted).accessibilityIdentifier("daySummary")
                    }
                    HStack(spacing: 8) {
                        Button { showingWeek = true } label: {
                            Label("calendar.thisWeek", systemImage: "calendar").font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .foregroundStyle(Theme.text2)
                                .overlay(Capsule().stroke(Theme.line))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("thisWeek")
                        Spacer()
                    }
                    strip
                    if let failure {
                        Text(failure).foregroundStyle(Theme.red).accessibilityIdentifier("listFailed")
                    }
                    timeline
                }
                .padding(16)
            }
            .background(Theme.background)
            .topBar()
            .withTabBar(3) {
                HStack {
                    Spacer()
                    Button { creating = true } label: {
                        Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(Theme.background)
                            .frame(width: 56, height: 56)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("calendar.newEvent"))
                    .accessibilityIdentifier("newEvent")
                }
                .padding(.bottom, 10)
                .padding(.trailing, 8)
            }
            .refreshable { await load() }
            .task { await load() }
            .sheet(isPresented: $creating) {
                NewEventSheet(day: day) { start in
                    day = Calendar.current.startOfDay(for: start)
                    Task { await load() }
                }
            }
            .sheet(isPresented: $showingWeek) { WeekSheet(days: week) }
            .fullScreenCover(item: $joining) { call in CallView(room: call.room, title: call.title) }
        }
    }

    private var strip: some View {
        HStack(spacing: 4) {
            ForEach(week, id: \.self) { d in
                let chosen = Calendar.current.isDate(d, inSameDayAs: day)
                Button {
                    day = d
                    Task { await load() }
                } label: {
                    VStack(spacing: 2) {
                        Text(d.formatted(.dateTime.weekday(.narrow))).font(.caption)
                        Text(d.formatted(.dateTime.day())).font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(chosen ? Theme.background : Theme.text)
                    .background(chosen ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(d.formatted(.dateTime.weekday(.wide).day().month(.wide))))
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private var timeline: some View {
        let now = Date()
        let today = Calendar.current.isDateInToday(day)
        let nowAt = today ? DaySummary.nowIndex(events, now: now) : -1
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(events.enumerated()), id: \.offset) { pair in
                if pair.offset == nowAt { NowLine(now: now) }
                HStack(alignment: .top, spacing: 10) {
                    Text(pair.element.allDay == true ? "" : pair.element.startDate.formatted(date: .omitted, time: .shortened))
                        .font(.caption).foregroundStyle(Theme.muted)
                        .frame(width: 48, alignment: .leading)
                        .padding(.top, 12)
                    EventCard(event: pair.element, now: now, answer: { await answer(pair.element, $0) }) { room in
                        joining = AnsweredCall(room: room, title: pair.element.summary)
                    }
                }
            }
            if nowAt == events.count { NowLine(now: now) }
            if events.isEmpty && failure == nil {
                Text("calendar.free").foregroundStyle(Theme.muted)
            }
        }
    }

    private func load() async {
        guard let client = model.client else { return }
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        let start = day
        do {
            try await quickly({ try await client.events(from: start, to: end) }) { events = $0 }
            failure = nil
        } catch {
            failure = model.listFailure(error, showing: !events.isEmpty)
        }
    }

    private func answer(_ e: Event, _ a: String) async {
        try? await model.client?.answer(e, a)
        await load()
    }
}

/// A span of time as words ("2 h", "1 h 30 min"), in the person's language.
func span(_ seconds: TimeInterval) -> String {
    Duration.seconds(Int(seconds)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
}

/// What a kind of event is called.
func kindName(_ kind: String) -> String {
    String(localized: String.LocalizationValue(stringLiteral: "kind." + kind))
}

/// The red Now line, with the time.
private struct NowLine: View {
    let now: Date

    var body: some View {
        HStack(spacing: 10) {
            Text(now.formatted(date: .omitted, time: .shortened)).font(.caption.weight(.semibold)).foregroundStyle(Color(hex: 0xFF9A90))
                .frame(width: 48, alignment: .leading)
            Capsule().fill(Theme.red).frame(height: 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("calendar.now \(now.formatted(date: .omitted, time: .shortened))"))
        .accessibilityIdentifier("nowLine")
    }
}

/// One event: its kind's colour, title, what it is, how long, done once
/// over, how many people or where; Join for its call; Yes, Maybe, No
/// while it waits for an answer.
struct EventCard: View {
    let event: Event
    var now = Date()
    let answer: (String) async -> Void
    /// Joins the event's call (in its room).
    var join: ((String) -> Void)?

    private var done: Bool { event.done(now: now) }

    private var detail: String {
        var parts = [kindName(event.kindName)]
        if event.end > event.start, event.allDay != true { parts.append(span(Double(event.end - event.start) / 1000)) }
        if done { parts.append(String(localized: "calendar.done")) }
        if event.people > 1 {
            parts.append(String(localized: "people.count \(event.people)"))
        } else if let place = event.location, !place.isEmpty {
            parts.append(place)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let tint = Theme.kind(event.kindName)
        let strong = event.callRoom != nil && !done
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.summary).font(strong ? .body.weight(.semibold) : .subheadline.weight(.medium)).foregroundStyle(Theme.text)
                    Text(detail).font(.caption).foregroundStyle(Theme.text2)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                if let room = event.callRoom, !done, let join {
                    Button { join(room) } label: {
                        Text("join.button").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.background)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("join.call \(event.summary)"))
                    .accessibilityIdentifier("joinEvent")
                }
            }
            if event.waiting {
                HStack(spacing: 8) {
                    button("rsvp.yes", "accepted")
                    button("rsvp.maybe", "tentative")
                    button("rsvp.no", "declined")
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(strong ? 0.14 : 0.1), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(strong ? 0.45 : 0.28)))
        .opacity(done ? 0.75 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("event")
    }

    private func button(_ label: LocalizedStringKey, _ value: String) -> some View {
        Button { Task { await answer(value) } } label: {
            Text(label).font(.subheadline.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 44)
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(Theme.text)
        }
        .buttonStyle(.plain)
    }
}

/// This week: each day's events, in time order.
private struct WeekSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let days: [Date]
    @State private var events: [Event] = []
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                ListStatus(failure: failure, isEmpty: false, empty: "calendar.free") { await load() }
                ForEach(days, id: \.self) { d in
                    let mine = events.filter { Calendar.current.isDate($0.startDate, inSameDayAs: d) }
                    Section {
                        if mine.isEmpty {
                            Text("calendar.free").font(.subheadline).foregroundStyle(Theme.muted)
                        }
                        ForEach(Array(mine.enumerated()), id: \.offset) { pair in
                            HStack(spacing: 10) {
                                Circle().fill(Theme.kind(pair.element.kindName)).frame(width: 8, height: 8).accessibilityHidden(true)
                                Text(pair.element.allDay == true ? "" : pair.element.startDate.formatted(date: .omitted, time: .shortened))
                                    .font(.footnote).foregroundStyle(Theme.muted)
                                Text(pair.element.summary).foregroundStyle(Theme.text).lineLimit(1)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        Text(d.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("calendar.thisWeek")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("sheet.close") { dismiss() }.accessibilityIdentifier("closeSheet")
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard let client = model.client, let first = days.first, let last = days.last else { return }
        let end = Calendar.current.date(byAdding: .day, value: 1, to: last) ?? last
        do {
            try await quickly({ try await client.events(from: first, to: end) }) { events = $0 }
            failure = nil
        } catch {
            failure = model.listFailure(error, showing: !events.isEmpty)
        }
    }
}

/// New event: a title, its kind, the day and times, the people by address,
/// and a call if wanted.
private struct NewEventSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let saved: (Date) -> Void
    @State private var title = ""
    @State private var kind = "meeting"
    @State private var date: Date
    @State private var from: Date
    @State private var to: Date
    @State private var people = ""
    @State private var call = false
    @State private var error: String?
    @State private var busy = false

    init(day: Date, saved: @escaping (Date) -> Void) {
        self.saved = saved
        let cal = Calendar.current
        // The next whole hour on the day shown today, else 9:00 on it.
        let start: Date
        if cal.isDateInToday(day) {
            start = cal.nextDate(after: .now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? .now
        } else {
            start = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }
        _date = State(initialValue: start)
        _from = State(initialValue: start)
        _to = State(initialValue: start.addingTimeInterval(3600))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("event.title", text: $title).accessibilityIdentifier("eventTitle")
                Picker("event.kind", selection: $kind) {
                    ForEach(Event.kinds, id: \.self) { k in Text(kindName(k)).tag(k) }
                }
                .accessibilityIdentifier("eventKind")
                DatePicker("event.date", selection: $date, displayedComponents: .date)
                DatePicker("event.from", selection: $from, displayedComponents: .hourAndMinute)
                DatePicker("event.to", selection: $to, displayedComponents: .hourAndMinute)
                TextField("event.people", text: $people, prompt: Text("event.peopleHint"))
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("eventPeople")
                Toggle("event.call", isOn: $call).accessibilityIdentifier("eventCall")
                if let error {
                    Text(error).foregroundStyle(Theme.red).accessibilityIdentifier("eventError")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("calendar.newEvent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("event.cancel") { dismiss() }.accessibilityIdentifier("eventCancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("event.save") { Task { await save() } }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                        .accessibilityIdentifier("eventSave")
                }
            }
        }
    }

    /// The day of `date` at the time of `time`.
    private func at(_ time: Date) -> Date {
        let cal = Calendar.current
        let t = cal.dateComponents([.hour, .minute], from: time)
        return cal.date(bySettingHour: t.hour ?? 0, minute: t.minute ?? 0, second: 0, of: date) ?? date
    }

    private func save() async {
        guard let client = model.client else { return }
        let start = at(from)
        let end = at(to)
        guard end > start else {
            error = String(localized: "event.badTimes")
            return
        }
        busy = true
        defer { busy = false }
        do {
            try await client.addEvent(summary: title, start: start, end: end, kind: kind, attendees: Client.addresses(people), call: call)
            saved(start)
            dismiss()
        } catch {
            self.error = model.say(error)
        }
    }
}
