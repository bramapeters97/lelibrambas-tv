import LeliBrambasCore
import SwiftUI

struct SettingsView: View {
    @State private var saved = TVIntroOptions.load()
    @State private var draft = TVIntroOptions.load()
    @State private var choosing = false
    @State private var previewing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 46) {
            Text("Settings")
                .font(LBTypography.display(size: 66))
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 44) {
                VStack(alignment: .leading, spacing: 25) {
                    Text("Theme")
                        .font(LBTypography.title(size: 34))
                    soundtrack
                    LBSecondaryButton {
                        draft.enabled.toggle()
                    } label: {
                        HStack {
                            Text("Play intro at launch")
                            Spacer()
                            Text(draft.enabled ? "On" : "Off")
                                .foregroundStyle(LBColor.gold)
                        }
                        .frame(height: 74)
                    }
                    .accessibilityIdentifier("settings-intro")
                    HStack(spacing: 18) {
                        LBSecondaryButton {
                            previewing = true
                        } label: {
                            Label("Preview intro", systemImage: "play.fill")
                        }
                        .accessibilityIdentifier("settings-preview")
                        LBSecondaryButton {
                            draft = TVIntroOptions()
                        } label: {
                            Text("Reset")
                        }
                        .accessibilityIdentifier("settings-reset")
                        Spacer()
                        LBSecondaryButton {
                            draft = saved
                        } label: {
                            Text("Cancel")
                        }
                        .accessibilityIdentifier("settings-cancel")
                        LBPrimaryButton {
                            draft.save()
                            saved = draft
                        } label: {
                            Text("Save")
                        }
                        .accessibilityIdentifier("settings-save")
                    }
                    .padding(.top, 14)
                    if saved != draft {
                        Text("Unsaved changes")
                            .font(LBTypography.caption(size: 22))
                            .foregroundStyle(LBColor.gold)
                            .accessibilityIdentifier("settings-dirty")
                    }
                }
                .frame(maxWidth: 805, alignment: .leading)
                .focusSection()
                about
            }
        }
        .frame(maxWidth: 1540, alignment: .leading)
        // The focused navigation rail expands without reserving layout width.
        .padding(.leading, LBLayout.navigationFocusedItemWidth - LBLayout.navigationWidth + 32)
        .padding(.trailing, 22)
        .padding(.vertical, 84)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(LBColor.text)
        .background {
            RadialGradient(colors: [LBColor.surface, LBColor.canvas], center: .topTrailing, startRadius: 10, endRadius: 1700)
                .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $choosing) {
            TVSoundtrackPicker(selected: $draft.score)
        }
        .fullScreenCover(isPresented: $previewing) {
            IntroSplashView(score: draft.score) { previewing = false }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings-screen")
    }

    private var soundtrack: some View {
        Button {
            choosing = true
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Text("Intro soundtrack")
                    .font(LBTypography.title(size: 30))
                Text("Choose the sound of your cinema.")
                    .font(LBTypography.body(size: 23))
                    .foregroundStyle(LBColor.textSecondary)
                HStack(spacing: 15) {
                    Image(systemName: draft.score == .silent ? "speaker.slash.fill" : "waveform")
                    Text(draft.score.title)
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(LBTypography.title(size: 25))
                .foregroundStyle(LBColor.gold)
                .padding(.top, 18)
            }
            .padding(32)
            .background(LBColor.surfaceRaised.opacity(0.76))
        }
        .buttonStyle(TVScoreButtonStyle(chosen: false))
        .focusEffectDisabled()
        .accessibilityLabel("Intro soundtrack, \(draft.score.title)")
        .accessibilityIdentifier("settings-score")
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 0) {
            TVWelcomeArt()
                .frame(height: 330)
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    LBWordmark(size: 42)
                        .padding(34)
                }
            aboutRow("Application", value: "\(CinemaBrand.name) for Apple TV")
            aboutRow("Version", value: versionLabel)
            aboutRow("Content", value: "Live Cloudflare catalogue")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LBColor.surface.opacity(0.9))
        .clipShape(RoundedRectangle(cornerRadius: LBRadius.large, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: LBRadius.large, style: .continuous)
                .stroke(LBColor.text.opacity(0.12), lineWidth: 1)
        }
    }

    private func aboutRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(LBColor.textSecondary)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
        }
        .font(LBTypography.body(size: 23))
        .padding(.horizontal, 32)
        .padding(.vertical, 22)
    }

    private var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "\(version) (\(build))"
    }
}
