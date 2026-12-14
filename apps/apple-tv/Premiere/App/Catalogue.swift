import Foundation
#if DEBUG
import AVFoundation
#endif
import LeliBrambasCore
import Observation

@MainActor
@Observable
final class Catalogue {
    enum Phase: Equatable { case loading, ready, empty, failed(String) }
    private(set) var phase: Phase = .loading
    private(set) var refreshing = false
    private let load: @Sendable () async throws -> [MediaItem]
    let archive: Archive

    init(archive: Archive, load: @escaping @Sendable () async throws -> [MediaItem] = Catalogue.live) {
        self.archive = archive
        self.load = load
    }

    nonisolated static func live() async throws -> [MediaItem] {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        return try await MoviesAPICatalogLoader(
            transport: URLSessionMoviesAPITransport(session: session),
            includesEditorialMetadata: true
        ).loadCatalog()
    }

    private var fetched: [MediaItem]?
    var hasAuthoritativeResponse: Bool { fetched != nil }
    private(set) var spotlight: FamilyEvent?

    func connect(_ downloads: Downloads, schedule: PremiereSchedule) {
        archive.downloads = downloads
        archive.schedule = schedule
        synchronize()
    }

    /// An authoritative result replaces the local fallback. Transient errors never revoke access.
    private func accept(_ films: [MediaItem]) {
        fetched = films
        archive.downloads?.reconcile(catalogue: films)
        if films.isEmpty { Task { await Stills.shared.clear() } }
        synchronize()
    }

    func synchronize() {
        let sources = fetched ?? archive.downloads?.offlineItems ?? []
        // Only the active viewer's verified files qualify without a catalogue response.
        let local: Set<Int> = fetched == nil ? Set(sources.map(\.id)) : []
        let released = archive.schedule?.availableFilms(from: sources, downloaded: local) ?? []
        let all = sources + released
        if archive.items != all { archive.items = all }
        spotlight = archive.schedule?.spotlight(sources: local.union(sources.filter { $0.playURL != nil }.map(\.id)))
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        if archive.items.isEmpty { phase = .loading }
        do {
            let movies = try await load()
            try Task.checkCancellation()
            accept(movies)
            phase = movies.isEmpty ? .empty : .ready
        } catch MoviesAPIError.emptyCatalogue {
            guard !Task.isCancelled else { return }
            accept([])
            phase = .empty
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            if let error = error as? MoviesAPIError,
               case let .unsuccessfulStatus(status) = error, [401, 403].contains(status) {
                accept([])
                phase = .failed("This device doesn’t have access. Contact the archive owner.")
            } else if error is DecodingError || error is MoviesAPIError {
                phase = .failed("The catalogue couldn’t be read. Try refreshing in a moment.")
            } else {
                phase = .failed("Check your internet connection and try again.")
            }
        }
    }

    static func make(directory: URL) -> Catalogue {
        let archive = Archive(directory: directory)
        #if DEBUG
        if FamilySession.testing { return .preview(archive: archive) }
        #endif
        return Catalogue(archive: archive)
    }

    #if DEBUG
    private static func preview(archive: Archive) -> Catalogue {
        let arguments = ProcessInfo.processInfo.arguments
        let films = FixtureCatalog.items
        if arguments.contains("--seed-library") {
            if !archive.isFavourite(films[4]) { archive.toggleFavourite(films[4]) }
            archive.record(films[1], seconds: 6, duration: 16, completed: false)
            archive.record(films[5], seconds: 11, duration: 16, completed: false)
        }
        let failure = FailureOnce(armed: arguments.contains("--fail-once"))
        return Catalogue(archive: archive) {
            if arguments.contains("--offline") { throw URLError(.notConnectedToInternet) }
            if await failure.consume() { throw URLError(.notConnectedToInternet) }
            if arguments.contains("--slow-retry") { try await Task.sleep(for: .seconds(4)) }
            if arguments.contains("--empty") { return [] }
            guard !arguments.contains("--download-port"),
                  let clip = Bundle.main.url(forResource: "archive-16x9", withExtension: "mp4"),
                  let length = try? await AVURLAsset(url: clip).load(.duration).seconds else { return films }
            return films.map { film in
                MediaItem(id: film.id, title: film.title, year: film.year, description: film.description,
                          category: film.category, posterURL: film.posterURL, backdropURL: film.backdropURL,
                          streamURL: film.streamURL, createdAt: film.createdAt, featured: film.featured,
                          durationSeconds: length, available: film.available, priority: film.priority)
            }
        }
    }

    private actor FailureOnce {
        var armed: Bool
        init(armed: Bool) { self.armed = armed }
        func consume() -> Bool { defer { armed = false }; return armed }
    }
    #endif
}
