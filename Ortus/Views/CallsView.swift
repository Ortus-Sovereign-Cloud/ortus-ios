import OrtusKit
import SwiftUI

/// The Calls tab: the calls going on in one's rooms (join), then the
/// rooms to call in (an end-to-end room has no calls, as in the room).
/// Each opens the call screen.
struct CallsView: View {
    @EnvironmentObject var model: AppModel
    @State private var live: [LiveCall] = []
    @State private var rooms: Rooms?
    @State private var failure: String?
    @State private var calling: AnsweredCall?

    /// The rooms a call can be in, newest activity first as chat lists them.
    private var callable: [Room] {
        (rooms?.rooms ?? []).filter { $0.encrypted != true && $0.state != "invite" }
    }

    var body: some View {
        NavigationStack {
            List {
                ListStatus(failure: failure, isEmpty: rooms != nil && live.isEmpty && callable.isEmpty, empty: "calls.none") { await load() }
                if !live.isEmpty {
                    Section {
                        ForEach(live) { call in liveRow(call) }
                    } header: {
                        header("calls.live")
                    }
                }
                if !callable.isEmpty {
                    Section {
                        ForEach(callable) { room in roomRow(room) }
                    } header: {
                        header("calls.rooms")
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("app.calls")
            .topBar()
            .withTabBar(2)
            .refreshable { await load() }
            .task { await load() }
            .onChange(of: model.tab) {
                if model.tab == 2 { Task { await load() } }
            }
            .fullScreenCover(item: $calling, onDismiss: { Task { await load() } }) { call in
                CallView(room: call.room, title: call.title)
            }
        }
    }

    private func header(_ key: LocalizedStringKey) -> some View {
        Text(key).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted).textCase(.uppercase)
    }

    private func title(_ room: String, _ name: String?) -> String {
        if let r = rooms?.rooms.first(where: { $0.id == room }), let rooms { return rooms.title(r) }
        return (name?.isEmpty == false ? name : nil) ?? room
    }

    private func liveRow(_ call: LiveCall) -> some View {
        let name = title(call.room, call.name)
        let people = call.people?.count ?? 0
        return HStack(spacing: 12) {
            Image(systemName: "video.fill").font(.body).foregroundStyle(Theme.background)
                .frame(width: 40, height: 40).background(Theme.teal, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                HStack(spacing: 4) {
                    Text("people.count \(people)")
                    if let started = call.startDate {
                        Text(verbatim: "·")
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(CallClock.elapsed(Int(context.date.timeIntervalSince(started))))
                        }
                    }
                }
                .font(.footnote).foregroundStyle(Theme.muted)
                if let names = call.people?.map(\.name).filter({ !$0.isEmpty }), !names.isEmpty {
                    Text(names.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.text2).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button {
                calling = AnsweredCall(room: call.room, title: name)
            } label: {
                Text("join.button").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.background)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("join.call \(name)"))
            .accessibilityIdentifier("liveCall-" + call.room)
        }
        .padding(.vertical, 6)
        .listRowBackground(Theme.background)
    }

    private func roomRow(_ room: Room) -> some View {
        let name = rooms?.title(room) ?? room.name
        return Button {
            calling = AnsweredCall(room: room.id, title: name)
        } label: {
            HStack(spacing: 12) {
                Text(room.kind == "direct" ? initials(name) : "#")
                    .font(.footnote.bold()).foregroundStyle(room.kind == "direct" ? Theme.background : Theme.teal)
                    .frame(width: 40, height: 40)
                    .background(room.kind == "direct" ? Theme.accent.opacity(0.85) : Theme.teal.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(name).font(.body).foregroundStyle(Theme.text).lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "video").foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("calls.callIn \(name)"))
        .accessibilityIdentifier("callRoom-" + room.id)
        .listRowBackground(Theme.background)
    }

    private func load() async {
        guard let client = model.client else { return }
        do {
            try await quickly({ try await client.rooms() }) { rooms = $0 }
            failure = nil
        } catch {
            failure = model.listFailure(error, showing: rooms != nil)
        }
        // Calls going on (none said when the installation cannot be reached).
        if let now = try? await client.liveCalls() { live = now }
    }
}
