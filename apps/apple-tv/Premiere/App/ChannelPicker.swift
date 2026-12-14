import LeliBrambasCore
import SwiftUI

struct ChannelPicker: View {
    @Environment(ChannelStore.self) private var store
    @Environment(FamilyStyle.self) private var style
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TVChannel?
    @State private var removal: TVChannel?
    @State private var saved = false
    @State private var moving = false

    var body: some View {
        NavigationStack {
            List {
                Button {
                    draft = TVChannel(name: "", source: .playlist, filmIDs: [], anchor: Date())
                } label: {
                    Label("New channel", systemImage: "plus.circle.fill")
                        .font(style.typeface.font(.headline)).frame(minHeight: 44)
                }
                .disabled(store.films.isEmpty)
                .accessibilityIdentifier("tv-new")
                .listRowBackground(Color.white.opacity(0.08))

                Section {
                    ForEach(Array(store.channels.enumerated()), id: \.element.id) { index, channel in
                        row(channel, index: index)
                            .listRowBackground(store.current?.id == channel.id ?
                                Color.white.opacity(0.14) : Color.white.opacity(0.045))
                    }
                    .onMove { store.move(from: $0, to: $1) }
                } footer: {
                    Text("Each channel runs on its own schedule. Changes stay with this profile on this device.")
                }
            }
            .environment(\.editMode, .constant(moving ? .active : .inactive))
            .scrollContentBackground(.hidden)
            .background(style.theme.gradient.ignoresSafeArea())
            .navigationTitle("Channels")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(moving ? "Done" : "Reorder") { withAnimation { moving.toggle() } }
                        .disabled(store.channels.count < 2)
                }
            }
            .sheet(item: $draft, onDismiss: { if saved { dismiss() } }) { channel in
                ChannelEditor(draft: channel) { completed in
                    store.save(completed)
                    saved = true
                    draft = nil
                }
            }
            .confirmationDialog("Delete this channel?", isPresented: Binding(
                get: { removal != nil }, set: { if !$0 { removal = nil } }
            ), titleVisibility: .visible, presenting: removal) { channel in
                Button("Delete channel", role: .destructive) { store.delete(channel.id) }
            } message: { channel in
                Text("This removes \(channel.name) from your channels. The films stay in the archive.")
            }
        }
    }

    private func row(_ channel: TVChannel, index: Int) -> some View {
        let selected = store.current?.id == channel.id
        let films = channel.filmIDs.compactMap { store.byID[$0] }
        return HStack(spacing: 0) {
            Button {
                store.tune(channel.id)
                dismiss()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selected ? "dot.radiowaves.left.and.right" : channel.curated ? "tv" : "list.and.film")
                        .frame(width: 24).foregroundStyle(selected ? style.accent : .white.opacity(0.8))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(channel.name).font(style.typeface.font(.headline))
                        Text(films.isEmpty ? "No playable films" : films.count == 1 ? "1 film" : "\(films.count) films")
                            .font(style.typeface.font(.footnote)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("tv-tune-\(index)")
            if !moving {
                Button { draft = channel } label: {
                    Image(systemName: "pencil").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Edit \(channel.name)")
                .accessibilityIdentifier("tv-edit-\(index)")
                .buttonStyle(.plain)
                if !channel.curated {
                    Button { removal = channel } label: {
                        Image(systemName: "trash").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Delete \(channel.name)")
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct ChannelEditor: View {
    @Environment(ChannelStore.self) private var store
    @Environment(FamilyStyle.self) private var style
    @Environment(\.dismiss) private var dismiss
    @State var draft: TVChannel
    let save: (TVChannel) -> Void
    @State private var filter = ""

    private var categories: [String] {
        CatalogOrganizer.sectionsPreservingItemOrder(from: store.films).map(\.title)
    }

    private var selectedCollection: Binding<String> {
        Binding {
            if case let .collection(name) = draft.source { return name }
            return categories.first ?? ""
        } set: { draft.source = .collection($0) }
    }

    private var isPlaylist: Binding<Bool> {
        Binding { draft.source == .playlist } set: { enabled in
            draft.source = enabled ? .playlist : .collection(categories.first ?? "")
        }
    }

    private var invalid: Bool {
        guard !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draft.name.count <= 50 else { return true }
        switch draft.source {
        case .family: return false
        case .collection(let name): return !categories.contains(name)
        case .playlist: return !draft.filmIDs.contains { store.byID[$0] != nil }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Channel name") {
                    TextField("Name", text: $draft.name)
                        .accessibilityIdentifier("tv-name")
                        .submitLabel(.done).frame(minHeight: 44)
                        .onChange(of: draft.name) { _, value in
                            if value.count > 50 { draft.name = String(value.prefix(50)) }
                        }
                }
                .listRowBackground(Color.white.opacity(0.08))
                if !draft.curated {
                    Picker("Programme", selection: isPlaylist) {
                        Text("Playlist").tag(true)
                        Text("Collection").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }
                if draft.curated {
                    Text(draft.subtitle)
                } else if draft.source == .playlist {
                    playlist
                } else {
                    Section {
                        Picker("Collection", selection: selectedCollection) {
                            ForEach(categories, id: \.self) { name in Text(name).tag(name) }
                        }
                    } footer: {
                        Text("New films from this collection join your channel automatically.")
                    }
                }
            }
            .listSectionSpacing(.compact)
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(style.theme.gradient.ignoresSafeArea())
            .navigationTitle(store.channels.contains { $0.id == draft.id } ? "Edit channel" : "New channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(draft) }
                        .disabled(invalid)
                        .accessibilityIdentifier("tv-save")
                }
            }
        }
    }

    @ViewBuilder private var playlist: some View {
        if !draft.filmIDs.isEmpty {
            Section("Playing order") {
                ForEach(Array(draft.filmIDs.enumerated()), id: \.element) { index, id in
                    let title = store.byID[id]?.title ?? String(localized: "Unavailable film")
                    HStack(spacing: 0) {
                        Text("\(index + 1)").font(.caption.monospacedDigit().bold())
                            .foregroundStyle(style.accent).frame(minWidth: 24, alignment: .leading)
                        Text(title).font(style.typeface.font(.subheadline))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        if draft.filmIDs.count > 1 {
                            move(id: id, title: title, by: -1).disabled(index == 0)
                            move(id: id, title: title, by: 1).disabled(index == draft.filmIDs.count - 1)
                        }
                    }
                }
                .onDelete { draft.filmIDs.remove(atOffsets: $0) }
                .onMove { draft.filmIDs.move(fromOffsets: $0, toOffset: $1) }
            }
            .listRowBackground(Color.white.opacity(0.08))
        }
        Section("Choose films") {
            TextField("Find a film", text: $filter)
                .autocorrectionDisabled().frame(minHeight: 44)
            ForEach(store.films.filter { filter.isEmpty || $0.title.localizedStandardContains(filter) }) { film in
                let selected = draft.filmIDs.contains(film.id)
                Button {
                    if selected { draft.filmIDs.removeAll { $0 == film.id } }
                    else { draft.filmIDs.append(film.id) }
                } label: {
                    HStack(spacing: 12) {
                        Artwork(item: film).frame(width: 76, height: 44).clipShape(RoundedRectangle(cornerRadius: 8))
                        Text(film.title).font(style.typeface.font(.subheadline).bold())
                            .frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                        Image(systemName: selected ? "checkmark.circle.fill" : "plus.circle")
                            .font(.title3).foregroundStyle(selected ? style.accent : .white)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("tv-film-\(film.id)")
            }
        }
        .listRowBackground(Color.white.opacity(0.06))
    }

    private func move(id: Int, title: String, by delta: Int) -> some View {
        Button {
            guard let index = draft.filmIDs.firstIndex(of: id),
                  draft.filmIDs.indices.contains(index + delta) else { return }
            draft.filmIDs.swapAt(index, index + delta)
        } label: {
            Image(systemName: delta < 0 ? "chevron.up" : "chevron.down")
                .font(.subheadline.bold()).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(delta < 0 ? "Move \(title) up" : "Move \(title) down")
        .accessibilityIdentifier(delta < 0 ? "tv-up-\(id)" : "tv-down-\(id)")
    }
}
