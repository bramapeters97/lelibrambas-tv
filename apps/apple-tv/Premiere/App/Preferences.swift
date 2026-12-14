import SwiftUI
import LeliBrambasCore

struct Preferences: View {
    let switchProfile: () -> Void
    @Environment(FamilyStyle.self) private var style

    var body: some View {
        NavigationStack {
            AppearanceEditor(style: style, switchProfile: switchProfile)
        }
        .preferredColorScheme(.dark)
    }
}

struct SettingsProfile: View {
    let switchProfile: () -> Void
    let hasDraft: Bool
    @Environment(FamilySession.self) private var session
    @State private var confirmingSwitch = false

    var body: some View {
        if let profile = session.current {
            Button {
                if hasDraft { confirmingSwitch = true } else { switchProfile() }
            } label: {
                HStack(spacing: 12) {
                    ProfileBadge(profile: profile, side: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name).font(.headline).foregroundStyle(.white)
                        Text("Switch profile").font(.subheadline)
                    }
                    Spacer()
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .padding(14).contentShape(Rectangle())
                .background(.black.opacity(0.22), in: .rect(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.1)) }
            }
            .accessibilityIdentifier("switch-profile")
            .confirmationDialog("Discard customization changes and switch profiles?",
                                isPresented: $confirmingSwitch, titleVisibility: .visible) {
                Button("Discard and switch", role: .destructive, action: switchProfile)
                Button("Keep editing", role: .cancel) {}
            }
        }
    }
}

struct DevicePreferences: View {
    @Environment(Archive.self) private var archive
    @State private var removal: Removal?
    private enum Removal: String, Identifiable {
        case history = "Clear viewing history", favourites = "Clear favourites"
        var id: String { rawValue }
    }

    private var version: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    private func group<Content: View>(_ title: LocalizedStringKey, icon: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.title3.bold()).labelStyle(SettingsHeading())
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.white.opacity(0.055), in: .rect(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.09)) }
        }
    }

    var body: some View {
        @Bindable var archive = archive
        VStack(alignment: .leading, spacing: 26) {
            group("Playback", icon: "play.rectangle") {
                Toggle("Resume automatically", isOn: $archive.autoResume).frame(minHeight: 44)
                Divider()
                Toggle("Stream over cellular", isOn: $archive.useCellular).frame(minHeight: 44)
                Text("With cellular streaming off, only downloads play without Wi-Fi. Browsing the archive can still use mobile data.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
            }
            group("Privacy", icon: "lock") {
                Toggle("Save viewing history", isOn: $archive.recordsHistory)
                    .frame(minHeight: 44).accessibilityIdentifier("save-history")
                Divider()
                Toggle("Hide in app switcher", isOn: $archive.privacyScreen).frame(minHeight: 44)
                Text("History and favourites are separate for each profile on this device. Turning off history stops saving new progress.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
            }
            group("On this device", icon: "internaldrive") {
                Button("Clear viewing history", role: .destructive) { removal = .history }
                    .frame(minHeight: 44).accessibilityIdentifier("clear-history")
                Divider()
                Button("Clear favourites", role: .destructive) { removal = .favourites }
                    .frame(minHeight: 44).accessibilityIdentifier("clear-favourites")
            }
            group("About", icon: "info.circle") {
                HStack(spacing: 12) {
                    GoldMark(symbol: .ribbon).frame(width: 36, height: 40).accessibilityHidden(true)
                    LabeledContent(CinemaBrand.name, value: version)
                }
                Divider()
                NavigationLink {
                    List {
                        Section {
                            VStack(spacing: 12) {
                                GoldMark(symbol: .ribbon).frame(width: 88, height: 96).accessibilityHidden(true)
                                Text(CinemaBrand.name).font(.title2.weight(.semibold))
                                Text(version).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity).padding(.vertical, 16)
                        }.listRowBackground(Color.clear)
                        Section("Your archive") {
                            Text("Films, descriptions and artwork come from the family catalogue. The app streams films on demand through the archive’s video provider.")
                            Text("Anyone with access to this device can choose any profile. The family name, header photo, colours and typeface stay on this device and are shared across its profiles.")
                        }
                        Section("Your library") {
                            Text("Your library keeps film identifiers, positions and preferences. Saved films and recent categories guide your recommendations. Offline copies also include the video, title and cover. You can remove a copy in Downloads.")
                            Text("The catalogue, artwork and video services receive requests when you browse or play films. The app includes no advertising or analytics SDKs.")
                        }
                    }
                    .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
                } label: {
                    HStack {
                        Text("About this archive")
                        Spacer()
                        Image(systemName: "chevron.right").font(.subheadline.weight(.semibold))
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }
        .alert(item: $removal) { choice in
            Alert(title: Text("\(choice.rawValue)?"),
                  message: Text(choice == .history
                                ? "This removes saved positions and history for this profile on this device."
                                : "This removes all favourites for this profile on this device."),
                  primaryButton: .destructive(Text("Clear")) {
                      if choice == .history { archive.clearHistory() } else { archive.clearFavourites() }
                  }, secondaryButton: .cancel())
        }
    }
}

struct SettingsHeading: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon.foregroundStyle(.tint).frame(width: 24)
            configuration.title
        }
    }
}
