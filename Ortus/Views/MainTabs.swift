import OrtusKit
import SwiftUI

/// The tabs: Mail, Chat, Calls, Calendar, More (Drive and the other apps
/// are under More). The bar floats as glass over each tab's first screen
/// (content scrolls under it); a screen opened from there has the whole
/// height (a room's composer, a thread's reply). Each tab keeps its place
/// while another is shown; a tab is made the first time it is opened.
struct MainTabs: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var phase
    @State private var opened: Set<Int> = []

    var body: some View {
        VStack(spacing: 0) {
            if model.offline || model.waiting > 0 {
                Label(model.waiting > 0 ? "offline.waiting \(model.waiting)" : "offline.banner", systemImage: model.offline ? "wifi.slash" : "arrow.up.circle")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Theme.surface)
                    .accessibilityIdentifier("offline")
                    .onAppear {
                        let said = model.waiting > 0 ? String(localized: "offline.waiting \(model.waiting)") : String(localized: "offline.banner")
                        AccessibilityNotification.Announcement(said).post()
                    }
            }
            ZStack {
                ForEach(0..<5, id: \.self) { i in
                    if opened.contains(i) || model.tab == i {
                        tab(i)
                            .opacity(model.tab == i ? 1 : 0)
                            .allowsHitTesting(model.tab == i)
                            .accessibilityHidden(model.tab != i)
                    }
                }
            }
        }
        .background(Theme.background)
        .onChange(of: model.tab, initial: true) { _ = opened.insert(model.tab) }
        // Verifications by emoji, wherever one is in the app.
        .modifier(VerificationsOverlay())
        // The bell's number: on opening and whenever the app comes back.
        .task { await model.refreshUnread() }
        .onChange(of: phase) {
            if phase == .active { Task { await model.refreshUnread() } }
        }
        // A call answered on the lock screen opens here.
        .fullScreenCover(item: $model.answered, onDismiss: { Ringer.shared.endAll() }) { call in
            CallView(room: call.room, title: call.title)
        }
    }

    @ViewBuilder
    private func tab(_ i: Int) -> some View {
        switch i {
        case 0: InboxView()
        case 1: ChatsView()
        case 2: CallsView()
        case 3: CalendarView()
        default: MoreView()
        }
    }
}

/// One of the tabs, as the bar shows it.
struct TabItem {
    let id: String
    let label: LocalizedStringKey
    let symbol: String

    static let all = [
        TabItem(id: "mail", label: "app.mail", symbol: "envelope"),
        TabItem(id: "chat", label: "app.chat", symbol: "bubble.left"),
        TabItem(id: "calls", label: "app.calls", symbol: "video"),
        TabItem(id: "calendar", label: "app.calendar", symbol: "calendar"),
        TabItem(id: "more", label: "tab.more", symbol: "ellipsis"),
    ]
}

/// The floating glass tab bar (the board's): the open tab lit.
struct FloatingTabBar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<TabItem.all.count, id: \.self) { i in
                let item = TabItem.all[i]
                let on = model.tab == i
                Button {
                    model.tab = i
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.symbol)
                            .font(.title3.weight(.medium))
                            .frame(height: 24)
                            .accessibilityHidden(true)
                        Text(item.label)
                            .font(.caption2.weight(on ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(on ? Color(hex: 0xDFE5FF) : Theme.muted)
                    .background(on ? Theme.accent.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("tab-" + item.id)
            }
        }
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.glass))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Theme.glassEdge))
                .shadow(color: .black.opacity(0.5), radius: 20, y: 12)
        }
        // A very large text size still fits five tabs.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

extension View {
    /// The tab bar floating at the bottom of tab `tab`'s first screen,
    /// with what goes just above it (the Join banner); the screen's content
    /// scrolls under both. Only the open tab has it (the others stay made,
    /// out of sight, and must not offer a second bar).
    func withTabBar<Above: View>(_ tab: Int, @ViewBuilder above: () -> Above) -> some View {
        modifier(TabBarInset(tab: tab, above: above()))
    }

    func withTabBar(_ tab: Int) -> some View { withTabBar(tab) { EmptyView() } }
}

private struct TabBarInset<Above: View>: ViewModifier {
    @EnvironmentObject var model: AppModel
    let tab: Int
    let above: Above

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if model.tab == tab {
                VStack(spacing: 0) {
                    above
                    FloatingTabBar()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            }
        }
    }
}

/// What More opens.
enum MoreRoute: Hashable {
    case drive, forYou, notifications, admin
}

/// MobileMore: every app, and signing out. Drive is here (the tab bar
/// has Calls in its place).
struct MoreView: View {
    @EnvironmentObject var model: AppModel
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                if let me = model.me {
                    Section {
                        VStack(alignment: .leading) {
                            Text(me.name).font(.headline)
                            Text(me.email).font(.subheadline).foregroundStyle(Theme.muted)
                        }
                        .accessibilityIdentifier("me")
                    }
                }
                Section {
                    // Links by value only: a link that carries its screen,
                    // in a stack that also opens screens by value, rebuilds
                    // what is open whenever More is drawn again (the bell
                    // refreshes it), and a document from Drive reopened
                    // itself in a loop.
                    NavigationLink(value: MoreRoute.drive) { Label("app.drive", systemImage: "folder") }
                        .accessibilityIdentifier("drive")
                    // Tasks and approvals are switched off unless the installation turned them on.
                    if !model.appsOn.isDisjoint(with: ["tasks", "approvals"]) {
                        NavigationLink(value: MoreRoute.forYou) { Label("foryou.title", systemImage: "checkmark.seal") }.accessibilityIdentifier("foryou")
                    }
                    NavigationLink(value: MoreRoute.notifications) { Label("notify.title", systemImage: "bell") }
                    Button { searching = true } label: { Label("search.title", systemImage: "magnifyingglass") }
                        .foregroundStyle(Theme.text)
                        .accessibilityIdentifier("moreSearch")
                    if model.me?.role == "admin" || model.me?.role == "owner" {
                        NavigationLink(value: MoreRoute.admin) { Label("admin.title", systemImage: "shield") }.accessibilityIdentifier("admin")
                    }
                }
                Section {
                    Button("more.signOut", role: .destructive) { Task { await model.signOut() } }.accessibilityIdentifier("signOut")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("tab.more")
            .topBar()
            .withTabBar(4)
            .navigationDestination(for: MoreRoute.self) { route in
                switch route {
                case .drive: DriveRoot()
                case .forYou: ForYouView()
                case .notifications: NotificationsView()
                case .admin: AdminView()
                }
            }
            .navigationDestination(for: DriveItem.self) { DriveItemView(item: $0) }
            .fullScreenCover(isPresented: $searching) { SearchView().environmentObject(model) }
            .task { await model.loadAppsOn() }
        }
    }
}
