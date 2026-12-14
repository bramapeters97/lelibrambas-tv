import Foundation
import LeliBrambasCore
import Observation
import SwiftUI

/// A channel keeps its clock when the viewer leaves, even after a reboot.
/// No private stream address, artwork or viewing history is stored here.
struct TVChannel: Codable, Equatable, Identifiable {
    enum Source: Codable, Equatable {
        case family
        case collection(String)
        case playlist
    }

    var id = UUID()
    var name: String
    var source: Source
    var filmIDs: [Int]
    let anchor: Date
    var curated = false

    var subtitle: LocalizedStringKey {
        switch source {
        case .family: "A little of every collection."
        case .collection(let name): "From \(name)"
        case .playlist: "Your own programme, on a loop."
        }
    }

    mutating func update(with films: [MediaItem], authoritative: Bool) {
        let eligible: [Int]
        switch source {
        case .family: eligible = films.map(\.id)
        case .collection(let name): eligible = films.filter { $0.category == name }.map(\.id)
        case .playlist: return  // retain temporarily missing IDs, filter when tuning
        }
        let existing = Set(filmIDs)
        // Downloaded films form a partial catalogue on cold launch. Only a
        // complete response can remove remembered IDs or alter their order.
        if authoritative {
            let valid = Set(eligible)
            filmIDs.removeAll { !valid.contains($0) }
        }
        filmIDs.append(contentsOf: eligible.filter { !existing.contains($0) })
    }
}

/// Date-based rather than a repeating timer. A half-open interval assigns an
/// exact boundary to the next film. Each slot is unique even on a one-film loop.
struct ChannelClock {
    struct Slot: Equatable {
        let id: Int
        let start: Date
        let duration: Double
        var end: Date { start.addingTimeInterval(duration) }
        func offset(at now: Date) -> Double { max(0, min(duration, now.timeIntervalSince(start))) }
    }

    static func valid(_ duration: Double) -> Bool {
        duration.isFinite && duration >= 0.1 && duration <= 8_640_000
    }

    static func programme(anchor: Date, ids: [Int], durations: [Int: Double], at now: Date) -> [Slot] {
        let lengths = ids.compactMap { id -> (Int, Double)? in
            guard let seconds = durations[id], valid(seconds) else { return nil }
            return (id, seconds)
        }
        let period = lengths.reduce(0) { $0 + $1.1 }
        let elapsed = now.timeIntervalSince(anchor)
        guard elapsed.isFinite, period.isFinite, period > 0 else { return [] }
        var offset = elapsed.truncatingRemainder(dividingBy: period)
        if offset < 0 { offset += period }
        for (index, row) in lengths.enumerated() {
            if offset < row.1 {
                var start = now.addingTimeInterval(-offset)
                return (0..<(lengths.count == 1 ? 1 : 3)).map { advance in
                    let (id, duration) = lengths[(index + advance) % lengths.count]
                    defer { start.addTimeInterval(duration) }
                    return Slot(id: id, start: start, duration: duration)
                }
            }
            offset -= row.1
        }
        return []
    }
}

@MainActor
@Observable
final class ChannelStore {
    private struct Lineup: Codable, Equatable {
        var channels: [TVChannel] = []
        var selected: UUID?
    }
    private var lineup = Lineup()
    private var authoritative = false
    private let file: FamilyFile<Lineup>
    private let now: () -> Date
    private(set) var films: [MediaItem] = []
    private(set) var byID: [Int: MediaItem] = [:]
    var error: String?

    init(directory: URL, now: @escaping () -> Date = Date.init) {
        self.now = now
        file = FamilyFile(directory, "Channels-v1.plist")
        do {
            lineup = try file.read() ?? Lineup()
        } catch {
            self.error = "Your channels couldn’t be read. Try reopening the archive."
        }
    }

    var channels: [TVChannel] {
        lineup.channels.filter {
            !$0.curated || $0.filmIDs.contains(where: { byID[$0] != nil })
        }
    }

    var current: TVChannel? {
        channels.first { $0.id == lineup.selected } ?? channels.first
    }

    func sync(_ eligible: [MediaItem], authoritative: Bool = true) {
        if films == eligible && self.authoritative == authoritative { return }
        self.authoritative = authoritative
        films = eligible
        byID = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, $0) })
        let before = lineup
        let anchor = Calendar.current.startOfDay(for: now())
        if lineup.channels.isEmpty, !eligible.isEmpty {
            lineup.channels.append(TVChannel(name: String(localized: "Family TV"), source: .family,
                                             filmIDs: [], anchor: anchor, curated: true))
        }
        for section in CatalogOrganizer.sectionsPreservingItemOrder(from: eligible) {
            let source = TVChannel.Source.collection(section.title)
            if !lineup.channels.contains(where: { $0.curated && $0.source == source }) {
                lineup.channels.append(TVChannel(name: section.title, source: source,
                                                 filmIDs: [], anchor: anchor, curated: true))
            }
        }
        for i in lineup.channels.indices { lineup.channels[i].update(with: eligible, authoritative: authoritative) }
        if lineup.selected == nil { lineup.selected = current?.id }
        if before != lineup { persist() }
    }

    func tune(_ id: UUID) {
        guard id != lineup.selected, channels.contains(where: { $0.id == id }) else { return }
        lineup.selected = id
        persist()
    }

    func step(_ delta: Int, curatedOnly: Bool = false) {
        let available = channels.filter {
            (!curatedOnly || $0.curated) && $0.filmIDs.contains(where: { byID[$0] != nil })
        }
        guard !available.isEmpty else { return }
        let index = available.firstIndex { $0.id == current?.id } ?? (delta > 0 ? -1 : 0)
        tune(available[(index + delta + available.count) % available.count].id)
    }

    func save(_ draft: TVChannel) {
        var channel = draft
        channel.name = String(channel.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
        guard !channel.name.isEmpty else { return }
        let changedSource = lineup.channels.first(where: { $0.id == draft.id })?.source != draft.source
        channel.update(with: films, authoritative: authoritative || changedSource)
        if let position = lineup.channels.firstIndex(where: { $0.id == draft.id }) {
            lineup.channels[position] = channel
        } else {
            lineup.channels.append(channel)
        }
        lineup.selected = channel.id
        persist()
    }

    func delete(_ id: UUID) {
        lineup.channels.removeAll { $0.id == id && !$0.curated }
        if !lineup.channels.contains(where: { $0.id == lineup.selected }) { lineup.selected = nil }
        persist()
    }

    func move(from indices: IndexSet, to position: Int) {
        var visible = channels
        let ids = Set(visible.map(\.id))
        visible.move(fromOffsets: indices, toOffset: position)
        lineup.channels = visible + lineup.channels.filter { !ids.contains($0.id) }
        persist()
    }

    private func persist() {
        do {
            try file.write(lineup)
        } catch {
            self.error = "Your channel changes couldn’t be saved. Check available storage."
        }
    }
}
