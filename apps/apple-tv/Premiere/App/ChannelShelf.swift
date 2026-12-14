import LeliBrambasCore
import SwiftUI

/// The Home rail is a guide, never a hidden stream. Tuning happens in the TV tab.
struct OnTVShelf: View {
    @Environment(Archive.self) private var archive
    @Environment(Catalogue.self) private var catalogue
    @Environment(ChannelStore.self) private var store
    @Environment(FamilyStyle.self) private var style
    @Environment(\.dynamicTypeSize) private var type
    let open: () -> Void

    var body: some View {
        let eligible = ChannelFilm.eligible(in: archive).map(\.film)
        Group {
            if !eligible.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Button(action: open) {
                        HStack(spacing: 6) {
                            Text("On TV").font(style.typeface.font(.title3).bold())
                            Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("shelf-tv")
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 12) {
                            ForEach(store.channels) { channel in
                                let options = channel.filmIDs.compactMap { store.byID[$0] }
                                if let film = channel.source == .family ? options.last : options.first {
                                    card(channel, film)
                                }
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollIndicators(.hidden)
                    .contentMargins(.horizontal, 20, for: .scrollContent)
                }
            }
        }
        .onChange(of: eligible, initial: true) { _, value in
            store.sync(value, authoritative: catalogue.hasAuthoritativeResponse)
        }
        .onChange(of: catalogue.hasAuthoritativeResponse) { _, complete in
            store.sync(eligible, authoritative: complete)
        }
    }

    private func card(_ channel: TVChannel, _ film: MediaItem) -> some View {
        Button {
            store.tune(channel.id)
            open()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(style.accent)
                    .accessibilityHidden(true)
                Text(channel.name).font(style.typeface.font(.title3).bold())
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 140, alignment: .bottomLeading)
            .background {
                Artwork(item: film)
                    .overlay {
                        LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                    }
            }
            .containerRelativeFrame(.horizontal) { width, _ in
                min(type.isAccessibilitySize ? width * 0.88 : width * 0.67, 340)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .multilineTextAlignment(.leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tune to \(channel.name)")
    }
}
