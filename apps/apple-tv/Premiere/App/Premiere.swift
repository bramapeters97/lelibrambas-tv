import LeliBrambasCore
import SwiftUI
import AVKit

@main
struct PremiereApp: App {
    @UIApplicationDelegateAdaptor(DownloadsDelegate.self) private var downloadsDelegate
    @State private var session = FamilySession.launch()

    var body: some Scene {
        WindowGroup {
            Group {
                if let viewer = session.active {
                    Cinema()
                        .environment(viewer.catalogue)
                        .environment(viewer.catalogue.archive)
                        .environment(viewer.channels)
                        .id(viewer.profile.id)
                        .task { await viewer.catalogue.refresh() }
                } else {
                    Arrival(familyName: session.style.displayName, showsIntro: session.showsIntro) {
                        session.select($0)
                    }
                }
            }
            .environment(session)
            .environment(session.style)
            .environment(session.schedule)
            .environment(session.downloads)
            .preferredColorScheme(.dark)
            .tint(session.style.accent)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                session = session.afterUnlock()
            }
            .alert("On this device", isPresented: Binding(
                get: { session.error != nil },
                set: { if !$0 { session.error = nil } }
            )) {
                Button("OK") { session.error = nil }
            } message: { Text(session.error ?? "") }
        }
    }
}

struct Projection: Identifiable {
    let id = UUID()
    let item: MediaItem
    let url: URL
    let seconds: Double
}

@MainActor
@Observable
final class Projector {
    var presentation: Projection?

    weak var archive: Archive?

    func start(_ item: MediaItem, at seconds: Double) {
        guard let url = archive?.playbackURL(for: item) else { return }
        presentation = Projection(item: item, url: url, seconds: seconds)
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = .white
        picker.activeTintColor = .systemBlue
        picker.accessibilityLabel = "AirPlay"
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct Cinema: View {
    @State private var tab = 0
    @Environment(Catalogue.self) private var catalogue
    @Environment(Archive.self) private var archive
    @Environment(\.scenePhase) private var phase
    @State private var projector = Projector()
    @Environment(FamilySession.self) private var session
    @State private var settings = false
    @State private var switching = false

    var body: some View {
        @Bindable var projector = projector
        @Bindable var archive = archive
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: 0) {
                FilmStack { Home(settings: $settings, tune: { tab = 2 }) }
            }
            Tab("Collections", systemImage: "square.grid.2x2.fill", value: 1) {
                FilmStack { Collections() }
            }
            Tab("TV", systemImage: "tv.fill", value: 2) {
                FilmStack { ChannelTV() }
            }
            Tab("Library", systemImage: "rectangle.stack.fill", value: 3) {
                FilmStack { Library(settings: $settings) }
            }
            Tab("Search", systemImage: "magnifyingglass", value: 4, role: .search) {
                FilmStack { Search() }
            }
        }
        .environment(projector)
        .onAppear { projector.archive = archive }
        .onChange(of: session.downloads.offlineItems) { catalogue.synchronize() }
        .onChange(of: phase) { _, value in
            if value == .active { session.downloads.checkFiles(); catalogue.synchronize() }
        }
        .task(id: session.schedule.events) {
            catalogue.synchronize()
            while !Task.isCancelled {
                let date = session.schedule.now
                let deadlines = session.schedule.events.flatMap { [$0.start, $0.start.addingTimeInterval(60)] }
                guard let next = deadlines.filter({ $0 > date }).min() else { return }
                do { try await Task.sleep(for: .seconds(min(30, next.timeIntervalSince(date)))) }
                catch { return }
                catalogue.synchronize()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            catalogue.synchronize()
        }
        .onChange(of: archive.items) { _, films in
            guard let playing = projector.presentation else { return }
            if archive.playbackURL(for: playing.item) == nil {
                projector.presentation = nil
            }
        }
        .sheet(isPresented: $settings, onDismiss: {
            if switching { session.switchProfile() }
        }) {
            Preferences {
                switching = true
                settings = false
            }
                .shieldWhenInactive(archive.privacyScreen && phase != .active)
        }
        .fullScreenCover(item: $projector.presentation) { show in
            PlayerScreen(item: show.item, url: show.url, startAt: show.seconds,
                         useCellular: archive.useCellular, privacyScreen: archive.privacyScreen) {
                archive.record(show.item, seconds: $0, duration: $1, completed: $2)
            }
        }
        .alert("Local library", isPresented: Binding(
            get: { archive.storageError != nil && projector.presentation == nil && !settings },
            set: { if !$0 { archive.storageError = nil } }
        )) {
            Button("OK") { archive.storageError = nil }
        } message: { Text(archive.storageError ?? "") }
        .shieldWhenInactive(archive.privacyScreen && phase != .active)
    }
}

extension View {
    func shieldWhenInactive(_ enabled: Bool) -> some View {
        overlay {
            if enabled {
                Palette.ink.ignoresSafeArea().overlay { Wordmark() }
            }
        }
    }
}

struct FilmRoute: Hashable {
    let id: Int
    let origin: String
}

struct ShelfRoute: Hashable {
    let title: String
    let origin: String
    let ids: [Int]
}

struct FilmStack<Content: View>: View {
    @Environment(FamilyStyle.self) private var style
    @Namespace private var transition
    @Environment(Archive.self) private var archive
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .navigationDestination(for: ShelfRoute.self) { route in
                    let lookup = Dictionary(uniqueKeysWithValues: archive.items.map { ($0.id, $0) })
                    ScrollView {
                        FilmGrid(items: route.ids.compactMap { lookup[$0] }, origin: "all-\(route.origin)")
                            .padding(20)
                    }
                    .navigationTitle(route.title)
                    .background(style.theme.gradient.ignoresSafeArea())
                }
                .navigationDestination(for: FilmRoute.self) { route in
                    if let film = archive.items.first(where: { $0.id == route.id }) {
                        if reduced {
                            Details(item: film)
                        } else {
                            Details(item: film)
                                .navigationTransition(.zoom(sourceID: route, in: transition))
                        }
                    } else {
                        ContentUnavailableView("Film unavailable", systemImage: "film",
                                               description: Text("It’s no longer in this archive."))
                    }
                }
        }
        .environment(\.filmNamespace, transition)
    }
}

private struct FilmNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var filmNamespace: Namespace.ID? {
        get { self[FilmNamespaceKey.self] }
        set { self[FilmNamespaceKey.self] = newValue }
    }
}

struct FilmLink<Content: View>: View {
    @Environment(\.filmNamespace) private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduced
    let item: MediaItem
    let origin: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        let route = FilmRoute(id: item.id, origin: origin)
        NavigationLink(value: route) {
            if let namespace, !reduced {
                content().matchedTransitionSource(id: route, in: namespace)
            } else {
                content()
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("film-\(origin)-\(item.id)")
    }
}
