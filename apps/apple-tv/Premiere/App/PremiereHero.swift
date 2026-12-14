import SwiftUI
import LeliBrambasCore

struct PremiereHero: View {
    @Environment(PremiereSchedule.self) private var schedule
    @Environment(FamilySession.self) private var session
    @Environment(Archive.self) private var archive
    @Environment(Projector.self) private var projector
    @Environment(\.dynamicTypeSize) private var size
    let event: FamilyEvent
    let height: CGFloat

    var body: some View {
        let people = session.profiles.filter { event.joined.contains($0.id) }
        VStack(spacing: 10) {
            Spacer(minLength: 80)
            Text(event.title)
                .font(FamilyTypeface.playfair.font(size: 41, relativeTo: .largeTitle).weight(.bold))
                .foregroundStyle(LinearGradient(colors: [.white, Palette.gold, .init(red: 0.94, green: 0.66, blue: 0.30)],
                                                startPoint: .top, endPoint: .bottom))
                .shadow(color: .black, radius: 5, y: 1)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Rectangle().frame(height: 1)
                Text("FAMILY PREMIERE").tracking(2.4).font(.caption2.bold())
                    .fixedSize(horizontal: true, vertical: false)
                Rectangle().frame(height: 1)
            }.foregroundStyle(Palette.gold).padding(.horizontal, 10)
            Text(event.start.formatted(date: .abbreviated, time: .standard))
                .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.9))
            if !people.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 7) {
                        ForEach(people) { person in
                            ProfileBadge(profile: person, side: 34).clipShape(Circle())
                                .overlay(Circle().strokeBorder(Palette.gold))
                                .accessibilityHidden(false)
                                .accessibilityLabel("\(person.name) joined")
                        }
                    }
                }
                .defaultScrollAnchor(.center, for: .alignment)
                .scrollIndicators(.hidden)
            }
            if let film = archive.items.first(where: { $0.id == event.id }), event.released(at: schedule.now) {
                Button {
                    projector.start(film, at: 0)
                } label: { action("Play now", "play.fill", primary: true) }
                .accessibilityIdentifier("premiere-play")
            } else if let viewer = session.current {
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    Label(event.countdown(at: tick.date), systemImage: "clock")
                        .font(.title2.bold().monospacedDigit()).foregroundStyle(.white)
                        .accessibilityIdentifier("premiere-countdown")
                }
                let joined = event.joined.contains(viewer.id)
                let later = event.reminders.contains(viewer.id)
                let layout = size > .large ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Button { respond(viewer.id, reminder: false) } label: {
                        action(joined ? "Joined" : "Join premiere", joined ? "checkmark" : "person.badge.plus", primary: true)
                    }.accessibilityIdentifier("premiere-join")
                    Button { respond(viewer.id, reminder: true) } label: {
                        action(later ? "Saved" : "Watch later", later ? "bookmark.fill" : "bookmark", primary: false)
                    }.accessibilityIdentifier("premiere-later")
                }.sensoryFeedback(.selection, trigger: joined)
            }
        }
        .buttonStyle(.plain)
        .padding(14).frame(maxWidth: .infinity, minHeight: height)
        .multilineTextAlignment(.center)
        .background {
            GeometryReader { geo in
                Image(event.artwork).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height).clipped()
            }
            LinearGradient(colors: [.clear, .black.opacity(0.15), .black.opacity(0.82), .black.opacity(0.96)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipShape(.rect(cornerRadius: 19))
        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(Palette.gold.opacity(0.35)) }
        .padding(.horizontal, 18)
    }

    private func action(_ label: LocalizedStringKey, _ symbol: String, primary: Bool) -> some View {
        Label(label, systemImage: symbol).font(.subheadline.bold()).minimumScaleFactor(0.86)
            .padding(.horizontal, 5).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(primary ? .black : .white)
            .background(primary ? .white : Color(white: 0.20), in: Capsule())
    }

    private func respond(_ id: String, reminder: Bool) {
        do { try schedule.toggle(event.id, viewer: id, reminder: reminder) }
        catch { session.error = "Unable to save your premiere choice." }
    }
}
