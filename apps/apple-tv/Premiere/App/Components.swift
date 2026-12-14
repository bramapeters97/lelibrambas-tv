import LeliBrambasCore
import SwiftUI

struct Wordmark: View {
    @Environment(FamilyStyle.self) private var style
    var body: some View {
        let name = style.displayName
        let plus = name.hasSuffix("+")
        HStack(spacing: 0) {
            GoldMark(symbol: style.options.logo).frame(width: 30, height: 30).padding(.trailing, 9)
            Text(plus ? String(name.dropLast()) : name)
                .font(style.typeface.font(.headline).weight(.black))
                .tracking(name.count > 16 ? 0 : 1.4)
                .fixedSize(horizontal: false, vertical: true)
            if plus {
                Text("+").font(style.typeface.font(.title2).weight(.black))
                    .foregroundStyle(style.accent).offset(y: -2)
            }
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .lineLimit(name.count > 24 ? 3 : 1).minimumScaleFactor(0.65)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityIdentifier("family-wordmark")
    }
}

extension View {
    @ViewBuilder func roundControl() -> some View {
        if #available(iOS 26, macOS 26, *) {
            self.glassEffect(.regular.interactive(), in: Circle())
        } else {
            self.background(.regularMaterial, in: Circle())
        }
    }
}

struct RoundButton: View {
    @Environment(FamilyStyle.self) private var style
    let label: String
    let icon: String
    var selected = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(selected ? style.accent : .white)
                .frame(width: 48, height: 48)
                .contentShape(Circle())
                .roundControl()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

extension MediaItem {
    @MainActor func availability(in archive: Archive) -> String? {
        guard archive.playbackURL(for: self) == nil else { return nil }
        return priority == -1 ? String(localized: "Coming soon") : String(localized: "Unavailable")
    }

    var details: String {
        [category.capitalized, year.map(String.init), durationSeconds.flatMap { seconds -> String? in
            guard seconds.isFinite, seconds > 0 else { return nil }
            return Duration.seconds(min(seconds, 8640000)).formatted(.units(allowed: [.hours, .minutes, .seconds],
                                                                           width: .abbreviated, maximumUnitCount: 2))
        }].compactMap { $0 }.joined(separator: "  ·  ")
    }

    func timestamp(_ seconds: Double) -> String {
        Duration.seconds(min(seconds, 8640000)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

struct Actions: View {
    @Environment(FamilyStyle.self) private var style
    let item: MediaItem
    var detail = false
    @Environment(Archive.self) private var archive
    @Environment(Projector.self) private var projector
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let saved = archive.isFavourite(item)
        let position = archive.resume(item)
        let resume = archive.autoResume && position > 0
        VStack(alignment: .leading, spacing: 10) {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                if let state = item.availability(in: archive) {
                    Label(state, systemImage: item.priority == -1 ? "clock" : "play.slash")
                        .foregroundStyle(style.accent).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                } else {
                    Button {
                        projector.start(item, at: resume ? position : 0)
                    } label: {
                        Label(resume ? "Resume" : "Play", systemImage: "play.fill")
                            .font(style.typeface.font(.headline)).foregroundStyle(.black)
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(detail ? "detail-play" : "hero-play")
                    .accessibilityLabel(resume ? "Resume \(item.title) at \(item.timestamp(position))" : "Play \(item.title)")
                }
                Button {
                    withAnimation(reduced ? nil : .snappy) { archive.toggleFavourite(item) }
                } label: {
                    Label(saved ? "Saved" : "Favourite", systemImage: saved ? "heart.fill" : "heart")
                        .font(style.typeface.font(.callout).weight(.semibold))
                        .minimumScaleFactor(0.76)
                        .foregroundStyle(saved ? style.accent : .white)
                        .padding(.horizontal, 5).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(.regularMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(saved ? "Remove from favourites" : "Add to favourites")
                .sensoryFeedback(.selection, trigger: saved)
                .accessibilityIdentifier(detail ? "detail-favourite" : "hero-favourite")
            }
            if detail && position > 0 && archive.playbackURL(for: item) != nil {
                Button {
                    projector.start(item, at: resume ? 0 : position)
                } label: {
                    Label(resume ? "Start from beginning" : "Resume at \(item.timestamp(position))",
                          systemImage: resume ? "arrow.counterclockwise" : "play")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct Poster: View {
    @Environment(FamilyStyle.self) private var style
    let item: MediaItem
    @Environment(Archive.self) private var archive
    var body: some View {
        let progress = archive.fraction(item)
        Color.clear.aspectRatio(16 / 9, contentMode: .fit)
            .fixedSize(horizontal: false, vertical: true)
            .overlay { Artwork(item: item) }
            .overlay(alignment: .bottomLeading) {
                if let availability = item.availability(in: archive) {
                    Text(availability).font(.caption.bold()).foregroundStyle(.white)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .padding(.vertical, 5).padding(.horizontal, 9)
                        .background(.black.opacity(0.82), in: Capsule()).padding(8)
                } else if progress > 0 {
                    ProgressView(value: progress).tint(style.accent)
                        .background(.black.opacity(0.42)).padding(.horizontal, 10).padding(.bottom, 9)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.64)],
                                                   startPoint: .top, endPoint: .bottom))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.11)) }
    }
}

struct Tile: View {
    @Environment(FamilyStyle.self) private var style
    let item: MediaItem
    let origin: String
    var wide = false
    var expanded = false
    @Environment(Archive.self) private var archive
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let availability = item.availability(in: archive)
        let seconds = availability == nil ? archive.resume(item) : 0
        let secondary = seconds > 0 ? "Resume at \(item.timestamp(seconds))" : item.details
        FilmLink(item: item, origin: origin) {
            let layout = wide && !type.isAccessibilitySize ? AnyLayout(HStackLayout(spacing: 14))
                                                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            layout {
                Poster(item: item).frame(maxWidth: wide && !type.isAccessibilitySize ? 138 : .infinity)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(style.typeface.font(expanded ? .title2 : .subheadline).weight(expanded ? .bold : .semibold))
                        .lineLimit(type.isAccessibilitySize || expanded ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(secondary)
                        .font(style.typeface.font(expanded ? .subheadline : .footnote))
                        .foregroundStyle(expanded ? style.accent : .white.opacity(0.73))
                        .lineLimit(type.isAccessibilitySize || expanded ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    if expanded && !item.description.isEmpty {
                        Text(item.description).font(style.typeface.font(.body)).lineSpacing(3)
                            .foregroundStyle(.white.opacity(0.84))
                            .lineLimit(type.isAccessibilitySize ? nil : 3)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel([item.title, secondary, availability].compactMap { $0 }.joined(separator: ", "))
        .contextMenu {
            let saved = archive.isFavourite(item)
            Button(saved ? "Remove from favourites" : "Add to favourites", systemImage: saved ? "heart.slash" : "heart") {
                archive.toggleFavourite(item)
            }
            if archive.history.contains(where: { $0.id == item.id }) {
                Button("Remove from history", systemImage: "clock.badge.xmark", role: .destructive) {
                    archive.forget(item)
                }
            }
        }
    }
}

struct Shelf: View {
    @Environment(FamilyStyle.self) private var style
    let title: String
    let items: [MediaItem]
    let origin: String
    var viewportWidth: CGFloat? = nil
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                NavigationLink(value: ShelfRoute(title: title, origin: origin, ids: items.map(\.id))) {
                    HStack(spacing: 6) {
                        Text(title).font(style.typeface.font(.title2).bold())
                        Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 10).contentShape(Rectangle()).padding(.vertical, -10)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("shelf-\(origin)")
                .padding(.horizontal, 20)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { item in
                            let tile = Tile(item: item, origin: origin)
                            let fraction = type.isAccessibilitySize ? 0.91 : 0.68
                            if let viewportWidth {
                                tile.frame(width: min(max(0, viewportWidth - 40) * fraction, 320))
                            } else {
                                tile.containerRelativeFrame(.horizontal) { width, _ in min(width * fraction, 320) }
                            }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }
}

struct FilmGrid: View {
    let items: [MediaItem]
    let origin: String
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 300 : 144),
                                      spacing: 14, alignment: .top)], alignment: .leading, spacing: 22) {
            ForEach(items) { item in Tile(item: item, origin: origin) }
        }
    }
}
