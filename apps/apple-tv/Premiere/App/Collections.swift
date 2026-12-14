import LeliBrambasCore
import SwiftUI

/// The slug is useful for UI tests, but two distinct titles can produce the
/// same slug. Keep the original category as the navigation and lookup key.
struct CollectionRoute: Hashable {
    let title: String
}

struct Collections: View {
    @Environment(Archive.self) private var archive
    @Environment(Catalogue.self) private var catalogue
    @Environment(FamilyStyle.self) private var style
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var transition

    var body: some View {
        Group {
            if archive.sections.isEmpty {
                ArchiveStatus()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(Array(archive.sections.enumerated()), id: \.element.title) { index, section in
                            let route = CollectionRoute(title: section.title)
                            NavigationLink(value: route) {
                                CollectionCover(section: section, index: index)
                                    .matchedTransitionSource(id: route, in: transition)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(section.coverTitle)
                            .accessibilityValue(section.summary)
                            .accessibilityHint("Shows the films in this collection")
                            .accessibilityIdentifier("collection-\(section.id)")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
                .refreshable { await catalogue.refresh() }
                .accessibilityIdentifier("collections-screen")
            }
        }
        .background(style.theme.gradient.ignoresSafeArea())
        .navigationTitle("Collections")
        .navigationDestination(for: CollectionRoute.self) { route in
            if reduced {
                films(in: route)
            } else {
                films(in: route).navigationTransition(.zoom(sourceID: route, in: transition))
            }
        }
    }

    private var columns: [GridItem] {
        type.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 272), spacing: 16)]
    }

    func films(in route: CollectionRoute) -> some View {
        Group {
            if archive.items.isEmpty {
                ArchiveStatus()
            } else if let section = archive.sections.first(where: { $0.title == route.title }) {
                ScrollView {
                    FilmGrid(items: section.items, origin: "collection-\(section.id)")
                        .padding(20)
                }
                .accessibilityIdentifier("collection-results-\(section.id)")
                .navigationTitle(section.coverTitle)
            } else {
                ContentUnavailableView("Collection unavailable", systemImage: "film.stack",
                                       description: Text("It’s no longer in the archive."))
            }
        }
        .background(style.theme.gradient.ignoresSafeArea())
    }
}

extension CatalogSection {
    var coverTitle: String { title == title.uppercased() ? title.capitalized : title }

    var summary: String {
        let count = items.count == 1 ? "1 film" : "\(items.count) films"
        let years = items.compactMap(\.year)
        guard let first = years.min(), let last = years.max() else { return count }
        return count + "  ·  " + (first == last ? String(first) : "\(first)–\(last)")
    }

    // Mirror the TV viewer's star, sunset, calendar and ellipsis motifs.
    // Key by category, so a new or missing category never shifts their colours.
    var motif: (symbol: String, light: Color) {
        switch id {
        case "jeugdfilms": ("star", Color(red: 1, green: 0.79, blue: 0.52))
        case "vakantiefilms": ("sunset", Color(red: 0.47, green: 0.85, blue: 1))
        case "events": ("calendar", Color(red: 1, green: 0.62, blue: 0.74))
        case "others": ("ellipsis", Color(red: 0.50, green: 0.95, blue: 0.82))
        default: ("film.stack", Palette.gold)
        }
    }
}

struct CollectionCover: View {
    let section: CatalogSection
    let index: Int
    @Environment(FamilyStyle.self) private var style
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var type
    @State private var swept = false

    private let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    private var light: Color { style.accent }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: section.motif.symbol)
                .font(.title3.weight(.medium))
                .foregroundStyle(light)
                .frame(minHeight: 24)
                .shadow(color: light.opacity(0.65), radius: 8)
                .padding(.bottom, 9)
            Text(section.coverTitle)
                .foregroundStyle(Palette.gold)
                .font(FamilyTypeface.playfair.font(size: 29, relativeTo: .title2).weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            Text(section.summary)
                .font(style.typeface.font(.subheadline).weight(.medium))
                .foregroundStyle(.white.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.64), radius: 4, y: 1)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .leading)
        .background { backdrop }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                LinearGradient(colors: [light.opacity(0.34), .white.opacity(0.12), light.opacity(0.24)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: contrast == .increased ? 2 : 1
            )
        }
        .shadow(color: light.opacity(0.13), radius: 12, y: 4)
        .contentShape(shape)
    }

    private var backdrop: some View {
        ZStack {
            style.theme.base
            if let film = section.items.first(where: { $0.featured && $0.priority != -1 }) ?? section.items.first {
                Artwork(item: film)
                    .mask(LinearGradient(colors: [.clear, .white], startPoint: .leading, endPoint: .center))
            }
            let strong = opaque || contrast == .increased || type.isAccessibilitySize
            LinearGradient(stops: [
                .init(color: .black.opacity(0.65), location: 0),
                .init(color: .black.opacity(strong ? 0.83 : 0.70), location: 0.46),
                .init(color: .black.opacity(strong ? 0.68 : 0.12), location: 1)
            ], startPoint: .leading, endPoint: .trailing)
            RadialGradient(colors: [light.opacity(strong ? 0.15 : 0.28), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 200)
            if !reduced && !opaque {
                // A single, staggered reflection over the artwork, never the text.
                GeometryReader { proxy in
                    LinearGradient(colors: [.clear, .white.opacity(0.19), .white.opacity(0.055), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: 94, height: proxy.size.height * 2)
                        .rotationEffect(.degrees(24))
                        .position(x: swept ? proxy.size.width + proxy.size.height : -proxy.size.height,
                                  y: proxy.size.height / 2)
                }
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.8).delay(0.14 * Double(min(index, 3)))) {
                        swept = true
                    }
                }
                .onDisappear { swept = false }
            }
        }
        .accessibilityHidden(true)
    }
}
