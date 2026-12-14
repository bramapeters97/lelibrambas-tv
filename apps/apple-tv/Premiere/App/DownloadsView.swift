import LeliBrambasCore
import SwiftUI

private extension DownloadState {
    var title: LocalizedStringKey {
        switch self {
        case .queued: "Queued"
        case .downloading: "Downloading"
        case .checking: "Checking playback"
        case .paused: "Paused"
        case .failed: "Download failed"
        case .unavailable: "Unavailable"
        case .ready: "Ready offline"
        }
    }

    var symbol: String {
        switch self {
        case .queued: "clock"
        case .downloading: "arrow.down.circle"
        case .checking: "checkmark.shield"
        case .paused: "pause.circle"
        case .failed: "arrow.clockwise.circle"
        case .unavailable: "exclamationmark.circle"
        case .ready: "checkmark.circle.fill"
        }
    }
}

/// Details can start a transfer without navigating away. Tapping the resulting
/// state opens the same destination as Home and Library.
struct DownloadButton: View {
    let item: MediaItem
    var compact = false
    @Environment(Downloads.self) private var downloads

    var body: some View {
        if let state = downloads.state(for: item) {
            NavigationLink {
                DownloadsView()
            } label: {
                action(state.title, icon: state.symbol)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("download-\(state.rawValue)-\(item.id)")
            .accessibilityHint("Open Downloads")
        } else if let reason = downloads.unsupportedReason(for: item) {
            Label(reason, systemImage: "arrow.down.circle")
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Button { downloads.start(item) } label: {
                action("Download", icon: "arrow.down.circle")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("download-\(item.id)")
            .accessibilityHint(downloads.allowsCellular ? "Use Wi-Fi or cellular" : "Wi-Fi only")
        }
        if let error = downloads.storageError {
            Text(error).font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func action(_ label: LocalizedStringKey, icon: String) -> some View {
        if compact {
            Label(label, systemImage: icon).labelStyle(.iconOnly).font(.title2)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        } else {
            Label(label, systemImage: icon).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(.white.opacity(0.10), in: Capsule())
        }
    }
}

struct DownloadsView: View {
    @Environment(Downloads.self) private var downloads
    @Environment(FamilyStyle.self) private var style
    @Environment(\.scenePhase) private var scene

    var body: some View {
        @Bindable var downloads = downloads
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 3) {
                    Toggle(isOn: $downloads.allowsCellular) {
                        Label("Download over cellular", systemImage: "antenna.radiowaves.left.and.right")
                            .font(style.typeface.font(.subheadline).weight(.semibold))
                    }
                    .tint(style.accent).frame(minHeight: 44)
                    .accessibilityIdentifier("download-cellular")
                    Text(downloads.allowsCellular
                         ? "New downloads can use your data plan."
                         : "New downloads wait for Wi-Fi.")
                        .font(style.typeface.font(.footnote)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 18))
                if let error = downloads.storageError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(style.accent)
                }
                if downloads.entries.isEmpty {
                    ContentUnavailableView {
                        Label("No downloads yet", systemImage: "arrow.down.to.line")
                    } description: {
                        Text("Open a film and tap Download to keep a copy for this profile on this device.")
                    }
                    .padding(.top, 40)
                    .accessibilityIdentifier("downloads-empty")
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text("On this device").font(style.typeface.font(.title3).bold())
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        if downloads.entries.count > 1 {
                            Text(downloads.storedBytes, format: .byteCount(style: .file))
                                .font(style.typeface.font(.footnote)).foregroundStyle(.secondary)
                        }
                    }
                    ForEach(downloads.entries) { entry in
                        DownloadRow(entry: entry)
                        if entry.id != downloads.entries.last?.id { Divider() }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(style.theme.gradient.ignoresSafeArea())
        .navigationTitle("Downloads")
        .onAppear { downloads.checkFiles() }
        .onChange(of: scene) { _, value in
            if value == .active { downloads.checkFiles() }
        }
    }
}

private struct DownloadRow: View {
    let entry: DownloadRecord
    @Environment(Archive.self) private var archive
    @Environment(Projector.self) private var projector
    @Environment(Downloads.self) private var downloads
    @Environment(FamilyStyle.self) private var style
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.verticalSizeClass) private var vertical
    @State private var removing = false

    var body: some View {
        let item = archive.items.first(where: { $0.id == entry.item.id }) ?? entry.item
        let meter = downloads.meter(for: entry)
        let wide = type.isAccessibilitySize || (vertical != .compact && downloads.entries.count == 1)
        let layout = wide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                          : AnyLayout(HStackLayout(spacing: 14))
        VStack(alignment: .leading, spacing: wide ? 18 : 12) {
            layout {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { Artwork(item: item) }
                    .overlay(alignment: .bottomLeading) {
                        if archive.fraction(item) > 0 {
                            ProgressView(value: archive.fraction(item)).tint(style.accent)
                                .accessibilityLabel("Playback progress").padding(10)
                                .background(LinearGradient(colors: [.clear, .black.opacity(0.65)],
                                                           startPoint: .top, endPoint: .bottom))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: wide ? 17 : 11, style: .continuous))
                    .frame(maxWidth: wide ? .infinity : 128)
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.title).font(style.typeface.font(wide ? .title2 : .headline).bold())
                        .fixedSize(horizontal: false, vertical: true)
                    let metadata = wide && !type.isAccessibilitySize
                        ? AnyLayout(HStackLayout(spacing: 12))
                        : AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                    metadata {
                        Label(entry.state.title, systemImage: entry.state.symbol)
                            .font(style.typeface.font(.footnote).weight(.semibold))
                            .foregroundStyle(entry.state == .ready ? style.accent : .white)
                            .accessibilityIdentifier("download-\(entry.state.rawValue)-\(item.id)")
                        if meter.bytes > 0 {
                            Text(meter.bytes, format: .byteCount(style: .file))
                                .foregroundStyle(.secondary).font(style.typeface.font(.footnote))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let failure = entry.failure {
                Text(failure.message).font(style.typeface.font(.footnote)).foregroundStyle(.secondary)
            }
            if entry.state.inFlight {
                transferProgress(meter)
            }
            HStack(spacing: 12) {
                switch entry.state {
                case .ready:
                    let position = archive.autoResume ? archive.resume(item) : 0
                    Button {
                        guard downloads.localURL(for: item) != nil else { downloads.checkFiles(); return }
                        projector.start(item, at: position)
                    } label: {
                        Label(position > 0 ? "Resume" : "Play", systemImage: "play.fill")
                            .font(style.typeface.font(.subheadline).bold())
                            .foregroundStyle(.black)
                            .padding(.horizontal, 24).padding(.vertical, 8)
                            .frame(maxWidth: wide ? .infinity : nil, minHeight: 46)
                            .background(.white, in: Capsule())
                    }
                    .accessibilityIdentifier("download-play-\(item.id)")
                    .accessibilityLabel(position > 0 ? "Resume \(item.title) offline" : "Play \(item.title) offline")
                case .downloading:
                    control("Pause", "pause.fill", "pause") { downloads.pause(item) }
                case .paused:
                    control("Resume", "arrow.down", "resume") { downloads.resume(item) }
                case .failed, .unavailable:
                    if let reason = downloads.unsupportedReason(for: item) {
                        Text(reason).foregroundStyle(.secondary).font(.footnote)
                    } else {
                        control("Retry", "arrow.clockwise", "retry") { downloads.start(item) }
                    }
                case .queued, .checking: EmptyView()
                }
                if !wide || entry.state != .ready { Spacer(minLength: 0) }
                if entry.state.inFlight {
                    control("Cancel", "xmark", "cancel") { downloads.cancel(item) }
                } else {
                    Button { removing = true } label: {
                        Image(systemName: "trash")
                            .frame(width: 44, height: 44).background(.white.opacity(0.10), in: Circle())
                    }
                    .accessibilityLabel("Remove download of \(item.title)")
                    .accessibilityIdentifier("download-remove-\(item.id)")
                }
            }
            .buttonStyle(.plain)
        }
        .alert("Remove download?", isPresented: $removing) {
            Button("Remove", role: .destructive) { downloads.remove(item) }
                .accessibilityIdentifier("download-confirm-remove")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only this profile’s offline copy of \(item.title) will be removed. The archive film will stay available.")
        }
    }

    private func control(_ title: LocalizedStringKey, _ symbol: String, _ id: String,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(style.typeface.font(.subheadline).weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(minHeight: 44).background(.white.opacity(0.10), in: Capsule())
        }
        .accessibilityIdentifier("download-\(id)-\(entry.item.id)")
    }

    @ViewBuilder private func transferProgress(_ meter: DownloadProgress) -> some View {
        if let fraction = meter.fraction, entry.state != .checking {
            ProgressView(value: fraction) {
                Text(fraction, format: .percent.precision(.fractionLength(0)))
                    .font(.footnote.monospacedDigit())
            }
            .tint(style.accent)
        } else if entry.state == .queued {
            Text(entry.cellular ? "Waiting for a connection or checking the source." : "Wi-Fi only · Checking the source.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
