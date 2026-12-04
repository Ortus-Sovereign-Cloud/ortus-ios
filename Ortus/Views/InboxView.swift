import OrtusKit
import SwiftUI

/// The Mail tab: "Needs you" (what waits for the person across apps,
/// from core's Today: approvals with their due time, mail to answer,
/// mentions, comments; each opens where it is) or "Everything" (the
/// mail: categories with their unread counts, folders, threads newest
/// first with a preview). A call starting within two hours is offered
/// above the tab bar.
struct InboxView: View {
    @EnvironmentObject var model: AppModel
    @State private var showNeeds = true
    @State private var today: Today?
    @State private var todayFailure: String?
    @State private var joining: AnsweredCall?
    @State private var category: JMAP.Category = .important
    @State private var folder: JMAP.Folder = .inbox
    @State private var composing = false
    @State private var note: String?
    @State private var emails: [Email] = []
    @State private var unread: [JMAP.Category: Int] = [:]
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        pill(String(localized: "needs.pill \(today?.needs.count ?? 0)"), on: showNeeds, id: "needsYou") {
                            showNeeds = true
                            Task { await loadToday() }
                        }
                        pill(String(localized: "needs.everything"), on: !showNeeds, id: "everything") { showNeeds = false }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                if showNeeds {
                    needs
                } else {
                    everything
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(showNeeds ? String(localized: "inbox.title") : name(folder))
            .sheet(isPresented: $composing) {
                ComposeView(sent: {
                    note = String(localized: "thread.sent")
                    Task { await load() }
                })
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { composing = true } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel(Text("compose.title"))
                        .accessibilityIdentifier("compose")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(JMAP.Folder.allCases, id: \.self) { f in
                            Button {
                                folder = f
                                showNeeds = false
                                emails = []
                                Task { await load() }
                            } label: {
                                if f == folder { Label(name(f), systemImage: "checkmark") } else { Text(name(f)) }
                            }
                        }
                    } label: {
                        Image(systemName: "folder")
                    }
                    .accessibilityLabel(Text("folder.choose"))
                    .accessibilityIdentifier("folders")
                }
            }
            .topBar()
            .withTabBar(0) {
                // The next call, when it starts within two hours (looked at again every half minute).
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    if let next = today?.joinable(now: context.date), let room = next.callRoom {
                        JoinBanner(next: next, now: context.date) { joining = AnsweredCall(room: room, title: next.title) }
                    }
                }
            }
            .navigationDestination(for: String.self) { ThreadView(threadID: $0) }
            .opensPlaces()
            .refreshable {
                await loadToday()
                await load()
            }
            .task {
                await loadToday()
                await load()
            }
            .onChange(of: model.tab) {
                if model.tab == 0 { Task { await loadToday() } }
            }
            .fullScreenCover(item: $joining) { call in CallView(room: call.room, title: call.title) }
        }
    }

    @ViewBuilder
    private var needs: some View {
        ListStatus(failure: todayFailure, isEmpty: today?.needs.isEmpty == true, empty: "needs.empty") { await loadToday() }
        ForEach(today?.needs ?? []) { item in
            PlaceLink(place: item.place) { NeedRow(item: item, preview: preview(item)) }
                .listRowBackground(Theme.background)
                .accessibilityIdentifier("need-" + item.kind)
        }
    }

    @ViewBuilder
    private var everything: some View {
        if folder == .inbox {
            Section {
                HStack(spacing: 8) {
                    ForEach(JMAP.Category.allCases, id: \.self) { c in
                        pill(chip(c), on: c == category, id: "category-" + c.rawValue) {
                            category = c
                            Task { await load() }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        if let error {
            Text(error).foregroundStyle(Theme.red)
        }
        if let note {
            Text(note).font(.callout).foregroundStyle(Theme.muted).listRowBackground(Color.clear).accessibilityIdentifier("note")
        }
        ForEach(emails) { e in
            NavigationLink(value: e.threadId) { Row(email: e, sent: folder == .sent) }
                .listRowBackground(Theme.background)
        }
        if emails.isEmpty && error == nil {
            Text("inbox.empty").foregroundStyle(Theme.muted).listRowBackground(Color.clear)
        }
    }

    /// A pill of the board: lit when chosen.
    private func pill(_ label: String, on: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.subheadline.weight(on ? .semibold : .medium))
                .lineLimit(1)
                .padding(.horizontal, 14).frame(minHeight: 36)
                .foregroundStyle(on ? Theme.background : Theme.text2)
                .background(on ? Theme.text : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(on ? Color.clear : Theme.line))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    /// A mail's first words, when the mail is among those loaded.
    private func preview(_ item: Today.Item) -> String? {
        guard item.kind == "mail", case let .thread(id) = item.place else { return nil }
        return emails.first { $0.threadId == id }?.preview
    }

    private func loadToday() async {
        guard let client = model.client else { return }
        do {
            try await quickly({ try await client.today() }) { today = $0 }
            todayFailure = nil
        } catch {
            todayFailure = model.listFailure(error, showing: today != nil)
        }
    }

    private func chip(_ c: JMAP.Category) -> String {
        // The key built first: an interpolation inside a LocalizationValue
        // is a format argument, so "inbox.%@" would be looked up instead.
        let key = "inbox." + c.rawValue
        let name = String(localized: String.LocalizationValue(stringLiteral: key))
        let n = unread[c] ?? 0
        return n > 0 ? "\(name) \(n.formatted())" : name
    }

    private func name(_ f: JMAP.Folder) -> String {
        String(localized: String.LocalizationValue(stringLiteral: "folder." + f.rawValue))
    }

    private func load() async {
        guard let client = model.client else { return }
        do {
            if folder == .inbox {
                let category = category
                try await quickly({ try await client.inbox(category) }) { got in
                    emails = got.emails
                    unread = got.unread
                }
            } else {
                let folder = folder
                try await quickly({ try await client.folder(folder) }) { emails = $0 }
            }
            error = nil
        } catch {
            self.error = model.say(error)
        }
    }
}

/// Two letters for a sender.
func initials(_ name: String) -> String {
    let words = name.split(separator: " ").prefix(2)
    let letters = words.compactMap(\.first).map(String.init).joined()
    return (letters.isEmpty ? String(name.prefix(2)) : letters).uppercased()
}

private struct Row: View {
    let email: Email
    /// In Sent: who it went to, and how its delivery goes.
    var sent = false

    private var who: String { sent ? email.recipients : email.sender }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(initials(who)).font(.footnote.bold()).foregroundStyle(Theme.background)
                .frame(width: 40, height: 40).background(Theme.accent.opacity(0.85), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(who).font(.body.weight(email.unread && !sent ? .bold : .regular)).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer()
                    if sent, let state = email.deliveryState {
                        Text(state == "failed" ? "delivery.failed" : "delivery.trying")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(state == "failed" ? Theme.red : Theme.orange)
                    }
                    Text(when(email.date)).font(.footnote).foregroundStyle(Theme.muted)
                }
                Text(email.subject).font(.subheadline).foregroundStyle(Theme.text).lineLimit(1)
                if let preview = email.preview, !preview.isEmpty {
                    Text(preview).font(.footnote).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// "10:42" today, "Tue" this week, else "17 Nov".
func when(_ date: Date?) -> String {
    guard let date else { return "" }
    let cal = Calendar.current
    if cal.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
    if let days = cal.dateComponents([.day], from: date, to: .now).day, days < 7 { return date.formatted(.dateTime.weekday(.abbreviated)) }
    return date.formatted(.dateTime.day().month(.abbreviated))
}

/// One thing that needs the person, as the board shows it: who or where
/// first (with the due time in orange, else when), then what, then a
/// preview or quote.
private struct NeedRow: View {
    let item: Today.Item
    let preview: String?

    private var lines: (first: String, second: String?, third: String?) {
        switch item.kind {
        case "approval", "review":
            let what = item.kind == "review" ? String(localized: "needs.sign \(item.title)") : String(localized: "needs.approve \(item.title)")
            return (item.detail.isEmpty ? item.title : item.detail, item.detail.isEmpty ? nil : what, item.detail.isEmpty ? what : nil)
        case "mail":
            return (item.detail.isEmpty ? item.title : item.detail, item.detail.isEmpty ? nil : item.title, preview)
        case "mention":
            let (place, who) = item.placeAndWho
            return (place ?? who, place == nil ? nil : who, item.title)
        case "comments":
            return (item.title, String(localized: "needs.comments \(Int(item.count ?? 1))"), nil)
        default:
            return (item.title, item.detail.isEmpty ? nil : item.detail, nil)
        }
    }

    var body: some View {
        let lines = self.lines
        let tint = Theme.kind(item.kind)
        HStack(alignment: .top, spacing: 12) {
            Text(initials(lines.first.trimmingCharacters(in: CharacterSet(charactersIn: "#“”\" "))))
                .font(.footnote.weight(.semibold)).foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(tint.opacity(0.18), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(lines.first).font(.body.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer(minLength: 4)
                    if let due = item.dueDate {
                        Text("needs.due \(dueText(due))").font(.footnote).foregroundStyle(Theme.orange)
                    } else if item.at > 0 {
                        Text(when(item.date)).font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
                if let second = lines.second, !second.isEmpty {
                    Text(second).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text).lineLimit(1)
                }
                if let third = lines.third, !third.isEmpty {
                    Text(third).font(.footnote).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    /// "14:00" today, else the day.
    private func dueText(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened) : date.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// "In 1 h 8 min · Client review · Join", above the tab bar.
struct JoinBanner: View {
    let next: Today.Next
    let now: Date
    let join: () -> Void

    private var startsIn: String {
        let minutes = Today.minutes(until: next.startDate, now: now)
        if minutes == 0 { return String(localized: "join.now") }
        let span = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return String(localized: "join.in \(span)")
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(startsIn).font(.footnote).foregroundStyle(Color(hex: 0xA9B8FF))
                Text(next.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Button(action: join) {
                Text("join.button").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.background)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("join.call \(next.title)"))
            .accessibilityIdentifier("joinCall")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color(hex: 0x16233A).opacity(0.85), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.accent.opacity(0.35)))
        .padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("joinBanner")
    }
}
