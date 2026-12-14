import LeliBrambasCore
import SwiftUI

struct Search: View {
    @Environment(FamilyStyle.self) private var style
    @Environment(Archive.self) private var archive
    @State private var term = ""
    @State private var category: String?
    @State private var year: Int?
    @State private var playable = false

    private var filtered: Bool { category != nil || year != nil || playable }

    var body: some View {
        let films = archive.search(term, category: category, year: year, playableOnly: playable)
        Group {
            if archive.items.isEmpty {
                ArchiveStatus()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: term.isEmpty ? 18 : 12) {
                        filters
                        if films.isEmpty {
                            ContentUnavailableView {
                                Label("No matching films", systemImage: "magnifyingglass")
                            } description: {
                                Text("Try a different title, year or category.")
                            } actions: {
                                Button("Clear Search") { term = ""; reset() }.buttonStyle(.bordered)
                            }
                        } else {
                            HStack(alignment: .firstTextBaseline) {
                                Text(!filtered && term.isEmpty ? "All films" : films.count == 1 ? "1 result" : "\(films.count) results")
                                    .font(style.typeface.font(.title3).bold()).accessibilityAddTraits(.isHeader)
                                Spacer(minLength: 10)
                                if filtered {
                                    Button("Reset", action: reset)
                                        .font(style.typeface.font(.body).weight(.medium))
                                        .accessibilityLabel("Reset filters")
                                        .padding(.vertical, 12).contentShape(Rectangle()).padding(.vertical, -12)
                                }
                            }
                            .padding(.horizontal, 20)
                            if films.count == 1, let film = films.first {
                                Tile(item: film, origin: "search", expanded: true)
                                    .frame(maxWidth: 500)
                                    .padding(.horizontal, 20)
                            } else {
                                FilmGrid(items: films, origin: "search").padding(.horizontal, 20)
                            }
                        }
                    }
                    .padding(.top, term.isEmpty ? 12 : 4).padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .background(style.theme.gradient.ignoresSafeArea())
        .navigationTitle("Search")
        .searchable(text: $term, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Films, years and categories")
        .autocorrectionDisabled()
    }

    private func reset() { category = nil; year = nil; playable = false }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                Menu {
                    Picker("Category", selection: $category) {
                        Text("All categories").tag(nil as String?)
                        ForEach(archive.sections, id: \.title) { section in
                            Text(section.title.capitalized).tag(Optional(section.title))
                        }
                    }
                } label: { option(category?.capitalized ?? "Category", active: category != nil) }
                .accessibilityIdentifier("category-filter")
                Menu {
                    Picker("Year", selection: $year) {
                        Text("All years").tag(nil as Int?)
                        ForEach(Set(archive.items.compactMap(\.year)).sorted(by: >), id: \.self) { value in
                            Text(String(value)).tag(Optional(value))
                        }
                    }
                } label: { option(year.map(String.init) ?? "Year", active: year != nil) }
                .accessibilityIdentifier("year-filter")
                Button { playable.toggle() } label: {
                    option("Playable", active: playable, icon: playable ? "checkmark" : "play.fill")
                }
                .accessibilityIdentifier("playable-filter")
                .accessibilityAddTraits(playable ? .isSelected : [])
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
    }

    private func option(_ title: String, active: Bool, icon: String = "chevron.down") -> some View {
        HStack(spacing: 7) {
            Text(title)
            Image(systemName: icon).imageScale(.small)
        }
        .font(style.typeface.font(.subheadline).weight(.medium))
        .foregroundStyle(active ? .black : .white)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(active ? style.accent : .white.opacity(0.11), in: Capsule())
        .frame(minHeight: 44)
    }
}

struct Library: View {
    @Environment(FamilyStyle.self) private var style
    @Binding var settings: Bool
    @Environment(Archive.self) private var archive
    enum Page: String, CaseIterable { case favourites = "Favourites", history = "History" }
    @State private var page: Page = .favourites
    @Namespace private var underline
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let films = page == .favourites ? archive.favourites : archive.history
        VStack(alignment: .leading, spacing: 0) {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                  : AnyLayout(HStackLayout(spacing: 24))
            layout {
                ForEach(Page.allCases, id: \.self) { section in
                    Button {
                        withAnimation(reduced ? nil : .snappy(duration: 0.26)) { page = section }
                    } label: {
                        Text(section.rawValue).font(style.typeface.font(.headline))
                            .foregroundStyle(page == section ? .white : .secondary)
                            .frame(minHeight: 44)
                            .overlay(alignment: .bottom) {
                                if page == section {
                                    Capsule().fill(style.accent).frame(height: 3)
                                        .matchedGeometryEffect(id: "selection", in: underline)
                                }
                            }
                    }
                    .accessibilityAddTraits(page == section ? .isSelected : [])
                    .accessibilityIdentifier("page-\(section.rawValue)")
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
            if archive.items.isEmpty {
                ArchiveStatus()
            } else if films.isEmpty {
                ContentUnavailableView(
                    page == .favourites ? "No favourites yet" : "No viewing history",
                    systemImage: page == .favourites ? "heart" : "clock",
                    description: Text(page == .favourites ? "Tap the heart on a film to save it here." :
                        archive.recordsHistory ? "Films you play will appear here." : "Viewing history is off in Settings.")
                )
            } else if page == .favourites {
                ScrollView {
                    FilmGrid(items: films, origin: "favourites").padding(20)
                }
            } else {
                List(films) { item in
                    Tile(item: item, origin: "history", wide: true)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                        .swipeActions {
                            Button("Remove", systemImage: "trash", role: .destructive) { archive.forget(item) }
                        }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(style.theme.gradient.ignoresSafeArea())
        .navigationTitle("Library")
        .toolbar {
            NavigationLink { DownloadsView() } label: { Label("Downloads", systemImage: "arrow.down.circle") }
                .accessibilityIdentifier("library-downloads")
            Button("Settings", systemImage: "slider.horizontal.3") { settings = true }
                .accessibilityIdentifier("library-settings")
        }
    }
}
