import PhotosUI
import LeliBrambasCore
import SwiftUI

struct FamilyAppearance: View {
    @Environment(FamilyStyle.self) private var style

    var body: some View {
        AppearanceEditor(style: style)
    }
}

/// Keep edits, including the processed photo, in memory until the user saves.
struct AppearanceEditor: View {
    let style: FamilyStyle
    private let switchProfile: (() -> Void)?
    @Environment(Archive.self) private var archive
    @Environment(\.scenePhase) private var phase
    enum Page: String, CaseIterable { case identity = "Identity", home = "Home", theme = "Theme" }
    @State private var page = Page.identity
    @State private var options: HomeOptions
    @State private var intro = false
    @State private var picking = false
    @State private var arranging = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var editingName: Bool

    @State private var name: String
    @State private var theme: FamilyTheme
    @State private var typeface: FamilyTypeface
    @State private var header: Data?
    @State private var image: UIImage?
    @State private var selection: PhotosPickerItem?
    @State private var choosingSound = false
    @State private var choosingFont = false
    @State private var error: String?

    init(style: FamilyStyle, switchProfile: (() -> Void)? = nil) {
        self.style = style
        self.switchProfile = switchProfile
        _options = State(initialValue: style.options)
        _name = State(initialValue: style.familyName)
        _theme = State(initialValue: style.theme)
        _typeface = State(initialValue: style.typeface)
        _header = State(initialValue: style.headerData)
        _image = State(initialValue: style.headerImage)
    }

    private var trimmedName: String { name.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private var hasChanges: Bool {
        trimmedName != style.familyName || theme != style.theme ||
        typeface != style.typeface || header != style.headerData || options != style.options
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let switchProfile {
                    SettingsProfile(switchProfile: switchProfile, hasDraft: hasChanges || selection != nil)
                    Label("Customization", systemImage: "paintpalette.fill")
                        .font(.title3.bold()).labelStyle(SettingsHeading())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("customization-heading")
                }
                VStack(spacing: 12) {
                    preview
                    Picker("Personalise", selection: $page) {
                        ForEach(Page.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }.pickerStyle(.segmented).frame(minHeight: 44)
                }
                switch page {
                case .identity: identityControls
                case .home: homeControls
                case .theme:
                    themePicker
                    fontButton
                    Toggle("Play intro on launch", isOn: $options.intro)
                    SoundtrackControl(score: options.score) { choosingSound = true }
                    Picker("Home layout", selection: $options.compact) {
                        Text("Cinematic").tag(false)
                        Text("Compact").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("home-layout")
                }
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your name, colours and header photo stay on this device. The films and their artwork stay the same.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Reset to defaults") {
                        editingName = false
                        name = FamilyStyle.defaultName
                        theme = .midnight
                        typeface = .inter
                        removePhoto()
                        options = HomeOptions()
                    }
                    .frame(minHeight: 44)
                    .disabled(selection != nil)
                    .accessibilityIdentifier("appearance-reset")
                }
                if switchProfile != nil {
                    Divider()
                    DevicePreferences()
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 600, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.gradient.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .tint(accent)
        .navigationTitle(switchProfile == nil ? "Make it yours" : "Settings")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .interactiveDismissDisabled(hasChanges || selection != nil)
        .toolbar {
            if switchProfile != nil && !hasChanges && selection == nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("done")
                }
            } else {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if switchProfile == nil { dismiss() } else { discardDraft() }
                    }
                    .accessibilityIdentifier("appearance-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(trimmedName.isEmpty || (options.showTagline && options.tagline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || selection != nil || !hasChanges)
                        .accessibilityIdentifier("appearance-save")
                }
            }
        }
        .onChange(of: page) { editingName = false }
        .fullScreenCover(isPresented: $intro) {
            Arrival(familyName: trimmedName, showsIntro: true, preview: options, previewTheme: theme, previewTypeface: typeface, onPreviewEnd: { intro = false }) { _ in }
        }
        .sheet(isPresented: $picking) {
            FeaturePicker(options: $options).shieldWhenInactive(archive.privacyScreen && phase != .active)
        }
        .sheet(isPresented: $arranging) {
            ShelfEditor(options: $options).shieldWhenInactive(archive.privacyScreen && phase != .active)
        }
        .sheet(isPresented: $choosingSound) {
            SoundtrackPicker(selection: $options.score)
        }
        .sheet(isPresented: $choosingFont) {
            TypefaceList(typeface: $typeface)
        }
        .task(id: selection) {
            guard let selection else { return }
            await importPhoto(selection)
        }
        .alert("Appearance", isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private var accent: Color { (options.accent ?? theme).accent }

    private var preview: some View {
        VStack(spacing: 7) {
            Group {
                if page == .identity {
                    VStack(spacing: 8) {
                        GoldMark(symbol: options.logo).frame(width: 62)
                            .shadow(color: accent.opacity(0.35), radius: 15)
                        Text(trimmedName.isEmpty ? "Your family cinema" : trimmedName)
                            .font(typeface.font(size: 23, relativeTo: .title2).weight(.bold)).tracking(1.7)
                        if options.showTagline {
                            Text(options.tagline.uppercased()).font(typeface.font(.caption2)).tracking(1.2)
                                .foregroundStyle(accent)
                        }
                    }
                    .padding(14).frame(maxWidth: .infinity, minHeight: 166)
                    .background {
                        RadialGradient(colors: [theme.glow, Color.black], center: .center, startRadius: 2, endRadius: 205)
                    }
                } else {
                    let feature = options.featured(in: archive)
                    VStack(spacing: 6) {
                        FeatureBrand(name: trimmedName, options: options, font: typeface, accent: accent, lower: false)
                        Spacer(minLength: 28)
                        FeatureBrand(name: trimmedName, options: options, font: typeface, accent: accent, lower: true)
                        if let feature {
                            Text(feature.title).font(typeface.font(.title2).weight(.bold)).shadow(radius: 3)
                        }
                    }.padding(16).frame(maxWidth: .infinity, minHeight: options.compact ? 158 : 242)
                        .background {
                            theme.gradient
                            if let feature {
                                Artwork(item: feature, header: options.photo ? image : nil,
                                        focal: UnitPoint(x: options.x, y: options.y), useBackdrop: true)
                            } else if let image, options.photo {
                                HeaderCrop(image: image, focal: UnitPoint(x: options.x, y: options.y))
                            }
                            LinearGradient(colors: [.black.opacity(0.62), .clear, .black.opacity(0.8)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                }
            }
            .multilineTextAlignment(.center)
            .clipShape(RoundedRectangle(cornerRadius: 17))
            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.14)) }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: theme)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Header preview, \(trimmedName), \(theme.name), \(typeface.name)")
            .accessibilityIdentifier("appearance-preview")
            Button { intro = true } label: {
                Label("Preview intro", systemImage: "play.fill").font(.subheadline.bold()).frame(minHeight: 44)
            }.disabled(trimmedName.isEmpty).accessibilityIdentifier("appearance-intro")
        }
    }

    private var identityControls: some View {
        Group {
            nameField
            VStack(alignment: .leading, spacing: 9) {
                Toggle("Show tagline", isOn: $options.showTagline).font(.headline)
                if options.showTagline {
                    Menu {
                        Button("Our stories. Our cinema.") { options.tagline = "Our stories. Our cinema." }
                        Button("The moments we keep.") { options.tagline = "The moments we keep." }
                        Button("Custom") { options.tagline = "" }
                    } label: {
                        Label("Tagline suggestions", systemImage: "chevron.down").font(.subheadline).frame(minHeight: 44)
                    }
                    TextField("Your own tagline", text: $options.tagline, axis: .vertical)
                        .padding(13).background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
                        .onChange(of: options.tagline) { _, value in options.tagline = String(value.prefix(64)) }
                        .accessibilityIdentifier("appearance-tagline")
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Family mark").font(.headline)
                GoldPicker(symbol: $options.logo, includeBrand: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Accent colour").font(.headline)
                HStack {
                    ForEach(FamilyTheme.allCases) { choice in
                        let selected = choice == (options.accent ?? theme)
                        Button { options.accent = choice } label: {
                            Circle().fill(choice.accent).padding(5)
                                .overlay { if selected { Circle().strokeBorder(.white, lineWidth: 2) } }
                                .frame(width: 44, height: 44)
                        }.accessibilityLabel(choice.name).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                Button("Match theme") { options.accent = nil }.frame(minHeight: 44)
            }
        }
    }

    private var homeControls: some View {
        Group {
            VStack(alignment: .leading, spacing: 8) {
                Text("Featured film").font(.headline)
                ForEach(HomeOptions.Feature.allCases, id: \.self) { choice in
                    Button {
                        if choice == .library { picking = true } else { options.feature = choice }
                    } label: {
                        HStack {
                            Text(LocalizedStringKey(choice.rawValue))
                            Spacer()
                            if options.feature == choice { Image(systemName: "checkmark").foregroundStyle(accent) }
                            if choice == .library { Image(systemName: "chevron.right") }
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityAddTraits(options.feature == choice ? .isSelected : [])
                    .accessibilityIdentifier("feature-\(choice.rawValue)")
                }
                if options.feature == .library {
                    Text(archive.items.first { $0.id == options.filmID }?.title ?? "Selection unavailable. Showing the latest film.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Button { arranging = true } label: {
                Label("Show and reorder shelves", systemImage: "list.bullet.indent").frame(minHeight: 44)
            }.accessibilityIdentifier("appearance-shelves")
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Text("Header artwork").font(.headline)
                photoControls
                if let image {
                    Picker("Artwork", selection: $options.photo) {
                        Text("Film artwork").tag(false)
                        Text("Family photo").tag(true)
                    }.pickerStyle(.segmented)
                    if options.photo {
                        Text("Focal point").font(.subheadline.bold())
                        HStack(alignment: .bottom, spacing: 12) {
                            ForEach([0.75, 1.78], id: \.self) { ratio in
                                HeaderCrop(image: image, focal: UnitPoint(x: options.x, y: options.y))
                                    .aspectRatio(ratio, contentMode: .fit)
                                    .clipShape(.rect(cornerRadius: 12))
                                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.25)) }
                            }
                        }.frame(maxHeight: 196).accessibilityHidden(true)
                        Label("Horizontal", systemImage: "arrow.left.and.right").font(.caption)
                        Slider(value: $options.x, in: 0...1) { Text("Horizontal focus") }.frame(minHeight: 44)
                        Label("Vertical", systemImage: "arrow.up.and.down").font(.caption)
                        Slider(value: $options.y, in: 0...1) { Text("Vertical focus") }.frame(minHeight: 44)
                    }
                }
            }
            position("Logo and name", placement: $options.mark)
            if options.showTagline { position("Tagline", placement: $options.subtitle) }
        }
    }

    private func position(_ label: LocalizedStringKey, placement: Binding<HomeOptions.Placement>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.headline)
            Picker(label, selection: placement.edge) {
                ForEach(HomeOptions.Edge.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }.pickerStyle(.segmented).frame(minHeight: 44)
            Picker("Position", selection: placement.lower) {
                Text("Top").tag(false)
                Text("Lower").tag(true)
            }.pickerStyle(.segmented).frame(minHeight: 44)
        }
    }

    private var photoControls: some View {
        let photoLabel = image == nil ? "Choose header photo" : "Change photo"
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4))
                                                  : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            if selection != nil {
                ProgressView("Preparing photo…").frame(minHeight: 44)
            } else {
                PhotosPicker(selection: $selection, matching: .images) {
                    Label(photoLabel, systemImage: "photo")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("appearance-photo")
                if image != nil {
                    Button("Remove", role: .destructive, action: removePhoto)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Remove header photo")
                        .accessibilityIdentifier("appearance-remove-photo")
                }
            }
        }
        .font(.subheadline.weight(.semibold))
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Family name").font(.headline)
            TextField("Family name", text: $name)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($editingName)
                .onSubmit { editingName = false }
                .onChange(of: name) { _, value in
                    if value.count > 50 { name = String(value.prefix(50)) }
                }
                .accessibilityIdentifier("appearance-name")
                .padding(.leading, 14)
                .padding(.trailing, name.isEmpty ? 14 : 46)
                .padding(.vertical, 12)
                .frame(minHeight: 48)
                .background(.white.opacity(0.085), in: RoundedRectangle(cornerRadius: 13))
                .overlay(alignment: .trailing) {
                    if !name.isEmpty {
                        Button {
                            name = ""
                            editingName = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear family name")
                        .accessibilityIdentifier("appearance-clear-name")
                    }
                }
            if trimmedName.isEmpty {
                Text("Enter a name to save your changes.").font(.footnote).foregroundStyle(.secondary)
            } else if name.count == 50 {
                Text("50 character limit reached.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var themePicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { themeTitle }
                VStack(alignment: .leading, spacing: 4) { themeTitle }
            }
            HStack(spacing: 6) {
                ForEach(FamilyTheme.allCases) { choice in
                    let selected = choice == theme
                    Button {
                        editingName = false
                        theme = choice
                    } label: {
                        Circle()
                            .fill(LinearGradient(colors: [choice.glow, choice.base],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay { Circle().strokeBorder(.white.opacity(0.22)) }
                            .padding(4)
                            .overlay {
                                if selected {
                                    Circle().strokeBorder(choice.accent, lineWidth: 2)
                                    Image(systemName: "checkmark").font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(maxWidth: 55, maxHeight: 55)
                            .frame(minWidth: 44, minHeight: 44)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("appearance-theme-\(choice.rawValue)")
                }
            }
            .frame(height: 55)
            .sensoryFeedback(.selection, trigger: theme)
        }
    }

    @ViewBuilder private var themeTitle: some View {
        Text("Colour").font(.headline)
        Text(theme.name).font(.subheadline).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .trailing)
    }

    private var fontButton: some View {
        Button {
            editingName = false
            choosingFont = true
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Typeface").font(.headline)
                    Text(typeface.name).font(typeface.font(.body)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("appearance-font")
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        defer { if !Task.isCancelled { selection = nil } }
        do {
            guard let source = try await item.loadTransferable(type: Data.self) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try Task.checkCancellation()
            let prepared = try await FamilyStyle.prepareHeader(source)
            try Task.checkCancellation()
            guard let preview = UIImage(data: prepared) else { throw CocoaError(.fileReadCorruptFile) }
            header = prepared
            image = preview
            options.photo = true
        } catch {
            if !Task.isCancelled {
                self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn’t open this photo. Try a different image."
            }
        }
    }

    private func removePhoto() {
        header = nil
        image = nil
        options.photo = false
    }

    private func discardDraft() {
        editingName = false
        selection = nil
        name = style.familyName
        theme = style.theme
        typeface = style.typeface
        header = style.headerData
        image = style.headerImage
        options = style.options
    }

    private func save() {
        do {
            try style.apply(name: trimmedName, theme: theme, typeface: typeface, header: header, options: options)
            if switchProfile == nil { dismiss() } else { discardDraft() }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct TypefaceList: View {
    @Binding var typeface: FamilyTypeface
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(FamilyTypeface.allCases) { face in
                Button {
                    typeface = face
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        Text(face.name).font(face.font(size: 20, relativeTo: .body))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if face == typeface {
                            Image(systemName: "checkmark").font(.headline).foregroundStyle(.tint)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(face.name)
                .accessibilityAddTraits(face == typeface ? .isSelected : [])
                .accessibilityIdentifier("appearance-font-\(face.rawValue)")
            }
            .navigationTitle("Typeface")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}

private struct FeaturePicker: View {
    @Binding var options: HomeOptions
    @Environment(FamilyStyle.self) private var style
    @Environment(Archive.self) private var archive
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    var body: some View {
        NavigationStack {
            List {
                Button("Clear selection") {
                    options.filmID = nil
                    options.feature = .latest
                    dismiss()
                }
                ForEach(archive.search(query, category: nil, year: nil, playableOnly: true)) { film in
                    Button {
                        options.filmID = film.id
                        options.feature = .library
                        dismiss()
                    } label: {
                        HStack {
                            Artwork(item: film).frame(width: 88, height: 54).clipShape(.rect(cornerRadius: 8))
                            VStack(alignment: .leading) {
                                Text(film.title).font(.headline)
                                Text(film.details).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if film.id == options.filmID { Image(systemName: "checkmark") }
                        }
                    }.buttonStyle(.plain).accessibilityIdentifier("pick-\(film.id)")
                }
            }.scrollContentBackground(.hidden).background(style.theme.gradient.ignoresSafeArea())
                .navigationTitle("Featured film")
                .searchable(text: $query, prompt: "Search films")
                .toolbar { Button("Cancel") { dismiss() } }
        }
    }
}

private struct ShelfEditor: View {
    @Binding var options: HomeOptions
    @Environment(FamilyStyle.self) private var style
    @Environment(Archive.self) private var archive
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let shelves = options.shelves(archive.sections)
        NavigationStack {
            List {
                ForEach(shelves, id: \.self) { key in
                    let visible = !options.hidden.contains(key)
                    Button { options.hidden.formSymmetricDifference([key]) } label: {
                        HStack {
                            Image(systemName: visible ? "eye.fill" : "eye.slash").frame(width: 32)
                            Text(key.hasPrefix("category:") ? String(key.dropFirst(9)) : key)
                        }.frame(minHeight: 44)
                    }.foregroundStyle(visible ? .primary : .secondary)
                        .accessibilityValue(visible ? "Visible" : "Hidden")
                }.onMove { indexes, destination in
                    var copy = shelves
                    copy.move(fromOffsets: indexes, toOffset: destination)
                    options.order = copy
                }
            }
            .scrollContentBackground(.hidden).background(style.theme.gradient.ignoresSafeArea())
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Home shelves")
            .toolbar { Button("Done") { dismiss() }.accessibilityIdentifier("shelves-done") }
        }
    }
}
