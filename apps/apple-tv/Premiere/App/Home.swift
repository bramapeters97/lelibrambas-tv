import LeliBrambasCore
import SwiftUI

struct Home: View {
    @Environment(FamilyStyle.self) private var style
    @Environment(FamilySession.self) private var session
    @Environment(Catalogue.self) private var catalogue
    @Environment(Archive.self) private var archive
    @Binding var settings: Bool
    var tune: () -> Void
    @State private var category: String?
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.dynamicTypeSize) private var size

    private var filter: String? { archive.sections.first { $0.title == category }?.title }

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            let featureHeight = vertical == .compact ? max(260, height * 0.72)
                : max(266, height * (style.options.compact ? 0.36 : 0.56))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 19) {
                    VStack(spacing: 10) {
                        masthead
                        if !archive.items.isEmpty { filters }
                    }
                    if archive.items.isEmpty {
                        ArchiveStatus().frame(minHeight: geo.size.height * 0.65)
                    } else {
                        if let event = catalogue.spotlight {
                            PremiereHero(event: event, height: max(featureHeight, 420))
                        } else if let film = style.options.featured(in: archive, category: filter) {
                            Hero(item: film, height: featureHeight)
                        }
                        if case let .failed(message) = catalogue.phase {
                            VStack(alignment: .leading, spacing: 9) {
                                Text("Couldn’t refresh").font(style.typeface.font(.headline))
                                Text(message).font(style.typeface.font(.subheadline)).foregroundStyle(.secondary)
                                Retry()
                            }.padding(.horizontal, 20)
                        }
                        reminders
                        ForEach(style.options.shelves(archive.sections), id: \.self) { key in
                            if !style.options.hidden.contains(key) { row(key) }
                        }
                    }
                }
                .padding(.bottom, 30)
            }
            .refreshable { await catalogue.refresh() }
        }
        .background {
            ZStack {
                style.theme.gradient
                LinearGradient(colors: [.black.opacity(0.17), .black.opacity(0.47), .black.opacity(0.8)],
                               startPoint: .top, endPoint: .bottom)
            }.ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: CollectionRoute.self) { target in
            if let collection = archive.sections.first(where: { $0.title == target.title }) {
                ScrollView { FilmGrid(items: collection.items, origin: "home-collection").padding(20) }
                    .navigationTitle(collection.coverTitle).background(style.theme.gradient.ignoresSafeArea())
            } else { ArchiveStatus() }
        }
    }

    private var masthead: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            HStack(spacing: 7) {
                GoldMark(symbol: style.options.logo).frame(width: 32, height: 32).accessibilityHidden(true)
                Text("Home").font(style.typeface.font(.title).weight(.heavy)).minimumScaleFactor(0.78)
                    .accessibilityAddTraits(.isHeader)
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                if session.isAdmin {
                    NavigationLink {
                        if session.isAdmin { AdminOverview() }
                        else { ContentUnavailableView("Admin only", systemImage: "lock") }
                    } label: { Image(systemName: "checkmark.shield").frame(width: 44, height: 44) }
                    .accessibilityLabel("Admin").accessibilityIdentifier("admin-open")
                }
                NavigationLink { DownloadsView() } label: {
                    Image(systemName: "arrow.down.circle").frame(width: 44, height: 44)
                }.accessibilityLabel("Downloads").accessibilityIdentifier("home-downloads")
                Button { settings = true } label: {
                    Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Settings").accessibilityIdentifier("settings")
                AirPlayButton().frame(width: 44, height: 44)
            }.font(.system(size: 21, weight: .medium)).buttonStyle(.plain)
        }
        .padding(.leading, 17).padding(.trailing, 9).padding(.top, 4)
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("All", nil)
                ForEach(archive.sections, id: \.title) { section in chip(section.coverTitle, section.title) }
            }
        }
        .contentMargins(.horizontal, 18, for: .scrollContent).scrollIndicators(.hidden)
    }

    private func chip(_ label: String, _ key: String?) -> some View {
        let active = key == filter
        return Button { category = key } label: {
            Text(label).font(style.typeface.font(.subheadline).weight(.semibold))
                .foregroundStyle(active ? .black : .white).padding(.horizontal, 17).padding(.vertical, 8)
                .frame(minWidth: 48, minHeight: 40)
                .background(active ? style.accent : .white.opacity(0.11), in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: active)
    }

    private func matching(_ films: [MediaItem]) -> [MediaItem] {
        let selected = filter
        return films.filter { selected == nil || $0.category == selected }
    }

    @ViewBuilder private var reminders: some View {
        if let viewer = session.current {
            let ids = Set(session.schedule.events.filter { $0.reminders.contains(viewer.id) }.map(\.id))
            Shelf(title: "Watch later", items: matching(archive.items.filter { ids.contains($0.id) }), origin: "later")
        }
    }

    @ViewBuilder private func row(_ key: String) -> some View {
        switch key {
        case "Continue Watching":
            Shelf(title: key, items: matching(archive.continuing), origin: "continue")
        case "Recently Added":
            Shelf(title: key, items: Array(matching(archive.recent).prefix(15)), origin: "recent")
        case "Collections":
            if filter == nil {
                VStack(alignment: .leading, spacing: 11) {
                    Text("Collections").font(style.typeface.font(.title2).bold()).padding(.horizontal, 19)
                        .accessibilityAddTraits(.isHeader)
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 12) {
                            ForEach(Array(archive.sections.enumerated()), id: \.element.title) { i, section in
                                NavigationLink(value: CollectionRoute(title: section.title)) {
                                    CollectionCover(section: section, index: i)
                                        .containerRelativeFrame(.horizontal) { width, _ in min(360, width * 0.75) }
                                }.buttonStyle(.plain)
                            }
                        }.scrollTargetLayout()
                    }.scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned)
                        .contentMargins(.horizontal, 19, for: .scrollContent)
                }
            }
        case "My Favourites":
            Shelf(title: key, items: matching(archive.favourites), origin: "home-favourites")
        case "Featured":
            Shelf(title: key, items: matching(archive.featured), origin: "featured")
        case "For You":
            Shelf(title: key, items: Array(matching(archive.recommendations).prefix(12)), origin: "personal")
        case "On TV":
            if filter == nil { OnTVShelf(open: tune) }
        default:
            if let section = archive.sections.first(where: { "category:" + $0.title == key }) {
                Shelf(title: section.coverTitle, items: matching(section.items), origin: "category-" + section.id)
            }
        }
    }
}

struct Retry: View {
    @Environment(Catalogue.self) private var catalogue
    var body: some View {
        Button(catalogue.phase == .empty ? "Refresh" : "Try Again") { Task { await catalogue.refresh() } }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(.black)
            .controlSize(.large)
            .disabled(catalogue.refreshing)
            .accessibilityIdentifier("retry-catalogue")
    }
}

struct ArchiveStatus: View {
    @Environment(Catalogue.self) private var catalogue
    var body: some View {
        switch catalogue.phase {
        case .loading:
            VStack(spacing: 28) {
                Wordmark()
                ProgressView().accessibilityLabel("Loading your archive")
                    .accessibilityIdentifier("catalogue-loading")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty, .ready:
            ContentUnavailableView {
                Label("No films yet", systemImage: "film")
            } description: {
                Text("Films will appear here when they’re added to the archive.")
            } actions: { Retry() }
        case .failed(let reason):
            ContentUnavailableView {
                Label("Can’t open the archive", systemImage: "film.stack")
            } description: {
                Text(reason)
            } actions: { Retry() }
        }
    }
}

private var fade: LinearGradient {
    LinearGradient(colors: [.white, .clear], startPoint: UnitPoint(x: 0.5, y: 0.76), endPoint: .bottom)
}

struct FeatureBrand: View {
    let name: String
    let options: HomeOptions
    let font: FamilyTypeface
    let accent: Color
    var lower: Bool
    var body: some View {
        VStack(spacing: 4) {
            if options.mark.lower == lower {
                HStack(spacing: 7) {
                    GoldMark(symbol: options.logo).frame(width: 19, height: 19).accessibilityHidden(true)
                    Text(name).font(font.font(size: 13, relativeTo: .subheadline).weight(.bold))
                        .tracking(name.count > 22 ? 0.4 : 2.3).foregroundStyle(accent)
                        .multilineTextAlignment(options.mark.edge.text)
                        .accessibilityIdentifier("family-wordmark")
                }
                .frame(maxWidth: .infinity, alignment: options.mark.edge.alignment)
            }
            if options.showTagline, options.subtitle.lower == lower {
                Text(options.tagline).font(font.font(.caption).weight(.medium))
                    .multilineTextAlignment(options.subtitle.edge.text)
                    .frame(maxWidth: .infinity, alignment: options.subtitle.edge.alignment)
            }
        }
        .shadow(color: .black, radius: 5)
    }
}

struct Hero: View {
    @Environment(FamilyStyle.self) private var style
    let item: MediaItem
    let height: CGFloat

    var body: some View {
        let options = style.options
        VStack(spacing: 0) {
            FeatureBrand(name: style.displayName, options: options, font: style.typeface, accent: style.accent, lower: false)
                .padding(.horizontal, 18).padding(.top, 20)
            FilmLink(item: item, origin: "info") {
                VStack(spacing: 8) {
                    Spacer(minLength: 40)
                    FeatureBrand(name: style.displayName, options: options, font: style.typeface, accent: style.accent, lower: true)
                    Text(item.title)
                        .font(style.typeface.font(size: options.compact ? 34 : 43, relativeTo: .largeTitle).weight(.heavy))
                        .tracking(-1.05).lineSpacing(-2)
                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
                        .shadow(color: .black.opacity(0.6), radius: 5, y: 2)
                        .accessibilityAddTraits(.isHeader)
                    Text(item.details).font(style.typeface.font(.subheadline).weight(.medium))
                        .multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.91))
                }
                .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 17)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }.accessibilityHint("Show details")
            Actions(item: item).padding(.horizontal, 14).padding(.bottom, 16)
        }
        .frame(minHeight: height)
        .background {
            Artwork(item: item, header: options.photo ? style.headerImage : nil,
                    focal: UnitPoint(x: options.x, y: options.y), useBackdrop: true)
            LinearGradient(stops: [
                .init(color: .black.opacity(0.66), location: 0), .init(color: .clear, location: 0.27),
                .init(color: .clear, location: 0.40), .init(color: .black.opacity(0.74), location: 0.78),
                .init(color: .black.opacity(0.91), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
        .clipShape(.rect(cornerRadius: 19, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.17)) }
        .padding(.horizontal, 18)
    }
}

struct Details: View {
    @Environment(FamilyStyle.self) private var style
    let item: MediaItem
    @Environment(Archive.self) private var archive
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.dynamicTypeSize) private var type

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.title)
                .font(style.typeface.font(.largeTitle).bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("details-title")
            Text(item.details).font(style.typeface.font(.subheadline).weight(.semibold))
                .foregroundStyle(style.accent)
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 15) {
            if archive.playbackURL(for: item) != nil, archive.resume(item) > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    if archive.fraction(item) > 0 {
                        ProgressView(value: archive.fraction(item))
                            .accessibilityLabel("Playback progress")
                    }
                    Text("Watched up to \(item.timestamp(archive.resume(item)))")
                        .font(style.typeface.font(.footnote)).foregroundStyle(.white.opacity(0.73))
                }
            }
            Actions(item: item, detail: true)
            DownloadButton(item: item)
            if !item.description.isEmpty {
                Text(item.description).font(style.typeface.font(.body)).foregroundStyle(.white.opacity(0.84))
                    .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    var body: some View {
        GeometryReader { available in
            content(width: available.size.width)
        }
        .background(style.theme.gradient.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
    }

    // Measure against the stable outer bounds. Avoid a dependency on the
    // scroll view's own changing content insets while the device rotates.
    private func content(width: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if vertical == .compact && !type.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 24) {
                        Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                            .overlay { Artwork(item: item) }
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .frame(width: min(width * 0.4, 360))
                        VStack(alignment: .leading, spacing: 16) {
                            header
                            actions
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Color.clear.aspectRatio(vertical == .compact ? 5.2 : 1.8, contentMode: .fit)
                        header
                    }
                    .padding(.horizontal, 20)
                    .background {
                        Artwork(item: item, cinematic: true).padding(.top, -128).mask(alignment: .bottom) { fade.padding(.top, -130) }
                    }
                    actions.padding(.horizontal, 20)
                }
                let others = archive.related(to: item)
                if !others.isEmpty {
                    Shelf(title: "More in \(item.category.capitalized)", items: others, origin: "related-\(item.id)", viewportWidth: width)
                        .padding(.top, 6)
                }
            }
            .padding(.bottom, 28)
            .frame(width: width, alignment: .leading)
        }
    }
}
