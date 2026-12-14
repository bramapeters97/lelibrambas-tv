import LeliBrambasCore
import SwiftUI

struct StudioUploadAction: ButtonStyle {
    var compact = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        let strong = contrast == .increased
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: compact ? 22 : 16, style: .continuous)
        let champagne = Color(red: 1, green: 0.9, blue: 0.68)
        let warmth = Color(red: 0.95, green: 0.73, blue: 0.34)
        return configuration.label
            .font(compact ? .system(size: 18, weight: .semibold) : .headline)
            .foregroundStyle(strong ? .white : champagne)
            .multilineTextAlignment(.center)
            .padding(.horizontal, compact ? 0 : 16)
            .padding(.vertical, compact ? 0 : 11)
            .frame(minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: compact ? 44 : 50)
            .background {
                if opaque || strong {
                    shape.fill(Color(red: 0.18, green: 0.145, blue: 0.095))
                } else if #available(iOS 26, *) {
                    Color.clear.glassEffect(.regular.tint(warmth.opacity(0.16)), in: shape)
                } else {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(warmth.opacity(0.12)))
                }
                shape.fill(warmth.opacity(pressed ? 0.16 : 0))
            }
            .overlay {
                shape.strokeBorder(LinearGradient(stops: [
                    .init(color: champagne.opacity(0.80), location: 0),
                    .init(color: champagne.opacity(0.35), location: 0.22),
                    .init(color: warmth.opacity(0.22), location: 0.68),
                    .init(color: champagne.opacity(0.48), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: strong ? 1.5 : 0.75)
            }
            .contentShape(shape)
            .scaleEffect(pressed && !reduced ? 0.985 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.12), value: pressed)
    }
}

struct StudioAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(Color.black)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 15).padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(LinearGradient(colors: [Color(red: 1, green: 0.88, blue: 0.61),
                                                 Color(red: 0.92, green: 0.69, blue: 0.34)],
                                       startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 15))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.42)
            .scaleEffect(configuration.isPressed && !reduced ? 0.98 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
    }
}

struct StudioPage<Content: View>: View {
    @Environment(FamilySession.self) private var session
    @Environment(FamilyStyle.self) private var style
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            if session.isAdmin {
                content()
            } else {
                ContentUnavailableView("Admin only", systemImage: "lock")
            }
        }
        .background {
            style.theme.gradient.overlay(.black.opacity(0.37)).ignoresSafeArea()
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .tint(Palette.gold)
    }
}

struct StudioScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20, content: content)
                .padding(.horizontal, 18).padding(.vertical, 14)
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

extension View {
    func studioField() -> some View {
        self.padding(.horizontal, 13).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }

    func studioFooter<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        safeAreaInset(edge: .bottom) {
            content()
                .frame(maxWidth: 584)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(.regularMaterial)
        }
    }
}

enum StudioSheet: Identifiable, Hashable {
    case edit(MediaItem), upload, sample, schedule(MediaItem), reschedule(FamilyEvent)
    var id: Self { self }
}

struct StudioPanel: View {
    let action: StudioSheet
    var returnToArchive: () -> Void = {}
    @Environment(Archive.self) private var archive
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            StudioPage {
                switch action {
                case let .edit(film): AdminEditor(item: film)
                case .upload: AdminUpload()
                case .sample: AdminSample(returnToArchive: returnToArchive)
                case let .schedule(film): AdminUpload(selected: film)
                case let .reschedule(event): AdminReschedule(event: event)
                }
            }
        }
        .presentationDetents([.large])
        .shieldWhenInactive(archive.privacyScreen && phase != .active)
    }
}

struct AdminOverview: View {
    @Environment(FamilySession.self) private var session
    @Environment(FamilyStyle.self) private var style
    @Environment(Archive.self) private var archive
    @Environment(Downloads.self) private var downloads
    @Environment(PremiereSchedule.self) private var schedule
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @State private var action: StudioSheet?
    @State private var returnHome = false
    @State private var clearing = false

    private var greeting: String {
        let name = session.current?.name ?? style.displayName
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return String(localized: "Good morning, \(name)")
        case 12..<18: return String(localized: "Good afternoon, \(name)")
        default: return String(localized: "Good evening, \(name)")
        }
    }

    var body: some View {
        StudioPage {
            StudioScroll {
                VStack(alignment: .leading, spacing: 6) {
                    Text(greeting)
                        .font(style.typeface.font(.title).bold()).tracking(-0.7)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Manage your family cinema on this device.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Button("Upload video", systemImage: "plus") { action = .upload }
                    .buttonStyle(StudioUploadAction()).accessibilityIdentifier("admin-upload")
                counts
                banner
                premiereList
                recent
                Divider()
                tasks
                storage
                NavigationLink {
                    FamilyRoles()
                } label: {
                    row("Family roles", icon: "person.2")
                }
                .buttonStyle(.plain).accessibilityIdentifier("admin-roles")
                Button("View archive", systemImage: "play.rectangle") { dismiss() }
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("admin-return")
            }
            .sheet(item: $action, onDismiss: {
                if returnHome { dismiss() }
            }) { choice in
                StudioPanel(action: choice) { returnHome = true }
            }
        }
        .navigationTitle("Admin")
        .confirmationDialog("Clear all local demos?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear demos", role: .destructive) {
                guard session.isAdmin else { return }
                schedule.clear()
                if let issue = schedule.error { session.error = issue }
            }
        } message: {
            Text("This removes scheduled and released demos on this device. The original films stay in your archive.")
        }
    }

    private var counts: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                                             : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            count(archive.items.count, "Videos", icon: "play.rectangle")
            count(archive.sections.count, "Collections", icon: "square.grid.2x2")
            count(session.profiles.count, "Profiles", icon: "person.2")
        }
    }

    private func count(_ value: Int, _ title: LocalizedStringKey, icon: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(Palette.gold).font(.subheadline)
                Text(value, format: .number).font(.title3.bold())
            }
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var banner: some View {
        NavigationLink {
            FamilyAppearance()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "paintpalette").font(.title2).foregroundStyle(Palette.gold)
                Text("Make it yours").font(style.typeface.font(.title2).bold())
                Label("Customise", systemImage: "arrow.right")
                    .font(.subheadline.bold()).foregroundStyle(Palette.gold)
            }
            .multilineTextAlignment(.leading)
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 138, alignment: .leading)
            .background {
                GeometryReader { proxy in
                    Image(StudioScene.cinema.rawValue).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .overlay(LinearGradient(colors: [.black.opacity(0.94), .black.opacity(0.58), .clear],
                                                startPoint: .leading, endPoint: .trailing))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain).accessibilityIdentifier("admin-appearance")
    }

    private var premiereList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { action = .sample } label: {
                row("30-second premiere", icon: "timer")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("admin-shortcut")

            if !schedule.events.isEmpty {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ForEach(schedule.events.filter { $0.start > context.date }.sorted { $0.start < $1.start }) { event in
                        Button { action = .reschedule(event) } label: {
                            HStack {
                                Image(event.artwork).resizable().scaledToFill().frame(width: 70, height: 45)
                                    .clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(event.title).font(.subheadline.bold())
                                    Text(event.start, format: .dateTime.day().month().hour().minute().timeZone())
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "calendar").foregroundStyle(Palette.gold)
                            }
                            .multilineTextAlignment(.leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Manage premiere, \(event.title), \(event.start.formatted())")
                        .accessibilityIdentifier("admin-reschedule-\(event.id)")
                    }
                }
                Button("Clear local demos (\(schedule.events.count))", role: .destructive) { clearing = true }
                    .font(.subheadline).frame(minHeight: 44)
                    .accessibilityIdentifier("admin-clear")
            }
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                AdminLibrary()
            } label: {
                row("Video library", icon: "film.stack")
            }
            .buttonStyle(.plain).accessibilityIdentifier("admin-library")
            if !archive.recent.isEmpty {
                Text("Recently added").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                ForEach(archive.recent.prefix(3)) { film in
                    Button { action = .edit(film) } label: {
                        AdminFilm(film: film)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("admin-recent-\(film.id)")
                }
            }
        }
    }

    private var tasks: some View {
        let missing = archive.items.filter(StudioFilter.missingArt).count
        let upcoming = archive.items.filter { $0.priority == -1 }.count
        let unavailable = archive.items.filter { StudioStatus($0) == .unavailable }.count
        return VStack(alignment: .leading, spacing: 5) {
            Text("Tasks").font(style.typeface.font(.title3).bold())
            if missing + upcoming + unavailable == 0 {
                Label("No outstanding tasks", systemImage: "checkmark.circle")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 4)
            }
            if missing > 0 {
                NavigationLink { AdminLibrary(initial: StudioFilter(missingCover: true)) } label: {
                    row("Missing covers · \(missing)", icon: "photo")
                }
            }
            if upcoming > 0 {
                NavigationLink { AdminLibrary(initial: StudioFilter(status: .upcoming)) } label: {
                    row("Coming soon · \(upcoming)", icon: "clock")
                }
            }
            if unavailable > 0 {
                NavigationLink { AdminLibrary(initial: StudioFilter(status: .unavailable)) } label: {
                    row("Unavailable · \(unavailable)", icon: "play.slash")
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Storage").font(style.typeface.font(.title3).bold())
            Text("Downloads for this profile").font(.subheadline).foregroundStyle(.secondary)
            Text("\(downloads.offlineItems.count) saved · \(downloads.storedBytes.formatted(.byteCount(style: .file)))")
                .font(.headline).foregroundStyle(Palette.gold)
        }
    }

    private func row(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Palette.gold).frame(width: 23)
            Text(title).font(style.typeface.font(.headline)).multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
    }
}
