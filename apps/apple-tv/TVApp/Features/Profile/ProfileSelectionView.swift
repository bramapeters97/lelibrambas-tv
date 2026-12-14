import SwiftUI

struct ProfileSelectionView: View {
    let profiles: [ViewerProfile]
    let onSelect: (ViewerProfile) -> Void

    @FocusState private var focusedProfileID: String?

    var body: some View {
        ZStack {
            // This scene is family-safe even on a locked or offline TV. Never load a
            // profile's viewing history or private frames to populate the chooser.
            TVWelcomeArt()
            VStack(spacing: 0) {
                Spacer()
                LBWordmark(size: 38)
                    .shadow(color: .black.opacity(0.52), radius: 16, y: 3)
                Text("Who’s watching?")
                    .font(LBTypography.display(size: 74, weight: .bold))
                    .tracking(-1.6)
                    .foregroundStyle(LBColor.text)
                    .shadow(color: .black.opacity(0.52), radius: 18, y: 4)
                    .padding(.top, 23)
                    .padding(.bottom, 64)
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .top, spacing: 48) {
                    ForEach(profiles) { profile in
                        ProfileButton(profile: profile) {
                            onSelect(profile)
                        }
                        .focused($focusedProfileID, equals: profile.id)
                    }
                }
                .focusSection()
            }
            .padding(.horizontal, LBSpacing.safeHorizontal)
            .padding(.bottom, 88)
        }
        .onAppear { focusedProfileID = profiles.first?.id }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-selector")
    }
}

/// A sharp central band falls away into an enlarged soft copy of the exact
/// same scene. All tonal and blur transitions are below the focusable content.
struct TVWelcomeArt: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var image = LBStudioArtwork.scenery

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let ink = Color(red: 0.008, green: 0.021, blue: 0.047)
            ZStack {
                ink
                layer(size: size, zoom: 1.16)
                    .blur(radius: 64)
                    .saturation(1.2)
                layer(size: size, zoom: 1.055)
                    .blur(radius: 15)
                    .mask(falloff(from: 0.40, to: 0.82))
                layer(size: size, zoom: 1.012)
                    .mask(falloff(from: 0.29, to: 0.63))
                    .mask {
                        EllipticalGradient(
                            stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black, location: 0.59),
                                .init(color: .black.opacity(0.66), location: 0.82),
                                .init(color: .clear, location: 1),
                            ],
                            center: UnitPoint(x: 0.5, y: 0.27),
                            endRadiusFraction: 0.60
                        )
                    }
                LinearGradient(
                    stops: [
                        .init(color: ink.opacity(0.11), location: 0),
                        .init(color: ink.opacity(0.07), location: 0.2),
                        .init(color: ink.opacity(0.22), location: 0.34),
                        .init(color: ink.opacity(0.69), location: 0.5),
                        .init(color: ink.opacity(0.88), location: 0.69),
                        .init(color: ink.opacity(reduceTransparency ? 1 : 0.93), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func layer(size: CGSize, zoom: CGFloat) -> some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
            }
        }
        .frame(width: size.width, height: size.height, alignment: .center)
        .scaleEffect(zoom)
    }

    private func falloff(from: CGFloat, to: CGFloat) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .black, location: from),
                .init(color: .black.opacity(0.84), location: from + (to - from) * 0.28),
                .init(color: .black.opacity(0.21), location: from + (to - from) * 0.7),
                .init(color: .clear, location: to),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }
}

private struct ProfileButton: View {
    let profile: ViewerProfile
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ProfileButtonLabel(profile: profile)
        }
        .buttonStyle(LBPlainButtonStyle())
        .focusEffectDisabled()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(profile.name)
        .accessibilityHint("Open this local profile")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("profile-\(profile.id)")
    }
}

private struct ProfileButtonLabel: View {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let profile: ViewerProfile

    var body: some View {
        VStack(spacing: 0) {
            ProfileAvatar(profile: profile, focused: isFocused)
            Text(profile.name)
                .font(LBTypography.title(size: 30, weight: .semibold))
                .foregroundStyle(LBColor.text)
                .padding(.top, 24)
        }
        .frame(width: 270)
        .scaleEffect(isFocused ? 1.04 : 1)
        .animation(reduceMotion ? nil : LBMotion.standard, value: isFocused)
    }
}

private struct ProfileAvatar: View {
    let profile: ViewerProfile
    let focused: Bool

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [profile.accent.opacity(0.86), LBColor.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [Color.white.opacity(0.54), profile.accent.opacity(0.2), .clear],
                center: UnitPoint(x: 0.3, y: 0.22),
                startRadius: 4,
                endRadius: 115
            )
            Circle()
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                .frame(width: 174, height: 174)
                .overlay(Circle().stroke(Color.white.opacity(0.05), lineWidth: 28))
            Text(profile.initials)
                .font(LBTypography.display(size: 74, weight: .semibold))
                .foregroundStyle(Color.white)
        }
        .frame(width: 220, height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 62, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 62, style: .continuous)
                .stroke(
                    Color.white.opacity(focused ? 1 : 0.16),
                    lineWidth: focused ? LBFocusAppearance.cardBorderWidth : 1
                )
                .padding(focused ? -8 : 0)
                .shadow(
                    color: focused ? Color.white.opacity(LBFocusAppearance.cardGlowOpacity) : .clear,
                    radius: LBFocusAppearance.cardGlowRadius
                )
        }
        .shadow(color: focused ? profile.accent.opacity(0.25) : .black.opacity(0.34), radius: focused ? 30 : 24, y: 18)
    }
}
