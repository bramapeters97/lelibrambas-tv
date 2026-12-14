import SwiftUI

struct ProfileBadge: View {
    let profile: LocalProfile
    let side: CGFloat

    static let swatches = ["#70D8FF", "#8275FF", "#E9C778", "#D77999", "#5DD8B2", "#DB724A"]
    static func shade(_ hex: String) -> Color {
        switch hex {
        case "#70D8FF": Color(red: 0.02, green: 0.53, blue: 0.88)
        case "#8275FF": Color(red: 0.42, green: 0.28, blue: 0.84)
        case "#E9C778": Color(red: 0.87, green: 0.53, blue: 0.15)
        case "#D77999": Color(red: 0.86, green: 0.28, blue: 0.51)
        case "#5DD8B2": Color(red: 0.02, green: 0.59, blue: 0.52)
        default: Color(red: 0.89, green: 0.32, blue: 0.13)
        }
    }

    var body: some View {
        let color = Self.shade(profile.accentHex)
        let shape = RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
        ZStack {
            LinearGradient(colors: [color, color.mix(with: .black, by: 0.67)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.35), .clear], center: .topLeading, startRadius: 0, endRadius: side)
            if profile.display != .symbol {
                Text(profile.initials)
                    .font(.system(size: side * 0.39, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.52).padding(.horizontal, side * 0.04)
                    .offset(y: profile.display == .both ? -side * 0.09 : 0)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            }
            if profile.display != .initials {
                GoldMark(symbol: profile.symbol).frame(width: side * (profile.display == .both ? 0.32 : 0.72))
                    .offset(y: profile.display == .both ? side * 0.23 : 0)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.20)))
        .accessibilityHidden(true)
    }
}

struct ViewerChooser: View {
    @Environment(FamilySession.self) private var session
    @Environment(FamilyStyle.self) private var style
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.horizontalSizeClass) private var horizontal
    @State private var editing = false
    @State private var draft: LocalProfile?
    let onSelect: (ViewerProfile) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
            let height = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            let wide = width > height && !size.isAccessibilitySize
            let poster = max(270, min(height * 0.65, height - 271))
            ScrollView {
                if wide {
                    HStack(alignment: .center, spacing: 10) {
                        title.frame(maxWidth: .infinity)
                            .padding(.top, height * (height > 500 ? 0.47 : 0.23))
                        VStack(spacing: 0) {
                            prompt
                            roster(min(width * 0.5, 460))
                        }
                        .frame(width: min(width * 0.51, 484))
                    }
                    .padding(.leading, max(22, geo.safeAreaInsets.leading))
                    .padding(.trailing, max(16, geo.safeAreaInsets.trailing))
                    .padding(.top, max(14, geo.safeAreaInsets.top))
                    .padding(.bottom, max(14, geo.safeAreaInsets.bottom))
                    .frame(minHeight: height)
                } else {
                    VStack(spacing: 0) {
                        title.padding(.top, geo.safeAreaInsets.top + 16)
                            .frame(maxWidth: .infinity, minHeight: poster, alignment: .bottom)
                        prompt.padding(.top, 24)
                        roster(geo.size.width)
                    }
                    .padding(.bottom, max(36, geo.safeAreaInsets.bottom + 14))
                }
            }
            .frame(width: width, height: height)
            .multilineTextAlignment(.center)
            .scrollBounceBehavior(.basedOnSize)
            .background {
                style.theme.gradient
                if let cover = session.cover {
                    Artwork(item: cover, useBackdrop: true, arrival: true)
                } else {
                    RadialGradient(colors: [style.theme.glow, .black], center: .top, startRadius: 0, endRadius: height)
                }
            }
            .ignoresSafeArea()
            .accessibilityIdentifier("profile-selector")
        }
        .sheet(item: $draft, onDismiss: { editing = false }) { profile in
            ProfileEditor(profile: profile)
        }
    }

    private var title: some View {
        VStack(spacing: 9) {
            if let cover = session.cover {
                GoldMark(symbol: style.options.logo).frame(width: horizontal == .regular ? 55 : 42, height: horizontal == .regular ? 61 : 46)
                Text(cover.title).font(style.typeface.font(size: horizontal == .regular ? 46 : 37, relativeTo: .title).bold())
                    .tracking(-0.9).minimumScaleFactor(0.78)
                    .fixedSize(horizontal: false, vertical: true)
                Text(cover.details).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.84))
            } else {
                Wordmark()
                if style.options.showTagline { Text(style.options.tagline).font(.subheadline) }
            }
        }
        .shadow(color: .black.opacity(0.75), radius: 7, y: 2)
        .padding(.horizontal, 22)
    }

    private var prompt: some View {
        Text(editing ? "Choose a profile to edit" : "Who’s watching?")
            .font(style.typeface.font(.callout).weight(.medium))
            .foregroundStyle(.white.opacity(0.84))
            .padding(.bottom, 16)
            .accessibilityAddTraits(.isHeader)
    }

    private func roster(_ width: CGFloat) -> some View {
        let large = size.isAccessibilitySize
        let side = large ? 86 : max(56, min(horizontal == .regular ? 113 : 91, width * 0.211))
        return VStack(spacing: 22) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: large ? 1 : 3),
                      spacing: 22) {
                ForEach(session.profiles) { profile in
                    Button {
                        if editing { draft = profile } else { onSelect(profile.viewer) }
                    } label: {
                        VStack(spacing: 10) {
                            ProfileBadge(profile: profile, side: side)
                                .shadow(color: .black.opacity(0.34), radius: 10, y: 6)
                                .overlay {
                                    if editing {
                                        Image(systemName: "pencil").font(.title2.bold()).padding(10)
                                            .background(.black.opacity(0.74), in: Circle())
                                    }
                                }
                            Text(profile.name).font(style.typeface.font(.subheadline).weight(.semibold))
                                .minimumScaleFactor(0.81).fixedSize(horizontal: false, vertical: true)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(profile.name)
                    .accessibilityHint(editing ? "Edit this profile" : "Open this local profile")
                    .accessibilityIdentifier("profile-\(profile.id)")
                }
            }
            let layout = large ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 14))
            layout {
                if !editing {
                    Button { draft = LocalProfile() } label: { Label("Add", systemImage: "plus") }
                        .accessibilityIdentifier("profile-add")
                }
                Button { editing.toggle() } label: {
                    Label(editing ? "Done" : "Edit", systemImage: editing ? "checkmark" : "pencil")
                }
                .accessibilityIdentifier("profile-edit")
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).tint(.white)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: 480).frame(maxWidth: .infinity)
    }
}

struct ProfileEditor: View {
    @State var profile: LocalProfile
    @Environment(FamilySession.self) private var session
    @Environment(FamilyStyle.self) private var style
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var error = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ProfileBadge(profile: profile, side: 116).frame(maxWidth: .infinity).padding(.vertical, 8)
                    Group {
                        TextField("Display name", text: $profile.name)
                            .textInputAutocapitalization(.words).accessibilityIdentifier("profile-name")
                            .onChange(of: profile.name) { _, value in profile.name = String(value.prefix(40)) }
                        TextField("Two initials", text: $profile.initials)
                            .textInputAutocapitalization(.characters).accessibilityIdentifier("profile-initials")
                            .onChange(of: profile.initials) { _, value in profile.initials = String(value.prefix(2)) }
                    }
                    .autocorrectionDisabled().padding(.horizontal, 16).frame(minHeight: 52)
                    .background(.white.opacity(0.075), in: .rect(cornerRadius: 14))
                    if !profile.valid {
                        Text("Use a display name and exactly two letters for initials.")
                            .foregroundStyle(.secondary).font(.footnote)
                    }
                    Text("Colour").font(.headline)
                    HStack(spacing: 4) {
                        ForEach(ProfileBadge.swatches, id: \.self) { hex in
                            let selected = hex == profile.accentHex
                            Button { profile.accentHex = hex } label: {
                                Circle().fill(ProfileBadge.shade(hex).gradient).padding(5)
                                    .overlay { if selected { Circle().strokeBorder(.white, lineWidth: 2) } }
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(["Sky", "Iris", "Honey", "Rose", "Jade", "Coral"][ProfileBadge.swatches.firstIndex(of: hex) ?? 0])
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Picker("Avatar", selection: $profile.display) {
                        ForEach(LocalProfile.Display.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }.pickerStyle(.segmented).frame(minHeight: 44)
                    if profile.display != .initials { GoldPicker(symbol: $profile.symbol) }
                }.padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(style.theme.gradient.ignoresSafeArea())
            .navigationTitle(session.profiles.contains { $0.id == profile.id } ? "Edit profile" : "Add profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do { try session.save(profile); dismiss() } catch { self.error = true }
                    }.disabled(!profile.valid).accessibilityIdentifier("profile-save")
                }
            }
            .alert("Couldn’t save this profile. Check storage and try again.", isPresented: $error) { Button("OK") {} }
        }.shieldWhenInactive(phase != .active)
    }
}

struct FamilyRoles: View {
    @Environment(FamilySession.self) private var session
    var body: some View {
        if session.isAdmin {
            List {
                Section {
                    ForEach(session.profiles) { profile in
                        Toggle(isOn: Binding(get: { profile.admin }, set: { value in
                            do { try session.setAdmin(value, id: profile.id) }
                            catch { session.error = "Unable to update this role." }
                        })) {
                            HStack {
                                ProfileBadge(profile: profile, side: 42)
                                VStack(alignment: .leading) {
                                    Text(profile.name)
                                    Text(profile.admin ? "Admin" : "Viewer").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(profile.admin && session.profiles.filter(\.admin).count == 1)
                    }
                } footer: {
                    Text("Keep at least one admin. Roles only change the controls on this device. Anyone can choose a profile.")
                }
            }.navigationTitle("Family roles")
        } else { ContentUnavailableView("Admin only", systemImage: "lock") }
    }
}
