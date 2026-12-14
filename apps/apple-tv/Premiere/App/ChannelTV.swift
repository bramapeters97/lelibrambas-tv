import LeliBrambasCore
import SwiftUI

struct ChannelTV: View {
    @Environment(Archive.self) private var archive
    @Environment(Catalogue.self) private var catalogue
    @Environment(ChannelStore.self) private var store
    @Environment(FamilyStyle.self) private var style
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.scenePhase) private var phase
    @State private var broadcast = ChannelPlayer()
    @State private var visible = false
    @State private var picking = false
    @State private var suspended = false
    @State private var sleepUntil: Date?
    @State private var asleep = false
    @State private var chrome = false

    private var landscape: Bool { vertical == .compact && !type.isAccessibilitySize }
    private var immersive: Bool {
        landscape && !asleep && (broadcast.phase == .ready || broadcast.phase == .loading)
    }

    private struct Tuning: Equatable {
        let channel: TVChannel
        let films: [ChannelFilm]
        let cellular: Bool
    }

    private func request(for films: [ChannelFilm]) -> Tuning? {
        guard visible, !picking, !suspended, !asleep, !films.isEmpty, let channel = store.current else { return nil }
        let lookup = Dictionary(uniqueKeysWithValues: films.map { ($0.film.id, $0) })
        return Tuning(channel: channel, films: channel.filmIDs.compactMap { lookup[$0] }, cellular: archive.useCellular)
    }

    var body: some View {
        let sources = ChannelFilm.eligible(in: archive)
        Group {
            if archive.items.isEmpty {
                ArchiveStatus()
            } else if sources.isEmpty {
                ContentUnavailableView {
                    Label("No films on air", systemImage: "tv.slash")
                } description: {
                    Text("Connect to Wi-Fi or download a film from the archive to watch offline.")
                } actions: { Retry() }
            } else {
                screen
            }
        }
        .background(style.theme.gradient.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(immersive && !chrome ? .hidden : .visible, for: .tabBar)
        .statusBarHidden(immersive && !chrome)
        .sheet(isPresented: $picking) {
            ChannelPicker().shieldWhenInactive(archive.privacyScreen && phase != .active)
        }
        .onAppear {
            store.sync(sources.map(\.film), authoritative: catalogue.hasAuthoritativeResponse)
            suspended = phase == .background
            visible = true
        }
        .onDisappear {
            guard !broadcast.fullScreen else { return }
            visible = false
            sleepUntil = nil
            asleep = false
            broadcast.stop()
        }
        .sensoryFeedback(.selection, trigger: store.current?.id) { _, _ in visible && !picking }
        .onChange(of: sources) { _, value in
            store.sync(value.map(\.film), authoritative: catalogue.hasAuthoritativeResponse)
        }
        .onChange(of: catalogue.hasAuthoritativeResponse) { _, complete in
            store.sync(sources.map(\.film), authoritative: complete)
        }
        .onChange(of: request(for: sources)) { _, station in
            if let station {
                broadcast.tune(station.channel, sources: station.films, cellular: station.cellular)
            } else {
                broadcast.stop()
            }
        }
        .onChange(of: phase) { previous, new in
            if new == .background {
                suspended = !broadcast.pictureInPicture && !broadcast.player.isExternalPlaybackActive
            } else if new == .active {
                if let sleepUntil, sleepUntil <= Date() { sleep() }
                if !suspended && previous != .active && broadcast.phase == .ready && broadcast.isPlaying {
                    broadcast.joinLive()
                }
                suspended = false
            }
        }
        .onChange(of: broadcast.pictureInPicture) { _, active in
            if !active && phase == .background && !broadcast.player.isExternalPlaybackActive { suspended = true }
        }
        .onChange(of: broadcast.externalPlaybackActive) { _, active in
            if !active && phase == .background && !broadcast.pictureInPicture { suspended = true }
        }
        .task(id: sleepUntil) {
            guard let sleepUntil else { return }
            do { try await Task.sleep(for: .seconds(max(0, sleepUntil.timeIntervalSinceNow))) }
            catch { return }
            sleep()
        }
        .alert("Channels", isPresented: Binding(
            get: { store.error != nil && !picking }, set: { if !$0 { store.error = nil } }
        )) {
            Button("OK") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }

    private func sleep() {
        asleep = true
        sleepUntil = nil
        broadcast.stop()
    }

    private var screen: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if !immersive { header }
                    let height = immersive ? proxy.size.height : max(0, proxy.size.width - 32) * 9 / 16
                    video
                        .frame(minHeight: height, maxHeight: asleep || broadcast.phase == .unavailable ? nil : height)
                        .padding(.horizontal, immersive ? 0 : 16)
                        .simultaneousGesture(TapGesture().onEnded {
                            if immersive { chrome.toggle() }
                        })
                    if !immersive {
                        if broadcast.phase != .unavailable && !asleep {
                            transport
                        }
                        quickControls
                        if !broadcast.programme.isEmpty {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                guide(broadcast.programme(at: context.date))
                            }
                        }
                    }
                }
                .padding(.bottom, immersive ? 0 : 24)
            }
            .scrollDisabled(immersive)
            .scrollIndicators(.hidden)
            .background(alignment: .top) {
                if !immersive, let cover = store.current?.filmIDs.compactMap({ store.byID[$0] }).first {
                    Artwork(item: cover)
                        .frame(height: 275)
                        .overlay {
                            LinearGradient(colors: [.black.opacity(0.82), .black.opacity(0.1)],
                                           startPoint: .leading, endPoint: .trailing)
                        }
                        .mask(LinearGradient(colors: [.white, .white, .clear],
                                             startPoint: .top, endPoint: .bottom))
                        .ignoresSafeArea(edges: .top)
                }
            }
        }
        .background(immersive ? Color.black : Color.clear)
        .ignoresSafeArea(edges: immersive ? .all : [])
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                GoldMark(symbol: style.options.logo).frame(width: 22, height: 22).accessibilityHidden(true)
                Text(style.displayName)
                    .font(style.typeface.font(.caption).bold())
                    .tracking(2.4).foregroundStyle(style.accent)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                AirPlayButton().frame(width: 44, height: 44)
            }
            Button { picking = true } label: {
                HStack(spacing: 10) {
                    Text(store.current?.name ?? String(localized: "Family TV"))
                        .font(style.typeface.font(.largeTitle).weight(.heavy))
                        .minimumScaleFactor(0.75)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                        .accessibilityIdentifier("tv-channel")
                    Image(systemName: "chevron.down")
                        .font(.subheadline.bold()).frame(width: 28, height: 28)
                        .background(.regularMaterial, in: Circle())
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Choose and manage channels")
            .accessibilityIdentifier("tv-channels")
            if let channel = store.current {
                subtitle(channel)
                    .font(style.typeface.font(.subheadline))
                    .foregroundStyle(.white.opacity(0.86))
                    .padding(.top, 2)
            }
        }
        .shadow(color: .black.opacity(0.8), radius: 5)
        .padding(.horizontal, 20).padding(.bottom, 12)
    }

    private func subtitle(_ channel: TVChannel) -> Text {
        if channel.source == .collection(channel.name) {
            let films = channel.filmIDs.compactMap { store.byID[$0] }
            let years = films.compactMap(\.year)
            let count = films.count == 1 ? Text("1 film") : Text("\(films.count) films")
            if let first = years.min(), let last = years.max() {
                let range = first == last ? String(first) : "\(first)–\(last)"
                return Text("\(count)  ·  \(range)")
            }
            return count
        }
        return Text(channel.subtitle)
    }

    private var video: some View {
        ZStack {
            Color.black
            ChannelScreen(broadcast: broadcast, privacy: archive.privacyScreen)
            if asleep || broadcast.phase == .unavailable {
                VStack(spacing: 12) {
                    Text(asleep ? "Sleep timer ended" : archive.useCellular ?
                         "This channel can’t play right now." : "Check Wi-Fi or try another channel.")
                        .font(style.typeface.font(.subheadline)).multilineTextAlignment(.center)
                    Button(asleep ? "Return to live" : "Try again") {
                        if asleep { asleep = false }
                        else if let station = request(for: ChannelFilm.eligible(in: archive)) {
                            broadcast.tune(station.channel, sources: station.films, cellular: station.cellular)
                        }
                    }
                    .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black).controlSize(.large)
                    .accessibilityIdentifier("tv-retry")
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
            } else if broadcast.phase != .ready {
                ProgressView().tint(.white).accessibilityLabel("Tuning in")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: immersive ? 0 : 16))
    }

    private var transport: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if !type.isAccessibilitySize { step(-1) }
            VStack(spacing: 4) {
                if let film = broadcast.current {
                    Text(film.title)
                        .font(style.typeface.font(.headline).bold()).multilineTextAlignment(.center)
                        .accessibilityIdentifier("tv-current")
                    if let slot = broadcast.programme.first {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let time = broadcast.player.currentTime().seconds
                            let elapsed = time.isFinite ? min(max(0, time), slot.duration) : 0
                            HStack(spacing: 7) {
                                Text(film.timestamp(elapsed))
                                ProgressView(value: elapsed, total: slot.duration).tint(.cyan)
                                    .accessibilityLabel("Elapsed time")
                                Text(film.timestamp(slot.duration))
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.78))
                        }
                    }
                } else {
                    Text("Tuning in…").font(style.typeface.font(.subheadline))
                }
            }
            .frame(maxWidth: .infinity)
            if type.isAccessibilitySize {
                HStack(spacing: 24) { step(-1); live; step(1) }
            } else { step(1) }
        }
        .padding(.horizontal, 16).padding(.top, 12)
    }

    private func step(_ delta: Int) -> some View {
        let previous = delta < 0
        return Button { store.step(delta) } label: {
            Image(systemName: previous ? "backward.end.fill" : "forward.end.fill")
                .font(.title3).frame(width: 52, height: 52)
                .background(.regularMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(previous ? "Previous channel" : "Next channel")
        .accessibilityIdentifier(previous ? "tv-previous" : "tv-next")
        .disabled(store.channels.count < 2)
    }

    private var live: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let time = broadcast.player.currentTime().seconds
            let offset = broadcast.programme.first.map { context.date.timeIntervalSince($0.start) } ?? 0
            let onAir = broadcast.isPlaying && abs(offset - time) < 3
            Button { broadcast.joinLive() } label: {
                HStack(spacing: 6) {
                    Circle().fill(onAir ? Color.cyan : Color.secondary).frame(width: 8, height: 8)
                    Text(onAir ? "Live" : "Go live")
                        .font(style.typeface.font(.footnote).bold())
                }
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(.white.opacity(0.10), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(broadcast.phase != .ready)
            .accessibilityLabel(onAir ? "Live" : "Return to live")
            .accessibilityIdentifier("tv-live")
        }
    }

    private var quickControls: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if !type.isAccessibilitySize && !asleep && broadcast.phase != .unavailable { live }
                Menu {
                    ForEach(store.channels.filter(\.curated)) { station in
                        Button {
                            asleep = false
                            store.tune(station.id)
                        } label: {
                            if station.id == store.current?.id { Label(station.name, systemImage: "checkmark") }
                            else { Text(station.name) }
                        }
                    }
                    Divider()
                    Button("All channels", systemImage: "list.bullet") { picking = true }
                } label: {
                    Label("Change the mood", systemImage: "shuffle")
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(.white.opacity(0.10), in: Capsule())
                }
                .accessibilityIdentifier("tv-mood")
                if !asleep && broadcast.phase != .unavailable {
                    Button { sleepUntil = sleepUntil == nil ? Date().addingTimeInterval(1800) : nil } label: {
                        HStack(spacing: 5) {
                            Image(systemName: sleepUntil == nil ? "moon" : "xmark")
                            if let sleepUntil { Text(sleepUntil, style: .timer).monospacedDigit().fixedSize() }
                            else { Text("30 min") }
                        }
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(.white.opacity(0.10), in: Capsule())
                    }
                    .accessibilityLabel(sleepUntil == nil ? "Set a 30-minute sleep timer" : "Cancel sleep timer")
                    .accessibilityIdentifier("tv-sleep")
                }
            }
            .buttonStyle(.plain).foregroundStyle(.white)
            .font(style.typeface.font(.footnote).weight(.semibold))
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .padding(.top, 10)
    }

    private func guide(_ programme: [ChannelClock.Slot]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Tonight’s programme").font(style.typeface.font(.title3).bold())
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 2)
            ForEach(Array(programme.enumerated()), id: \.offset) { index, slot in
                if let film = store.byID[slot.id] {
                    programmeRow(index, slot, film)
                }
            }
            if programme.count == 1 {
                Text("This film repeats throughout the day.")
                    .font(style.typeface.font(.footnote)).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 14).padding(.horizontal, 16)
    }

    private func programmeRow(_ index: Int, _ slot: ChannelClock.Slot, _ film: MediaItem) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) :
            AnyLayout(HStackLayout(spacing: 12))
        let highlighted = index == 0
        let shape = RoundedRectangle(cornerRadius: 16)
        return layout {
            Artwork(item: film)
                .frame(width: type.isAccessibilitySize ? 160 : 98, height: type.isAccessibilitySize ? 90 : 55)
                .clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 6) {
                Text(film.title)
                    .font(style.typeface.font(.subheadline).bold())
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Text(highlighted ? "Now" : index == 1 ? "Next" : "Later")
                        .font(style.typeface.font(.caption).bold())
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(highlighted ? Color.cyan : Color.white.opacity(0.12), in: Capsule())
                        .foregroundStyle(highlighted ? .black : .white)
                    Text(slot.start, format: .dateTime.hour().minute().second(.twoDigits))
                        .font(style.typeface.font(.footnote)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(highlighted ? .white.opacity(0.10) : .clear, in: shape)
        .overlay { if highlighted { shape.strokeBorder(.white.opacity(0.8), lineWidth: 1.5) } }
        .accessibilityElement(children: .combine)
    }
}
