import LeliBrambasCore
import SwiftUI

struct AdminFilm: View {
    let film: MediaItem
    var grid = false
    @Environment(\.dynamicTypeSize) private var type
    @Environment(FamilyStyle.self) private var style

    var body: some View {
        let stack = grid || type.isAccessibilitySize
        let layout = stack ? AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
                           : AnyLayout(HStackLayout(spacing: 12))
        let status = StudioStatus(film)
        return layout {
            Color.clear.aspectRatio(16 / 10, contentMode: .fit)
                .overlay { Artwork(item: film) }
                .overlay(alignment: .bottomTrailing) {
                    if let duration = film.durationSeconds, duration.isFinite, duration > 0 {
                        Text(film.timestamp(duration))
                            .font(.caption2.weight(.semibold)).monospacedDigit()
                            .padding(4).background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 5))
                            .padding(5)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: stack ? .infinity : 110)
            VStack(alignment: .leading, spacing: 4) {
                Text(film.title)
                    .font(style.typeface.font(.subheadline).bold())
                    .lineLimit(type.isAccessibilitySize ? nil : 2)
                Text([film.year.map(String.init), film.category].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    Circle().fill(status.colour).frame(width: 6, height: 6)
                    Text(status.label).foregroundStyle(status.colour)
                    if film.id < 0 { Text("Demo").foregroundStyle(Palette.gold) }
                }
                .font(.caption.weight(.medium))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct AdminLibrary: View {
    @Environment(Archive.self) private var archive
    @Environment(\.dynamicTypeSize) private var type
    @State private var filter: StudioFilter
    @State private var grid = false
    @State private var action: StudioSheet?
    @State private var deleting: MediaItem?

    init(initial: StudioFilter = StudioFilter()) {
        _filter = State(initialValue: initial)
    }

    var body: some View {
        StudioPage {
            let films = filter.apply(to: archive.items)
            StudioScroll {
                search
                filters
                if films.isEmpty {
                    ContentUnavailableView {
                        Label("No matching videos", systemImage: "film")
                    } actions: {
                        Button("Reset filters") { filter = StudioFilter() }.frame(minHeight: 44)
                    }
                } else {
                    entries(films)
                }
            }
            .sheet(item: $action) { StudioPanel(action: $0) }
            .modifier(StudioDelete(item: $deleting))
        }
        .navigationTitle("Video library")
        .toolbar {
            if #available(iOS 26, *) {
                ToolbarItem(placement: .topBarTrailing) { uploadButton }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarTrailing) { uploadButton }
            }
        }
    }

    private var uploadButton: some View {
        Button("Upload video", systemImage: "plus") { action = .upload }
            .labelStyle(.iconOnly)
            .buttonStyle(StudioUploadAction(compact: true))
            .accessibilityIdentifier("library-upload")
    }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Title, year or collection", text: $filter.term)
                .autocorrectionDisabled().submitLabel(.search)
                .accessibilityIdentifier("admin-search")
            if !filter.term.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { filter.term = "" }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
        }
        .padding(.leading, 14).frame(minHeight: 48)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
    }

    private var filters: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                             : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            layout {
                Menu {
                    Picker("Collection", selection: $filter.category) {
                        Text("All collections").tag(nil as String?)
                        ForEach(archive.sections, id: \.title) { Text($0.title).tag($0.title as String?) }
                    }
                } label: {
                    filterLabel(filter.category ?? String(localized: "Collections"), active: filter.category != nil)
                }.accessibilityIdentifier("admin-collection")
                Menu {
                    Picker("Status", selection: $filter.status) {
                        Text("All statuses").tag(nil as StudioStatus?)
                        ForEach(StudioStatus.allCases, id: \.self) { Text($0.label).tag($0 as StudioStatus?) }
                    }
                } label: {
                    filterLabel(filter.status?.label ?? String(localized: "Status"), active: filter.status != nil)
                }.accessibilityIdentifier("admin-status")
                Button {
                    grid.toggle()
                } label: {
                    Image(systemName: grid ? "list.bullet" : "square.grid.2x2")
                        .font(.headline).frame(width: 44, height: 44)
                        .background(Palette.gold.opacity(0.12), in: Circle())
                }
                .accessibilityLabel(grid ? "Show list" : "Show grid")
                .accessibilityIdentifier("admin-layout")
            }
            if filter.missingCover {
                Button("Missing covers", systemImage: "xmark.circle") { filter.missingCover = false }
                    .frame(minHeight: 44)
            }
        }
    }

    private func filterLabel(_ label: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Text(label).lineLimit(type.isAccessibilitySize ? nil : 1)
            Image(systemName: "chevron.down").font(.caption2.bold())
        }
        .font(.subheadline.weight(.medium)).padding(.horizontal, 9)
        .frame(maxWidth: .infinity, minHeight: 44)
        .foregroundStyle(active ? Palette.gold : .white)
        .background((active ? Palette.gold : .white).opacity(active ? 0.16 : 0.065), in: Capsule())
    }

    @ViewBuilder private func entries(_ films: [MediaItem]) -> some View {
        if grid {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 290 : 148),
                                        spacing: 14, alignment: .top)], spacing: 20) {
                ForEach(films) { film in
                    StudioEntry(film: film, grid: true, action: $action, deleting: $deleting)
                }
            }
        } else {
            LazyVStack(spacing: 14) {
                ForEach(films) { film in
                    StudioEntry(film: film, grid: false, action: $action, deleting: $deleting)
                }
            }
        }
    }
}

private struct StudioEntry: View {
    let film: MediaItem
    let grid: Bool
    @Binding var action: StudioSheet?
    @Binding var deleting: MediaItem?
    @State private var options = false

    var body: some View {
        HStack(spacing: 0) {
            Button { action = .edit(film) } label: {
                AdminFilm(film: film, grid: grid)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Preview changes to this video")
            .accessibilityIdentifier("admin-edit-\(film.id)")
            if !grid { more }
        }
        .overlay(alignment: .topTrailing) { if grid { more } }
        .confirmationDialog(film.title, isPresented: $options, titleVisibility: .visible) {
            Button("Edit video") { action = .edit(film) }
            if StudioDraft.eligible(film) {
                Button("Schedule premiere") { action = .schedule(film) }
            }
            Button("Delete video", role: .destructive) { deleting = film }
        }
    }

    private var more: some View {
        Button { options = true } label: {
            Image(systemName: "ellipsis").font(.headline.bold())
                .frame(width: 32, height: 32).foregroundStyle(.white)
                .background(.black.opacity(grid ? 0.72 : 0), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Options for \(film.title)")
        .accessibilityIdentifier("admin-options-\(film.id)")
    }
}

private struct StudioDelete: ViewModifier {
    @Binding var item: MediaItem?
    var onDone: () -> Void = {}
    @State private var finished = false

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Simulate deleting “\(item?.title ?? "")”?", isPresented: Binding(
                get: { item != nil }, set: { if !$0 { item = nil } }
            ), titleVisibility: .visible) {
                Button("Delete video", role: .destructive) { finished = true }
            } message: { Text("The original film, its details and all downloads will stay intact.") }
            .alert("Demo deletion complete", isPresented: $finished) {
                Button("Done", action: onDone)
            } message: { Text("The archive is unchanged.") }
    }
}

struct StudioFields: View {
    @Binding var draft: StudioDraft
    @Environment(Archive.self) private var archive
    var editableStatus = false
    @Environment(\.dynamicTypeSize) private var type
    @FocusState private var input: Input?
    private enum Input { case year, description }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            field("Title") {
                TextField("Video title", text: $draft.title)
                    .submitLabel(.done)
                    .textInputAutocapitalization(.words)
                    .accessibilityIdentifier("edit-title")
                    .studioField()
            }
            let stacked = type >= .xLarge
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 15))
                                 : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
            layout {
                field("Recording year") {
                    TextField("Optional", text: $draft.year).keyboardType(.numberPad)
                        .accessibilityIdentifier("edit-year")
                        .focused($input, equals: .year)
                        .studioField()
                }
                .frame(width: stacked ? nil : 123)
                field("Collection") {
                    HStack(spacing: 0) {
                        TextField("Collection name", text: $draft.category)
                            .textInputAutocapitalization(.words)
                            .accessibilityIdentifier("edit-category")
                            .padding(.leading, 13)
                        if !archive.sections.isEmpty {
                            Menu {
                                ForEach(archive.sections, id: \.title) { section in
                                    Button(section.title) { draft.category = section.title }
                                }
                            } label: {
                                Image(systemName: "chevron.up.chevron.down").frame(width: 44, height: 44)
                            }.accessibilityLabel("Choose collection")
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            if editableStatus {
                field("Status") {
                    Picker("Publication status", selection: $draft.status) {
                        ForEach(StudioStatus.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.menu).studioField()
                }
            }
            field("Description") {
                TextField("Add a description", text: $draft.description, axis: .vertical)
                    .lineLimit(3...7).accessibilityIdentifier("edit-description")
                    .focused($input, equals: .description)
                    .studioField()
            }
            if let issue = draft.issue {
                Label(issue, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(Palette.gold)
            }
        }
        .toolbar {
            if input != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { input = nil }
                }
            }
        }
    }

    private func field<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
        }
    }
}

struct AdminEditor: View {
    let item: MediaItem
    @Environment(\.dismiss) private var dismiss
    @State private var draft: StudioDraft
    @State private var saved = false
    @State private var deleting: MediaItem?

    init(item: MediaItem) {
        self.item = item
        _draft = State(initialValue: StudioDraft(film: item))
    }

    var body: some View {
        StudioScroll {
            StudioCoverLink(draft: $draft, original: item)
            Text("Demo editor · Changes are discarded when you leave.")
                .font(.footnote).foregroundStyle(.secondary)
            StudioFields(draft: $draft, editableStatus: true)
            Button("Delete video", systemImage: "trash", role: .destructive) { deleting = item }
                .frame(minHeight: 44)
        }
        .navigationTitle("Edit video")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }.accessibilityIdentifier("edit-cancel")
            }
        }
        .studioFooter {
            Button("Save changes", systemImage: "checkmark") { saved = true }
                .buttonStyle(StudioAction()).disabled(draft.issue != nil)
                .accessibilityIdentifier("edit-save")
        }
        .modifier(StudioDelete(item: $deleting) { dismiss() })
        .alert("Demo save complete", isPresented: $saved) {
            Button("Done") { dismiss() }
        } message: {
            Text("Previewed “\(draft.cleanTitle)”. Your archive and downloads are unchanged.")
        }
    }
}
