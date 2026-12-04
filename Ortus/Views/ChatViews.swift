import OrtusE2E
import OrtusKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// MobileChats: rooms newest first, all or only unread, partner rooms
/// marked External.
struct ChatsView: View {
    @EnvironmentObject var model: AppModel
    @State private var data: Rooms?
    @State private var onlyUnread = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        filter("chat.all", selected: !onlyUnread) { onlyUnread = false }
                        let n = data?.rooms.filter { ($0.unread ?? 0) > 0 }.count ?? 0
                        filter("chat.unread \(n)", selected: onlyUnread) { onlyUnread = true }
                    }
                    .listRowBackground(Color.clear)
                }
                ListStatus(failure: failure, isEmpty: data != nil && shown.isEmpty, empty: onlyUnread ? "chat.noUnread" : "chat.noRooms") { await load() }
                ForEach(shown) { room in
                    NavigationLink(value: room) {
                        HStack(spacing: 12) {
                            Text(room.kind == "direct" ? initials(data?.title(room) ?? "") : "#")
                                .font(.footnote.bold()).foregroundStyle(room.kind == "direct" ? Theme.background : Theme.text)
                                .frame(width: 40, height: 40)
                                .background(room.kind == "direct" ? Theme.accent.opacity(0.85) : Theme.surface2, in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(data?.title(room) ?? room.name).font(.body.bold()).foregroundStyle(Theme.text).lineLimit(1)
                                    if room.federated == true {
                                        Text("chat.external").font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                                            .foregroundStyle(Theme.orange).background(Theme.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                                    }
                                }
                                if let topic = room.topic, !topic.isEmpty {
                                    Text(topic).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1)
                                }
                            }
                            Spacer()
                            if let n = room.unread, n > 0 {
                                Text(n.formatted()).font(.caption.bold()).foregroundStyle(Theme.background)
                                    .padding(.horizontal, 7).padding(.vertical, 2).background(Theme.accent, in: Capsule())
                            }
                        }
                    }
                    .listRowBackground(Theme.background)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("app.chat")
            .topBar()
            .withTabBar(1)
            .navigationDestination(for: Room.self) { ChannelView(room: $0, title: data?.title($0) ?? $0.name) }
            .opensPlaces()
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private var shown: [Room] {
        (data?.rooms ?? []).filter { $0.state != "invite" || true }.filter { !onlyUnread || ($0.unread ?? 0) > 0 }
    }

    private func filter(_ label: LocalizedStringKey, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(selected ? Theme.background : Theme.text)
                .background(selected ? Theme.text : Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func load() async {
        guard let client = model.client else { return }
        do {
            try await quickly({ try await client.rooms() }) { data = $0; model.know(people: $0.people); if let me = $0.me { model.chatMe = me } }
            failure = nil
        } catch {
            failure = model.listFailure(error, showing: !(data?.rooms.isEmpty ?? true))
        }
    }
}


/// A room (its messages not in a thread).
struct ChannelView: View {
    let room: Room
    let title: String
    var body: some View { ChatRoomView(room: room, title: title, root: nil) }
}

/// A room, or one thread of it (`root`: the message it answers): plain
/// rooms as the server gives them; end-to-end rooms opened and sealed on
/// the phone (EndToEnd), a message that cannot be opened said so (never
/// its ciphertext), nothing sent in the clear. New messages are fetched
/// every few seconds while the screen is on and the app active. Without
/// the library or its keys, a sealed room says to use a computer.
struct ChatRoomView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    let room: Room
    let title: String
    let root: String?
    @State private var messages: Messages?
    @State private var texts: [String: Opened?] = [:]
    @State private var unavailable = false
    @State private var text = ""
    @State private var note: String?
    @State private var calling = false
    @State private var unverifiedDevices: [DeviceRef] = []
    @State private var showingUnverified = false
    @State private var recovering = false
    /// How many people are in the room (its members).
    @State private var people: Int?
    @State private var pickingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var pickingFile = false
    /// The file going up now, by name.
    @State private var uploading: String?

    private var sealed: Bool { room.encrypted == true }

    var body: some View {
        if unavailable {
            VStack(spacing: 12) {
                Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(Theme.muted).accessibilityHidden(true)
                Text("chat.locked").multilineTextAlignment(.center).foregroundStyle(Theme.muted)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(title)
            .accessibilityIdentifier("locked")
        } else {
            chat
        }
    }

    /// A thread: its root, then the replies; a room: the messages not in a thread.
    private var shown: [ChatMessage] {
        (messages?.messages ?? []).filter { m in
            m.deleted != true && (root == nil ? m.thread == nil : (m.id == root || m.thread == root))
        }
    }

    private var chat: some View {
        VStack(spacing: 0) {
            if sealed {
                Label("chat.sealed", systemImage: "lock.fill").font(.caption).foregroundStyle(Theme.muted).padding(.top, 8)
                if !unverifiedDevices.isEmpty {
                    // Tapped: the devices, each to verify.
                    Button { showingUnverified = true } label: {
                        Text("⚠ \(String(localized: "chat.unverified \(unverifiedDevices.count)"))").font(.caption).foregroundStyle(Theme.orange)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("chat.unverifiedHint"))
                    .accessibilityIdentifier("unverified")
                }
            }
            ScrollViewReader { scroller in
                ScrollView {
                    let all = shown
                    let starts = ChatDays.starts(all.map(\.date))
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(all.enumerated()), id: \.element.id) { pair in
                            if starts.contains(pair.offset) { DayDivider(date: pair.element.date) }
                            row(pair.element).id(pair.element.id)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 16)
                }
                .onChange(of: shown.count) {
                    if let last = shown.last { scroller.scrollTo(last.id, anchor: .bottom) }
                }
            }
            if let note {
                Text(note).font(.footnote).foregroundStyle(Theme.muted).padding(.horizontal, 12).accessibilityIdentifier("chatNote")
            }
            if let uploading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("chat.uploading \(uploading)").font(.footnote).foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 12).padding(.top, 6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("uploading")
            }
            composer
        }
        .background(Theme.background)
        .navigationTitle(root == nil ? title : String(localized: "chat.thread"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The room's name with a lock when it is end-to-end, and how many are in it.
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    HStack(spacing: 5) {
                        Text(root == nil ? title : String(localized: "chat.thread")).font(.headline).foregroundStyle(Theme.text).lineLimit(1)
                        if sealed {
                            Image(systemName: "lock.fill").font(.caption).foregroundStyle(Theme.teal)
                                .accessibilityLabel(Text("chat.e2e"))
                                .accessibilityIdentifier("e2eLock")
                        }
                    }
                    if root == nil, let people {
                        Text("people.count \(people)").font(.caption).foregroundStyle(Theme.muted).accessibilityIdentifier("roomPeople")
                    }
                }
            }
            // A room's call (channels and private rooms; an end-to-end room has none).
            if root == nil && !sealed {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { calling = true } label: { Image(systemName: "video") }
                        .accessibilityLabel(Text("call.start"))
                        .accessibilityIdentifier("call")
                }
            }
            if root == nil && sealed {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("chat.recovery") { recovering = true }.accessibilityIdentifier("recoveryOpen")
                }
            }
        }
        .sheet(isPresented: $recovering) { RecoverySheet() }
        .sheet(isPresented: $showingUnverified) { UnverifiedSheet(devices: unverifiedDevices, messages: messages) }
        // Who is not vouched for: on opening, and after a verification or recovery.
        .task(id: model.trustChanged) {
            guard sealed, let me = await me(), let e2e = model.endToEnd() else { return }
            unverifiedDevices = (try? await e2e.unverified(me: me, room: room.id)) ?? []
        }
        .task {
            if let detail = try? await model.client?.room(room.id) { people = detail.people }
        }
        .fullScreenCover(isPresented: $calling) { CallView(room: room.id, title: title) }
        .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) {
            if let photo { Task { await send(photo: photo) } }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.item]) { result in
            if case let .success(url) = result { Task { await send(file: url) } }
        }
        .task(id: root) {
            // While on screen: now, then every few seconds when the app is in front.
            while !Task.isCancelled {
                if scenePhase == .active { await load() }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    /// Attach (not in an end-to-end room: a file goes as a link, in the
    /// clear), the words, Send.
    private var composer: some View {
        HStack(spacing: 8) {
            if !sealed {
                Menu {
                    Button { pickingPhoto = true } label: { Label("chat.attachPhoto", systemImage: "photo") }
                    Button { pickingFile = true } label: { Label("chat.attachFile", systemImage: "doc") }
                } label: {
                    Image(systemName: "plus").font(.headline).foregroundStyle(Theme.text2)
                        .frame(width: 44, height: 44)
                        .background(Theme.surface2, in: Circle())
                }
                .disabled(uploading != nil)
                .accessibilityLabel(Text("chat.attach"))
                .accessibilityIdentifier("attach")
            }
            TextField(root == nil ? String(localized: "chat.message \(title)") : String(localized: "chat.replyInThread"), text: $text, axis: .vertical)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(Color(hex: 0x0E1016), in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.line))
                .accessibilityIdentifier("message")
            Button {
                Task { await send() }
            } label: {
                Image(systemName: "arrow.up").font(.headline).frame(width: 44, height: 44)
                    .background(Theme.accent, in: Circle()).foregroundStyle(Theme.background)
            }
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel(Text("thread.send"))
            .accessibilityIdentifier("sendChat")
        }
        .padding(.horizontal, 10).padding(.vertical, 10)
        .background(Color(hex: 0x141620).opacity(0.85))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
    }

    /// One message: others' on the leading side with their name and time,
    /// one's own as a bubble on the trailing side.
    @ViewBuilder
    private func row(_ m: ChatMessage) -> some View {
        let name = messages?.people[m.sender]?.name ?? m.sender
        let mine = model.chatMe != nil && m.sender == model.chatMe
        let time = m.date.formatted(date: .omitted, time: .shortened)
        if mine {
            VStack(alignment: .trailing, spacing: 4) {
                content(m, mine: true)
                Text(time).font(.caption).foregroundStyle(Theme.muted)
                threadLink(m)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 48)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("chat.you"))
            .accessibilityIdentifier("own")
        } else {
            HStack(alignment: .bottom, spacing: 8) {
                Text(initials(name)).font(.caption.bold()).foregroundStyle(Theme.accent)
                    .frame(width: 32, height: 32).background(Theme.accent.opacity(0.18), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(name) · \(time)").font(.caption).foregroundStyle(Theme.muted)
                    content(m, mine: false)
                    threadLink(m)
                }
                Spacer(minLength: 40)
            }
        }
    }

    /// The words (or that they cannot be opened), and the file it carries.
    @ViewBuilder
    private func content(_ m: ChatMessage, mine: Bool) -> some View {
        let shownText: String? = sealed ? (texts[m.id] ?? nil)?.text : m.shownText
        if let shownText {
            if !shownText.isEmpty {
                Text(shownText).font(.body).foregroundStyle(Theme.text)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(mine ? Theme.ownBubble : Theme.bubble, in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: mine ? 16 : 4, bottomTrailingRadius: mine ? 4 : 16, topTrailingRadius: 16))
                    .accessibilityIdentifier("opened")
            }
        } else {
            Text("chat.cannotOpen").font(.subheadline).foregroundStyle(Theme.muted).accessibilityIdentifier("cannotOpen")
        }
        // Its room key came from the backup, not from the sender.
        if sealed, (texts[m.id] ?? nil)?.fromBackup == true {
            Text("chat.fromBackup").font(.caption).foregroundStyle(Theme.muted).accessibilityIdentifier("fromBackup")
        }
        if !sealed, let file = m.file {
            FileInMessage(file: file)
        }
    }

    @ViewBuilder
    private func threadLink(_ m: ChatMessage) -> some View {
        if root == nil {
            let n = m.replies ?? 0
            // By value: the room is drawn again with every message, and a
            // link that carries its screen would reopen the thread each time.
            NavigationLink(value: RoomThread(room: room, title: title, root: m.id)) {
                Text(n > 0 ? String(localized: "chat.replies \(n)") : String(localized: "chat.replyInThread")).font(.footnote)
            }
            .accessibilityIdentifier("thread-\(m.id)")
        }
    }

    private func me() async -> String? {
        if let me = model.chatMe { return me }
        let me = try? await model.client?.rooms().me
        model.chatMe = me
        return me
    }

    private func load() async {
        guard let client = model.client else { return }
        let id = room.id
        let thread = root
        if !sealed {
            if model.chatMe == nil { _ = await me() }
            try? await quickly({ try await client.messages(in: id, thread: thread) }) { messages = $0 }
            return
        }
        guard let e2e = model.endToEnd() else { return }
        guard let me = await me() else { unavailable = true; return }
        do {
            let got = try await client.messages(in: id, thread: thread)
            texts = try await e2e.read(me: me, room: id, messages: got.messages)
            messages = got
            model.know(people: got.people)
        } catch where EndToEnd.unavailable(error) {
            unavailable = true
        } catch {
            if messages == nil { note = model.say(error) }
        }
    }

    private func send() async {
        let said = text
        text = ""
        note = nil
        do {
            if sealed {
                guard let e2e = model.endToEnd(), let me = await me() else { text = said; return }
                _ = try await e2e.send(me: me, room: room.id, text: said, thread: root)
            } else {
                guard let client = model.client else { text = said; return }
                try await client.say(said, in: room.id, thread: root)
            }
        } catch let e as APIError where e.code == "queued" {
            note = String(localized: "offline.queued")
        } catch {
            // Not sent (in a sealed room, never in the clear): the words come back.
            text = said
            note = model.say(error)
        }
        await load()
    }

    /// A photo from the library: as a JPEG into Chat files, then into the room.
    private func send(photo item: PhotosPickerItem) async {
        defer { photo = nil }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) ?? data
        await upload(name: "IMG-\(Int(Date().timeIntervalSince1970)).jpg", mime: "image/jpeg", data: jpeg)
    }

    /// A file from Files: into Chat files, then into the room.
    private func send(file url: URL) async {
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            note = String(localized: "chat.uploadFailed \(url.lastPathComponent) \(String(localized: "error.generic"))")
            return
        }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        await upload(name: url.lastPathComponent, mime: mime, data: data)
    }

    /// Up into the person's Drive ("Chat files"), then the file's message
    /// into the room, as the web does. Never in an end-to-end room.
    private func upload(name: String, mime: String, data: Data) async {
        guard let client = model.client, !sealed else { return }
        uploading = name
        note = nil
        do {
            let folder = try await client.topFolder([String(localized: "chat.filesFolder"), "Chat files"])
            let id = try await client.upload(name: name, mime: mime, data: data, into: folder)
            try await client.sayFile(id, in: room.id, thread: root)
        } catch {
            note = String(localized: "chat.uploadFailed \(name) \(model.say(error))")
        }
        uploading = nil
        await load()
    }
}

/// "Today", "Yesterday" or the date, where a day starts among messages.
private struct DayDivider: View {
    let date: Date

    var body: some View {
        Text(label).font(.caption).foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("dayDivider")
    }

    private var label: String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return String(localized: "chat.today") }
        if cal.isDateInYesterday(date) { return String(localized: "chat.yesterday") }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// A Drive file in a message: a picture as its thumbnail with its name
/// and size, anything else as a row with its kind, name and size. Opens
/// the file.
private struct FileInMessage: View {
    @EnvironmentObject var model: AppModel
    let file: ChatFile
    @State private var image: UIImage?
    @State private var size: Int64?

    private var caption: String {
        guard let size else { return file.name }
        return file.name + " · " + ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var body: some View {
        let picture = file.isImage && image != nil
        NavigationLink(value: Place.file(file.id)) {
            if file.isImage, let image {
                VStack(alignment: .leading, spacing: 0) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 240, height: 150).clipped()
                    Text(caption).font(.caption).foregroundStyle(Theme.text2).lineLimit(1).padding(8)
                }
                .frame(width: 240, alignment: .leading)
                .background(Color(hex: 0x1B2236))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0x263150)))
            } else {
                HStack(spacing: 10) {
                    Group {
                        if file.badge.isEmpty {
                            Image(systemName: "doc")
                        } else {
                            Text(verbatim: file.badge).font(.caption2.weight(.semibold))
                        }
                    }
                    .foregroundStyle(Theme.accent)
                    .frame(width: 36, height: 36)
                    .background(Color(hex: 0x1B2236), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.name).font(.subheadline).foregroundStyle(Theme.text).lineLimit(1)
                        if let size {
                            Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                }
                .padding(10)
                .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(picture ? Text("chat.picture \(caption)") : Text(caption))
        .accessibilityIdentifier(picture ? "fileImage" : "fileRow")
        .task(id: file.id) { await load() }
    }

    private func load() async {
        guard let client = model.client else { return }
        if let item = try? await client.item(file.id) { size = item.size }
        if file.isImage, let data = try? await client.thumbnail(file.id) { image = UIImage(data: data) }
    }
}

/// A thread in a room, opened from its message (see `opensPlaces`).
struct RoomThread: Hashable {
    let room: Room
    let title: String
    let root: String
}
