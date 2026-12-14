import LeliBrambasCore
import SwiftUI

struct StudioCoverLink: View {
    @Binding var draft: StudioDraft
    var original: MediaItem?

    var body: some View {
        NavigationLink {
            CoverWorkshop(draft: $draft)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                if let cover = draft.cover {
                    StudioArtwork(cover: cover, title: draft.cleanTitle, year: draft.year)
                } else if let original {
                    Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                        .overlay { Artwork(item: original) }
                } else {
                    StudioSceneImage(scene: .garden)
                }
                Label(draft.cover == nil && original == nil ? "Choose your cover" : "Change cover",
                      systemImage: "photo")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.black.opacity(0.8), in: Capsule())
                    .padding(10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("edit-cover")
    }
}

struct StudioSceneImage: View {
    let scene: StudioScene

    var body: some View {
        Color.clear.aspectRatio(16 / 9, contentMode: .fit)
            .overlay { Image(scene.rawValue).resizable().scaledToFill() }
            .clipped().accessibilityHidden(true)
    }
}

struct StudioArtwork: View {
    let cover: StudioCover
    let title: String
    let year: String
    @Environment(FamilyStyle.self) private var style

    private var accent: Color { cover.matchesArchive ? style.accent : Palette.gold }
    private var vintage: Bool { cover.treatment == .vintage && cover.source == .ai }
    private var font: Font {
        switch cover.treatment {
        case .classic: FamilyTypeface.playfair.font(size: 32, relativeTo: .title).bold()
        case .vintage: FamilyTypeface.lora.font(.title).italic()
        case .minimal: (cover.matchesArchive ? style.typeface : FamilyTypeface.inter).font(.title2).bold()
        }
    }

    var body: some View {
        StudioSceneImage(scene: cover.scene)
            .saturation(vintage ? 0.62 : 1)
            .colorMultiply(vintage ? Color(red: 1, green: 0.87, blue: 0.72) : .white)
            .overlay {
                if cover.source == .ai {
                    if cover.matchesArchive {
                        LinearGradient(colors: [.clear, style.theme.base.opacity(0.53)],
                                       startPoint: .center, endPoint: .bottom)
                    }
                    if !cover.backdrop {
                        RadialGradient(colors: [.black.opacity(0.6), .clear], center: .center,
                                       startRadius: 8, endRadius: 180)
                        VStack(spacing: 5) {
                            Text(title).font(font).lineLimit(2).minimumScaleFactor(0.55)
                                .foregroundStyle(LinearGradient(colors: [.white, accent], startPoint: .top, endPoint: .bottom))
                            if !year.isEmpty {
                                HStack {
                                    Capsule().frame(width: 30, height: 1)
                                    Text(year).font(.caption.bold()).tracking(3)
                                    Capsule().frame(width: 30, height: 1)
                                }
                                .foregroundStyle(accent)
                            }
                        }
                        .multilineTextAlignment(.center).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .shadow(color: .black, radius: 4, y: 1).padding(14)
                        if cover.treatment != .minimal {
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(vintage ? .white.opacity(0.85) : accent.opacity(0.8),
                                              lineWidth: vintage ? 5 : 1.2)
                                .padding(vintage ? 0 : 6)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview, \(cover.scene.name), \(title), \(year)")
    }
}

private struct CoverWorkshop: View {
    @Binding var draft: StudioDraft
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var cover: StudioCover
    @State private var composing = false
    @State private var keywords: [String]
    @State private var keyword = ""
    @State private var prompt = ""
    @State private var variation = 0
    private enum Input { case keyword, scene }
    @FocusState private var typing: Input?

    init(draft: Binding<StudioDraft>) {
        _draft = draft
        let current = draft.wrappedValue
        _cover = State(initialValue: current.cover ?? StudioCover(scene: .lake))
        _keywords = State(initialValue: [current.cleanCategory, current.year]
            .filter { !$0.isEmpty }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } })
    }

    var body: some View {
        StudioPage {
            if composing {
                ScrollViewReader { reader in
                    StudioScroll {
                        StudioArtwork(cover: cover, title: draft.cleanTitle, year: draft.year)
                            .id("preview")
                        if cover.source == .ai {
                            if variation > 0 {
                                Label(cover.scene.name, systemImage: "sparkles")
                                    .foregroundStyle(Palette.gold).font(.subheadline.weight(.semibold))
                            }
                            aiControls { generate(reader) }
                        } else {
                            scenePicker
                        }
                    }
                }
            } else {
                StudioScroll {
                    Text(draft.cleanTitle).font(.title2.bold())
                    source(.frame, "Video frame", "Pick a sample still", "film", .coast)
                    source(.photo, "Upload a photo", "Choose a sample photo", "square.and.arrow.up", .garden)
                    source(.ai, "Create with AI", "Describe your scene", "sparkles", .lake)
                    Text("Demo covers use five local scenes. No photos or prompts leave this device.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(composing ? "Create your cover" : "Choose your cover")
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Back", systemImage: "chevron.left") {
                    if composing { composing = false } else { dismiss() }
                }
                .accessibilityIdentifier("cover-back")
            }
        }
        .studioFooter {
            if composing {
                Button("Use this cover", systemImage: "checkmark") {
                    draft.cover = cover
                    dismiss()
                }
                .buttonStyle(StudioAction()).accessibilityIdentifier("cover-use")
            } else {
                Button("Continue", systemImage: "arrow.right") { composing = true }
                    .buttonStyle(StudioAction()).accessibilityIdentifier("cover-next")
            }
        }
        .sensoryFeedback(.selection, trigger: cover.source)
    }

    private func source(_ source: StudioCover.Source, _ label: LocalizedStringKey,
                        _ detail: LocalizedStringKey, _ icon: String, _ scene: StudioScene) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                                             : AnyLayout(HStackLayout(spacing: 14))
        let chosen = cover.source == source
        return Button {
            if !chosen { cover = StudioCover(scene: scene, source: source) }
        } label: {
            layout {
                StudioSceneImage(scene: scene).clipShape(RoundedRectangle(cornerRadius: 10))
                    .frame(maxWidth: type.isAccessibilitySize ? .infinity : type > .large ? 113 : 142)
                VStack(alignment: .leading, spacing: 5) {
                    Image(systemName: icon).foregroundStyle(chosen ? Palette.gold : .white)
                    Text(label).font(.headline)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            }
            .padding(11).frame(minHeight: 110)
            .background(.white.opacity(chosen ? 0.11 : 0.055), in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                if chosen { RoundedRectangle(cornerRadius: 16).strokeBorder(.white, lineWidth: 2) }
            }
        }
        .buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("cover-\(source.rawValue)")
    }

    private var scenePicker: some View {
        VStack(alignment: .leading, spacing: 14) {
            if cover.source == .frame {
                Text("Sample frames").font(.headline)
                Text("Scrub through the five stills in this simulated reel.").font(.footnote).foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { Double(StudioScene.allCases.firstIndex(of: cover.scene) ?? 0) },
                    set: { cover.scene = StudioScene.allCases[Int($0)] }
                ), in: 0...Double(StudioScene.allCases.count - 1), step: 1)
                .accessibilityLabel("Sample frame").accessibilityValue(cover.scene.name)
                .frame(minHeight: 44)
            } else {
                Text("Sample photos").font(.headline)
                Text("This demo uses the on-device gallery below.").font(.footnote).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 12)], spacing: 16) {
                ForEach(StudioScene.allCases, id: \.self) { scene in
                    Button { cover.scene = scene } label: {
                        VStack {
                            StudioSceneImage(scene: scene).clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay {
                                    if cover.scene == scene {
                                        RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.gold, lineWidth: 3)
                                    }
                                }
                            Text(scene.name).font(.footnote)
                        }
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(cover.scene == scene ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private func aiControls(generate: @escaping () -> Void) -> some View {
        Picker("Artwork", selection: $cover.backdrop) {
            Text("Cover").tag(false)
            Text("Backdrop").tag(true)
        }
        .pickerStyle(.segmented).frame(minHeight: 44)
        Text("Simulated preview · Your words select a local scene. The family player applies its own titles.")
            .font(.footnote).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 6) {
            Text("Keywords").font(.headline)
            if !keywords.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(keywords, id: \.self) { word in
                            Button { keywords.removeAll { $0 == word }; variation = 0 } label: {
                                Label(word, systemImage: "xmark")
                                    .font(.subheadline).padding(.horizontal, 12)
                                    .frame(minHeight: 44).background(.white.opacity(0.09), in: Capsule())
                            }
                            .buttonStyle(.plain).accessibilityLabel("Remove \(word)")
                        }
                    }
                }.scrollIndicators(.hidden)
            }
            HStack {
                TextField("Add keyword", text: $keyword)
                    .submitLabel(.done).onSubmit(addKeyword).focused($typing, equals: .keyword).studioField()
                Button("Add keyword", systemImage: "plus", action: addKeyword)
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    .disabled(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Describe the scene").font(.headline)
            TextField("A garden party at dusk…", text: $prompt, axis: .vertical)
                .lineLimit(2...5).focused($typing, equals: .scene).studioField()
                .onChange(of: prompt) { _, value in
                    variation = 0
                    if value.count > 300 { prompt = String(value.prefix(300)) }
                }
            Text("\(prompt.count)/300").font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("Style").font(.headline)
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8))
                                                 : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                treatment(.classic, "Classic cinema", "film")
                treatment(.vintage, "Vintage postcard", "photo.on.rectangle")
                treatment(.minimal, "Minimal", "photo")
            }
            Toggle("Match my archive", isOn: $cover.matchesArchive).frame(minHeight: 44)
        }
        Button("Generate preview", systemImage: "sparkles", action: generate)
            .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 15))
            .accessibilityIdentifier("cover-generate")
    }

    private func treatment(_ value: StudioCover.Treatment, _ label: LocalizedStringKey, _ icon: String) -> some View {
        let selected = cover.treatment == value
        return Button { cover.treatment = value } label: {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.title3).foregroundStyle(selected ? Palette.gold : .white)
                Text(label).font(.caption.weight(.medium)).frame(minHeight: 32)
            }
            .padding(6).frame(maxWidth: .infinity, minHeight: 88)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.gold, lineWidth: 2) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("cover-style-\(value.rawValue)")
    }

    private func addKeyword() {
        let word = String(keyword.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        if !word.isEmpty && !keywords.contains(word) { keywords.append(word) }
        keyword = ""
        variation = 0
    }

    private func generate(_ reader: ScrollViewProxy) {
        typing = nil
        if !keyword.isEmpty { addKeyword() }
        cover.scene = StudioScene.suggest(keywords: keywords, description: prompt, variation: variation)
        variation += 1
        withAnimation(reduced ? nil : .easeInOut(duration: 0.22)) { reader.scrollTo("preview", anchor: .top) }
    }
}
