import OrtusKit
import SwiftUI

/// MobileNotifications: alerts, approvals, mentions and updates, newest
/// first, each opening what it is about; all marked read on opening.
struct NotificationsView: View {
    @EnvironmentObject var model: AppModel
    @State private var items: [Notice] = []
    @State private var failure: String?
    @State private var loaded = false

    var body: some View {
        List {
            ListStatus(failure: failure, isEmpty: loaded && items.isEmpty, empty: "notify.empty") { await load() }
            ForEach(items) { n in
                PlaceLink(place: Place(path: n.path ?? "/" + n.app)) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: icon(n.kind)).foregroundStyle(n.kind == "alert" ? Theme.red : Theme.accent).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.title).font(.body.weight(n.read ? .regular : .semibold)).foregroundStyle(Theme.text)
                            if let d = n.detail, !d.isEmpty { Text(d).font(.subheadline).foregroundStyle(Theme.muted) }
                            Text(n.date.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                }
                .listRowBackground(Theme.background)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("notify.title")
        .opensPlaces()
        .refreshable { await load() }
        .task {
            await load()
            if failure == nil {
                // Read now, even when the list closes at once: the bell's
                // number goes.
                Task {
                    try? await model.client?.markNoticesRead()
                    await model.refreshUnread()
                }
            }
        }
    }

    private func load() async {
        guard let client = model.client else { return }
        do {
            items = try await client.notices()
            failure = nil
            loaded = true
        } catch {
            failure = model.listFailure(error, showing: !items.isEmpty)
        }
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "alert": "exclamationmark.triangle.fill"
        case "approval": "checkmark.seal"
        case "mention": "at"
        default: "bell"
        }
    }
}

/// MobileSearch, full screen: the field with Cancel, chips for the kind
/// (All, People, Files, Mail, Rooms), results grouped by kind with the
/// words found highlighted; before searching, the recent searches (kept
/// on this phone only). A result opens what it found, where the web
/// would open it.
struct SearchView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var answer: SearchAnswer?
    @State private var kind: SearchKind = .all
    @State private var recent: [String] = RecentSearches.load()
    @State private var failure: String?
    @State private var path = NavigationPath()
    @FocusState private var focused: Bool

    private var typed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var groups: [(group: String, hits: [SearchHit])] { kind.grouped(answer?.results ?? []) }
    private var found: [String] { answer?.words ?? Highlight.words(typed) }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted).accessibilityHidden(true)
                        TextField("search.prompt", text: $words)
                            .focused($focused)
                            .submitLabel(.search)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(Theme.text)
                            .onSubmit {
                                recent = RecentSearches.add(typed)
                                Task { await search() }
                            }
                            .accessibilityLabel(Text("search.title"))
                            .accessibilityIdentifier("searchField")
                        if !words.isEmpty {
                            Button { words = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted).frame(minWidth: 32, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("search.clear"))
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(focused ? Theme.accent : Theme.line))
                    Button("search.cancel") { dismiss() }
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("closeSheet")
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SearchKind.allCases, id: \.self) { k in chip(k) }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 6)
                List {
                    ListStatus(failure: failure, isEmpty: answer != nil && !typed.isEmpty && groups.isEmpty, empty: "search.none") { await search() }
                    if typed.isEmpty && !recent.isEmpty {
                        Section {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(recent, id: \.self) { r in
                                        Button { words = r } label: {
                                            Text(r).font(.footnote).foregroundStyle(Theme.text2)
                                                .padding(.horizontal, 12).frame(minHeight: 36)
                                                .background(Theme.surface, in: Capsule())
                                                .overlay(Capsule().stroke(Theme.line))
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("recentSearch")
                                    }
                                }
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        } header: {
                            HStack {
                                groupHeader(Text("search.recent"))
                                Spacer()
                                Button("search.clear") {
                                    RecentSearches.clear()
                                    recent = []
                                }
                                .font(.caption)
                                .foregroundStyle(Theme.accent)
                                .accessibilityIdentifier("clearRecent")
                            }
                        }
                    }
                    if !typed.isEmpty {
                        ForEach(groups, id: \.group) { g in
                            Section {
                                ForEach(g.hits, id: \.key) { h in
                                    PlaceLink(place: h.place) { HitRow(hit: h, words: found) }
                                        .accessibilityIdentifier("hit-" + h.app)
                                        .listRowBackground(Theme.background)
                                }
                            } header: {
                                groupHeader(Text(groupName(g.group)))
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .opensPlaces()
            // As the web does: results while typing, once the typing pauses.
            .task(id: words) {
                try? await Task.sleep(nanoseconds: 300_000_000)
                if !Task.isCancelled { await search() }
            }
            // Opening a result keeps the words among the recent searches.
            .onChange(of: path.count) {
                if path.count > 0 { recent = RecentSearches.add(typed) }
            }
            .onAppear { focused = true }
        }
    }

    private func groupHeader(_ text: Text) -> some View {
        text.font(.caption.weight(.semibold)).foregroundStyle(Theme.muted).textCase(.uppercase)
    }

    private func chip(_ k: SearchKind) -> some View {
        let on = k == kind
        return Button { kind = k } label: {
            Text(String(localized: String.LocalizationValue(stringLiteral: "search.kind." + k.rawValue)))
                .font(.subheadline.weight(on ? .semibold : .medium))
                .padding(.horizontal, 14).frame(minHeight: 36)
                .foregroundStyle(on ? Theme.background : Theme.text2)
                .background(on ? Theme.text : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(on ? Color.clear : Theme.line))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("kind-" + k.rawValue)
    }

    /// A group's name: the kinds of the chips, else the app's own name.
    private func groupName(_ group: String) -> String {
        if ["rooms", "files", "people", "mail"].contains(group) {
            return String(localized: String.LocalizationValue(stringLiteral: "search.kind." + group))
        }
        return appName(group)
    }

    private func search() async {
        let w = typed
        guard let client = model.client, !w.isEmpty else {
            answer = nil
            failure = nil
            return
        }
        do {
            answer = try await client.find(w)
            failure = nil
        } catch {
            answer = nil
            failure = model.listFailure(error, showing: false)
        }
    }
}

/// An app's name as the web names it ("drive" is Drive).
func appName(_ app: String) -> String {
    let key = "app." + app
    let name = String(localized: String.LocalizationValue(stringLiteral: key))
    return name == key ? app : name
}

/// One result: its kind's mark, its title and a line under it, the words
/// searched for highlighted.
private struct HitRow: View {
    let hit: SearchHit
    let words: [String]

    private var title: String { hit.title.isEmpty ? (hit.meta?.from ?? "") : hit.title }
    private var line: String {
        var parts: [String] = []
        if let s = hit.snippet, !s.isEmpty { parts.append(s) } else if let from = hit.meta?.from, !from.isEmpty, !hit.title.isEmpty { parts.append(from) }
        if let at = hit.at, at > 0 { parts.append(when(Date(timeIntervalSince1970: Double(at) / 1000))) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            mark.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(highlighted(title)).font(.body).foregroundStyle(Theme.text).lineLimit(1)
                if !line.isEmpty {
                    Text(highlighted(line)).font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
                }
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var mark: some View {
        switch SearchKind.group(of: hit) {
        case "rooms":
            Text(verbatim: "#").font(.body.weight(.semibold)).foregroundStyle(Theme.teal)
                .frame(width: 36, height: 36).background(Theme.teal.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
        case "files":
            let ext = title.split(separator: ".").count > 1 ? String(title.split(separator: ".").last ?? "").prefix(4).uppercased() : ""
            Group {
                if ext.isEmpty { Image(systemName: hit.app == "docs" ? "doc.text" : "doc") } else { Text(verbatim: ext).font(.caption2.weight(.semibold)) }
            }
            .foregroundStyle(Theme.accent)
            .frame(width: 36, height: 36).background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
        case "people", "mail":
            Text(initials(hit.app == "mail" ? (hit.meta?.from ?? title) : title)).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                .frame(width: 36, height: 36).background(Theme.accent.opacity(0.16), in: Circle())
        default:
            Image(systemName: hit.app == "calendar" ? "calendar" : "square.grid.2x2").foregroundStyle(Theme.text2)
                .frame(width: 36, height: 36).background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    /// The text with the words found marked (teal, as on the web).
    private func highlighted(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        for r in Highlight.ranges(in: text, words: words) {
            guard let lower = AttributedString.Index(r.lowerBound, within: out),
                  let upper = AttributedString.Index(r.upperBound, within: out) else { continue }
            out[lower..<upper].backgroundColor = Theme.teal.opacity(0.2)
            out[lower..<upper].foregroundColor = Theme.text
        }
        return out
    }
}
