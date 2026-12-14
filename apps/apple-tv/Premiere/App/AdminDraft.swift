import LeliBrambasCore
import SwiftUI

/// The five generated scenes from the original MyPremiereCore demonstration.
/// Only these asset names are carried from the cover workshop into a local event.
enum StudioScene: String, CaseIterable {
    case lake = "StockLake", garden = "StockGarden", coast = "StockCoast"
    case mountains = "StockMountains", cinema = "StockCinema"

    var name: String {
        switch self {
        case .lake: String(localized: "Golden lake")
        case .garden: String(localized: "Garden party")
        case .coast: String(localized: "Coastal sunset")
        case .mountains: String(localized: "Alpine dusk")
        case .cinema: String(localized: "Home cinema")
        }
    }

    /// Match local scenes to a short brief and cycle through alternatives on repeat.
    static func suggest(keywords: [String], description: String, variation: Int) -> StudioScene {
        let prompt = ([description] + keywords).joined(separator: " ").lowercased()
        let tags: [(StudioScene, [String])] = [
            (.garden, ["garden", "party", "wedding", "flower", "birthday", "celebration"]),
            (.coast, ["ocean", "coast", "beach", "sea", "sand", "waves"]),
            (.mountains, ["snow", "peak", "alpine", "mountain", "winter", "ski"]),
            (.cinema, ["cinema", "film", "room", "home", "movie", "indoor"]),
            (.lake, ["lake", "boat", "gold", "summer", "sail", "village"])
        ]
        let match = tags.first { $0.1.contains(where: prompt.contains) }?.0 ?? .lake
        let first = allCases.firstIndex(of: match) ?? 0
        return allCases[(first + variation % allCases.count) % allCases.count]
    }
}

struct StudioCover: Equatable {
    enum Source: String, CaseIterable { case frame, photo, ai }
    enum Treatment: String, CaseIterable { case classic, vintage, minimal }
    var scene = StudioScene.garden
    var source = Source.ai
    var treatment = Treatment.classic
    var matchesArchive = true
    var backdrop = false
}

enum StudioStatus: CaseIterable {
    case published, upcoming, unavailable

    init(_ film: MediaItem) {
        self = film.priority == -1 ? .upcoming : film.playURL == nil ? .unavailable : .published
    }

    var label: String {
        switch self {
        case .published: String(localized: "Published")
        case .upcoming: String(localized: "Coming soon")
        case .unavailable: String(localized: "Unavailable")
        }
    }

    var colour: Color {
        switch self {
        case .published: .mint
        case .upcoming: Palette.gold
        case .unavailable: .orange
        }
    }
}

struct StudioFilter {
    var status: StudioStatus?
    var missingCover = false
    var category: String?
    var term = ""

    static func missingArt(_ item: MediaItem) -> Bool {
        item.posterURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func apply(to films: [MediaItem]) -> [MediaItem] {
        let words = term.split(whereSeparator: \.isWhitespace)
        return films.filter { film in
            guard category == nil || film.category == category,
                  status == nil || StudioStatus(film) == status,
                  !missingCover || Self.missingArt(film) else { return false }
            let search = [film.title, film.category, film.year.map(String.init) ?? "", film.description]
                .joined(separator: " ")
            return words.allSatisfy { search.localizedStandardContains(String($0)) }
        }
    }
}

/// A value copy. Neither the editor nor its children have a writable reference to a film.
struct StudioDraft {
    var title = String(localized: "One golden evening")
    var year = String(Calendar.current.component(.year, from: Date()))
    var category = String(localized: "Family premieres")
    var description = String(localized: "A summer evening by the water, from the first toast to the last dance.")
    var status = StudioStatus.published
    var cover: StudioCover?

    init() {}

    init(film: MediaItem) {
        title = film.title
        year = film.year.map(String.init) ?? ""
        category = film.category
        description = film.description
        status = StudioStatus(film)
    }

    var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var cleanCategory: String { category.trimmingCharacters(in: .whitespacesAndNewlines) }
    var issue: String? {
        if cleanTitle.isEmpty || cleanTitle.count > 180 {
            return String(localized: "Enter a title of 1–180 characters.")
        }
        if !year.isEmpty && (year.count != 4 || !(1000...9999).contains(Int(year) ?? 0)) {
            return String(localized: "Enter a four-digit year or leave it blank.")
        }
        if cleanCategory.isEmpty || cleanCategory.count > 100 {
            return String(localized: "Enter a collection name of 1–100 characters.")
        }
        if description.count > 2000 {
            return String(localized: "Shorten the description to 2,000 characters.")
        }
        return nil
    }

    static func eligible(_ item: MediaItem) -> Bool {
        item.id > 0 && item.playURL != nil
    }

    func event(source: MediaItem, start: Date) -> FamilyEvent? {
        guard issue == nil, Self.eligible(source), let cover else { return nil }
        return FamilyEvent(sourceID: source.id, title: cleanTitle, year: Int(year), category: cleanCategory,
                           description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                           artwork: cover.scene.rawValue, start: start)
    }
}
