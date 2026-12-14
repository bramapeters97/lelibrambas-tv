import LeliBrambasCore
import SwiftUI

private struct DemoSourcePicker: View {
    @Environment(Archive.self) private var archive
    @Binding var sourceID: Int?
    @State private var term = ""

    var body: some View {
        let eligible = archive.items.filter(StudioDraft.eligible)
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose a playback source").font(.headline)
            Text("The sample will play this film. Its original stays available and no video is uploaded.")
                .font(.subheadline).foregroundStyle(.secondary)
            if eligible.isEmpty {
                ContentUnavailableView("No playable films", systemImage: "play.slash",
                                       description: Text("Refresh your archive and try again."))
            } else {
                if eligible.count > 6 {
                    TextField("Search films", text: $term).studioField().autocorrectionDisabled()
                }
                LazyVStack(spacing: 10) {
                    let films = StudioFilter(term: term).apply(to: eligible)
                    if films.isEmpty { Text("No matching films").foregroundStyle(.secondary) }
                    ForEach(films) { film in
                        let selected = sourceID == film.id
                        Button { sourceID = film.id } label: {
                            HStack {
                                AdminFilm(film: film)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(selected ? Palette.gold : .secondary)
                                    .accessibilityHidden(true)
                            }
                            .padding(9)
                            .background(.white.opacity(selected ? 0.1 : 0.035), in: RoundedRectangle(cornerRadius: 14))
                            .overlay {
                                if selected { RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.gold, lineWidth: 1.5) }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("sample-source-\(film.id)")
                    }
                }
            }
        }
    }
}

private struct EventPreview: View {
    let artwork: String
    let title: String
    let time: String

    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 65)
            Text("FAMILY PREMIERE").tracking(2.4).font(.caption2.bold())
            Text(title).font(FamilyTypeface.playfair.font(.title).bold()).foregroundStyle(Palette.gold)
            Text(time).font(.subheadline.weight(.semibold))
        }
        .multilineTextAlignment(.center)
        .padding(18).frame(maxWidth: .infinity, minHeight: 205)
        .background {
            GeometryReader { proxy in
                Image(artwork).resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .overlay(LinearGradient(colors: [.clear, .black.opacity(0.7), .black.opacity(0.96)],
                                            startPoint: .top, endPoint: .bottom))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 17))
    }
}

private struct PremiereDate: View {
    static func minute(_ date: Date) -> Date {
        Calendar.current.dateInterval(of: .minute, for: date)?.start ?? date
    }

    @Binding var date: Date
    @Environment(PremiereSchedule.self) private var schedule
    @Environment(\.timeZone) private var zone

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Local date and time").font(.headline)
            DatePicker("Premiere start", selection: Binding(
                get: { date }, set: { date = Self.minute($0) }
            ), in: schedule.now..., displayedComponents: [.date, .hourAndMinute])
                .labelsHidden().datePickerStyle(.compact).frame(minHeight: 44)
            Text(zone.identifier).font(.subheadline).foregroundStyle(.secondary)
            Button("Add 15 minutes", systemImage: "plus.circle") {
                date = Self.minute(max(date, schedule.now).addingTimeInterval(900))
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44).accessibilityIdentifier("premiere-add-time")
            if date <= schedule.now {
                Text("Choose a future time.").foregroundStyle(Palette.gold)
            }
        }
    }
}

struct AdminSample: View {
    let returnToArchive: () -> Void
    @Environment(Archive.self) private var archive
    @Environment(FamilySession.self) private var session
    @Environment(PremiereSchedule.self) private var schedule
    @Environment(\.dismiss) private var dismiss
    @State private var sourceID: Int?
    @State private var error: String?
    private let draft: StudioDraft = {
        var draft = StudioDraft()
        draft.cover = StudioCover()
        return draft
    }()

    var body: some View {
        StudioScroll {
            EventPreview(artwork: StudioScene.garden.rawValue, title: draft.title,
                         time: String(localized: "Starts 30 seconds after scheduling"))
            DemoSourcePicker(sourceID: $sourceID)
        }
        .navigationTitle("Sample premiere")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
        .studioFooter {
            Button("Schedule sample", systemImage: "timer", action: save)
                .buttonStyle(StudioAction()).disabled(sourceID == nil)
                .accessibilityIdentifier("schedule-sample")
        }
        .modifier(StudioIssue(message: $error))
    }

    private func save() {
        guard session.isAdmin,
              let source = archive.items.first(where: { $0.id == sourceID }),
              let event = draft.event(source: source, start: schedule.now.addingTimeInterval(30)) else {
            error = String(localized: "Choose an available film.")
            return
        }
        do {
            try schedule.save(event)
            returnToArchive()
            dismiss()
        } catch { self.error = String(localized: "The sample couldn’t be scheduled on this device.") }
    }
}

struct AdminReschedule: View {
    @Environment(PremiereSchedule.self) private var schedule
    @Environment(FamilySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var event: FamilyEvent
    @State private var confirming = false
    @State private var error: String?

    init(event: FamilyEvent) { _event = State(initialValue: event) }

    private var pending: Bool {
        schedule.events.contains { $0.id == event.id && !$0.released(at: schedule.now) }
    }

    var body: some View {
        StudioScroll {
            EventPreview(artwork: event.artwork, title: event.title, time: event.start.formatted())
            PremiereDate(date: $event.start)
            Button("Cancel premiere", role: .destructive) { confirming = true }
                .frame(minHeight: 44).accessibilityIdentifier("cancel-premiere")
        }
        .navigationTitle("Manage premiere")
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        .studioFooter {
            Button("Reschedule", systemImage: "calendar", action: save)
                .buttonStyle(StudioAction()).disabled(event.start <= schedule.now)
                .accessibilityIdentifier("reschedule-save")
        }
        .confirmationDialog("Cancel this local premiere?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Confirm cancellation", role: .destructive) {
                guard session.isAdmin, pending else {
                    error = String(localized: "This event is no longer pending.")
                    return
                }
                schedule.remove(event)
                if let issue = schedule.error { error = issue } else { dismiss() }
            }
            Button("Keep premiere", role: .cancel) {}
        }
        .modifier(StudioIssue(message: $error))
    }

    private func save() {
        guard session.isAdmin, pending else {
            error = String(localized: "This event is no longer pending.")
            return
        }
        guard event.start > schedule.now else {
            error = String(localized: "Choose a future start time.")
            return
        }
        do {
            try schedule.save(event)
            dismiss()
        } catch { self.error = String(localized: "The new time couldn’t be saved.") }
    }
}

private struct StudioIssue: ViewModifier {
    @Binding var message: String?
    func body(content: Content) -> some View {
        content.alert("Local demo", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }
}

struct AdminUpload: View {
    private enum Step: Int {
        case video = 1, metadata, cover, availability, review, transfer, confirmation
        var title: String {
            switch self {
            case .video: String(localized: "Sample video")
            case .metadata: String(localized: "Video details")
            case .cover: String(localized: "Artwork")
            case .availability: String(localized: "Availability")
            case .review: String(localized: "Review")
            case .transfer: String(localized: "Simulating upload")
            case .confirmation: String(localized: "Demo complete")
            }
        }
    }

    @Environment(Archive.self) private var archive
    @Environment(FamilySession.self) private var session
    @Environment(PremiereSchedule.self) private var schedule
    @Environment(\.dismiss) private var dismiss
    @State private var step: Step
    @State private var draft = StudioDraft()
    @State private var sourceID: Int?
    @State private var scheduled: Bool
    @State private var date = PremiereDate.minute(Date().addingTimeInterval(3600))
    @State private var error: String?
    @State private var progress = 0.0

    init(selected: MediaItem? = nil) {
        _sourceID = State(initialValue: selected?.id)
        _scheduled = State(initialValue: selected != nil)
        _step = State(initialValue: selected == nil ? .video : .metadata)
    }

    private var source: MediaItem? {
        archive.items.first { $0.id == sourceID && StudioDraft.eligible($0) }
    }

    private var valid: Bool {
        switch step {
        case .video: source != nil
        case .metadata: draft.issue == nil
        case .cover: draft.cover != nil
        case .availability: !scheduled || date > schedule.now
        default: true
        }
    }

    var body: some View {
        StudioScroll {
            if step.rawValue <= Step.review.rawValue {
                ProgressView(value: Double(step.rawValue), total: 5)
                    .accessibilityLabel("Step \(step.rawValue) of 5")
            }
            contents
        }
        .id(step)
        .navigationTitle(step.title)
        .toolbar {
            if step != .confirmation {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("upload-cancel")
                }
            }
        }
        .studioFooter { controls }
        .modifier(StudioIssue(message: $error))
    }

    @ViewBuilder private var contents: some View {
        switch step {
        case .video:
            Text("Upload video").font(.title.bold())
            Text("This local demo creates a sample entry shared by the profiles on this device.")
                .foregroundStyle(.secondary)
            DemoSourcePicker(sourceID: $sourceID)
        case .metadata:
            StudioFields(draft: $draft)
        case .cover:
            Text("Choose a scene for your video.").font(.headline)
            StudioCoverLink(draft: $draft)
        case .availability:
            availability(false, "Publish now")
            availability(true, "Schedule premiere")
            if scheduled { PremiereDate(date: $date) }
            Text("This demo only changes the local schedule.").font(.subheadline).foregroundStyle(.secondary)
        case .review:
            review
        case .transfer:
            ProgressView("Simulating transfer…", value: progress)
            Text("No files leave this device.").foregroundStyle(.secondary)
                .task { await simulate() }
        case .confirmation:
            Label(scheduled ? "Premiere scheduled" : "Sample published", systemImage: "checkmark.circle.fill")
                .font(.title2.bold()).foregroundStyle(Palette.gold)
            review
        }
    }

    private func availability(_ isScheduled: Bool, _ label: LocalizedStringKey) -> some View {
        let chosen = scheduled == isScheduled
        return Button {
            scheduled = isScheduled
        } label: {
            HStack {
                Text(label)
                Spacer()
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(Palette.gold)
            }
            .font(.headline).padding(15)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                if chosen { RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.gold, lineWidth: 1.5) }
            }
        }
        .buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier(isScheduled ? "upload-schedule" : "upload-now")
    }

    @ViewBuilder private var review: some View {
        if let cover = draft.cover {
            if scheduled {
                EventPreview(artwork: cover.scene.rawValue, title: draft.cleanTitle,
                             time: date.formatted(.dateTime.day().month().year().hour().minute().timeZone()))
            } else {
                StudioArtwork(cover: cover, title: draft.cleanTitle, year: draft.year)
            }
        }
        VStack(alignment: .leading, spacing: 7) {
            Text(draft.cleanTitle).font(.title2.bold())
            Text([draft.cleanCategory, draft.year].filter { !$0.isEmpty }.joined(separator: " · "))
                .foregroundStyle(Palette.gold)
            Text(draft.description)
            Divider()
            LabeledContent("Plays", value: source?.title ?? String(localized: "Unavailable"))
            Text("Local demo · No files are sent or changed.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var controls: some View {
        if step == .confirmation {
            Button("Done") { dismiss() }.buttonStyle(StudioAction()).accessibilityIdentifier("upload-done")
        } else if step != .transfer {
            HStack(spacing: 16) {
                if step != .video {
                    Button("Back") { step = Step(rawValue: step.rawValue - 1) ?? .video }
                        .frame(minWidth: 56, minHeight: 44)
                }
                Button(step == .review ? (scheduled ? "Schedule premiere" : "Publish now") : "Continue") {
                    step = Step(rawValue: step.rawValue + 1) ?? .review
                }
                .buttonStyle(StudioAction()).disabled(!valid)
                .accessibilityIdentifier(step == .review ? "upload-confirm" : "upload-continue")
            }
        }
    }

    /// The animated transfer is demonstration-only. The sole write is a protected
    /// local event containing the source identifier, metadata and stock asset name.
    private func simulate() async {
        progress = 0
        for index in 1...12 {
            do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
            progress = Double(index) / 12
        }
        guard !Task.isCancelled, session.isAdmin else { return }
        guard let source, let event = draft.event(source: source, start: scheduled ? date : schedule.now) else {
            step = .video
            error = String(localized: "Please choose an available film.")
            return
        }
        guard !scheduled || date > schedule.now else {
            step = .availability
            error = String(localized: "Choose a future start time.")
            return
        }
        do {
            try schedule.save(event)
            step = .confirmation
        } catch {
            step = .review
            self.error = String(localized: "The local demo couldn’t be saved. Check storage and try again.")
        }
    }
}
