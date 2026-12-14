import Foundation
import LeliBrambasCore
import Observation

/// Keep family metadata out of the system backup and never publish a partial draft.
struct FamilyFile<Value: Codable> {
    let path: URL

    init(_ directory: URL, _ name: String) {
        path = directory.appending(path: "Premiere").appending(path: name)
    }

    func read() throws -> Value? {
        do { return try PropertyListDecoder().decode(Value.self, from: Data(contentsOf: path)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    func write(_ value: Value) throws {
        var folder = path.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var properties = URLResourceValues()
        properties.isExcludedFromBackup = true
        try folder.setResourceValues(properties)
        try PropertyListEncoder().encode(value).write(to: path, options: [.atomic, .completeFileProtection])
    }
}

/// A demo is an alias for an eligible film. Never persist its media or a signed URL.
struct FamilyEvent: Codable, Identifiable, Hashable {
    var id = Int.random(in: -Int.max ... -1)
    var sourceID: Int
    var title: String
    var year: Int?
    var category: String
    var description: String
    var artwork: String
    var start: Date
    var joined: Set<String> = []
    var reminders: Set<String> = []

    func released(at date: Date) -> Bool { date >= start }

    func countdown(at date: Date) -> String {
        let seconds = Int(ceil(max(0, start.timeIntervalSince(date))))
        let time = Duration.seconds(seconds % 86400).formatted(.time(
            pattern: seconds >= 3600 ? .hourMinuteSecond(padHourToLength: 2) : .minuteSecond(padMinuteToLength: 2)
        ))
        return seconds >= 86400 ? "\(seconds / 86400)d  \(time)" : time
    }

    func film(from source: MediaItem, at date: Date, local: Bool = false) -> MediaItem? {
        guard released(at: date), source.id == sourceID, sourceID > 0, source.available,
              source.priority != -1, local || source.playURL != nil else { return nil }
        return MediaItem(id: id, title: title, year: year, description: description, category: category,
                         posterURL: "stock://" + artwork, streamURL: source.streamURL,
                         createdAt: start.ISO8601Format(), durationSeconds: source.durationSeconds)
    }
}

@MainActor @Observable
final class PremiereSchedule {
    private let file: FamilyFile<[FamilyEvent]>
    private var readable = true
    private(set) var events: [FamilyEvent] = []
    private(set) var error: String?
    private let clock: () -> Date
    var now: Date { clock() }

    init(directory: URL, clock: @escaping () -> Date = { Date() }) {
        file = FamilyFile(directory, "LocalEvents-v1.plist")
        self.clock = clock
        do { events = try file.read() ?? [] }
        catch {
            readable = false
            self.error = "Local premieres couldn’t be read."
        }
    }

    func save(_ event: FamilyEvent) throws {
        guard readable else { throw CocoaError(.fileReadCorruptFile) }
        guard event.id < 0, event.sourceID > 0, event.start.timeIntervalSinceReferenceDate.isFinite,
              !event.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let next = (events.filter { $0.id != event.id } + [event]).sorted { $0.start < $1.start }
        try file.write(next)
        events = next
        error = nil
    }

    func remove(_ event: FamilyEvent) { replace(events.filter { $0.id != event.id }) }
    func clear() { replace([]) }

    private func replace(_ values: [FamilyEvent]) {
        guard readable else { return }
        do {
            try file.write(values)
            events = values
            error = nil
        } catch { self.error = "Premieres couldn’t be updated on this device." }
    }

    func spotlight(sources: Set<Int>) -> FamilyEvent? {
        let date = now
        let valid = events.filter { sources.contains($0.sourceID) }
        return valid.last { $0.released(at: date) && date.timeIntervalSince($0.start) < 60 }
            ?? valid.first { !$0.released(at: date) }
    }

    func availableFilms(from films: [MediaItem], downloaded: Set<Int> = []) -> [MediaItem] {
        let lookup = Dictionary(films.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let date = now
        return events.compactMap { event in
            guard lookup[event.id] == nil, let source = lookup[event.sourceID] else { return nil }
            return event.film(from: source, at: date, local: downloaded.contains(source.id))
        }
    }

    func toggle(_ id: Int, viewer: String, reminder: Bool) throws {
        guard var event = events.first(where: { $0.id == id }), !event.released(at: now) else { return }
        if reminder { event.reminders.formSymmetricDifference([viewer]) }
        else { event.joined.formSymmetricDifference([viewer]) }
        try save(event)
    }
}
