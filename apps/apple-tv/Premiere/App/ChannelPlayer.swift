import AVFoundation
import AVKit
import Combine
import LeliBrambasCore
import SwiftUI

struct ChannelFilm: Equatable, Sendable {
    let film: MediaItem
    let url: URL

    @MainActor static func eligible(in archive: Archive) -> [ChannelFilm] {
        archive.items.compactMap { item in
            archive.playbackURL(for: item).map { ChannelFilm(film: item, url: $0) }
        }
    }
}

/// Keep discovered lengths in memory. Don’t write tokenised URLs into the
/// playlist or start a player just to build a channel guide.
private actor ChannelDurations {
    private var cache: [URL: Double] = [:]

    func resolve(_ films: [ChannelFilm], cellular: Bool) async -> [Int: Double] {
        var durations: [Int: Double] = [:]
        var pending: [URL: [Int]] = [:]
        var orderedURLs: [URL] = []
        for source in films {
            if let seconds = source.film.durationSeconds, ChannelClock.valid(seconds) {
                durations[source.film.id] = seconds
            } else if let seconds = cache[source.url] {
                durations[source.film.id] = seconds
            } else {
                if pending[source.url] == nil { orderedURLs.append(source.url) }
                pending[source.url, default: []].append(source.film.id)
            }
        }
        let deadline = ContinuousClock.now.advanced(by: durations.isEmpty ? .seconds(10) : .seconds(3))
        await withTaskGroup(of: (URL, Double?).self) { group in
            var urls = orderedURLs.makeIterator()
            // Never open more than four assets in parallel.
            for _ in 0..<4 {
                guard let url = urls.next(), !Task.isCancelled else { break }
                group.addTask { await Self.probe(url, cellular, deadline) }
            }
            for await (url, seconds) in group {
                if let seconds, ChannelClock.valid(seconds) {
                    if cache.count >= 512 { cache.removeAll() }
                    cache[url] = seconds
                    for id in pending[url, default: []] { durations[id] = seconds }
                }
                if !Task.isCancelled, ContinuousClock.now < deadline, let next = urls.next() {
                    group.addTask { await Self.probe(next, cellular, deadline) }
                }
            }
        }
        return durations
    }

    private static func probe(_ url: URL, _ cellular: Bool, _ deadline: ContinuousClock.Instant) async -> (URL, Double?) {
        guard !Task.isCancelled else { return (url, nil) }
        let asset = AVURLAsset(url: url, options: [AVURLAssetAllowsCellularAccessKey: cellular])
        let timeout = Task {
            try await Task.sleep(until: min(deadline, .now.advanced(by: .seconds(4))), clock: .continuous)
            asset.cancelLoading()
        }
        defer { timeout.cancel() }
        return await withTaskCancellationHandler {
            guard !Task.isCancelled else { return (url, nil) }
            let length = try? await asset.load(.duration)
            return (url, length?.seconds)
        } onCancel: { asset.cancelLoading() }
    }
}

/// Continuous mode owns one AVPlayer. An item finishing never dismisses AVKit
/// and never enters a viewer’s on-demand history.
@MainActor
@Observable
final class ChannelPlayer {
    enum Phase { case idle, loading, ready, unavailable }
    private(set) var phase: Phase = .idle
    private(set) var programme: [ChannelClock.Slot] = []
    private(set) var current: MediaItem?
    private(set) var isPlaying = false
    private(set) var externalPlaybackActive = false
    var pictureInPicture = false
    var fullScreen = false
    let player = AVPlayer()

    private let now: () -> Date
    private let resolve: ([ChannelFilm], Bool) async -> [Int: Double]
    private var channel: TVChannel?
    private var films: [Int: ChannelFilm] = [:]
    private var durations: [Int: Double] = [:]
    private var cellular = false
    private var owner: UUID?
    private var generation = UUID()
    private var preparation: Task<Void, Never>?
    private var activation: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var observations = Set<AnyCancellable>()
    private var interruption: AnyCancellable?
    private var interrupted = false
    private var resumeAfterInterruption = false
    private var routeObserver: AnyCancellable?
    private var measured: [URL: Double] = [:]
    private var starting = false
    private var expiredStarts = 0
    private var earliest = Date.distantPast
    private var seeking = false

    init(now: @escaping () -> Date = Date.init,
         resolve: (([ChannelFilm], Bool) async -> [Int: Double])? = nil) {
        self.now = now
        let durations = ChannelDurations()
        self.resolve = resolve ?? { await durations.resolve($0, cellular: $1) }
        player.allowsExternalPlayback = true
        routeObserver = player.publisher(for: \.isExternalPlaybackActive)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.externalPlaybackActive = self.player.isExternalPlaybackActive
                }
            }
    }

    func tune(_ selected: TVChannel, sources: [ChannelFilm], cellular: Bool) {
        stop()
        let id = UUID()
        owner = id
        self.cellular = cellular
        channel = selected
        let eligible = Dictionary(uniqueKeysWithValues: sources.map { ($0.film.id, $0) })
        let scheduled = selected.filmIDs.compactMap { eligible[$0] }
        films = eligible
        expiredStarts = 0
        phase = .loading
        observeInterruptions(for: id)
        preparation = Task { [weak self, resolve] in
            let durations = await resolve(scheduled, cellular)
            guard !Task.isCancelled, let self, self.owner == id else { return }
            self.preparation = nil
            self.durations = durations
            for source in scheduled {
                if let corrected = self.measured[source.url] { self.durations[source.film.id] = corrected }
            }
            self.joinLive()
        }
    }

    private func guide(at date: Date) -> [ChannelClock.Slot] {
        guard let channel else { return [] }
        return ChannelClock.programme(anchor: channel.anchor, ids: channel.filmIDs, durations: durations, at: date)
    }

    /// Guide time continues even if a viewer pauses or scrubs the current item.
    func programme(at date: Date) -> [ChannelClock.Slot] {
        if let slot = programme.first, date >= slot.start, date < slot.end { return programme }
        return guide(at: date)
    }

    func joinLive(after boundary: Date = .distantPast) {
        guard owner != nil, !interrupted else { return }
        cancelItem()
        earliest = boundary
        programme = guide(at: max(now(), boundary))
        guard let next = programme.first, let source = films[next.id] else {
            stop()
            phase = .unavailable
            return
        }
        phase = .loading
        current = source.film
        let token = generation
        let item = AVPlayerItem(asset: AVURLAsset(url: source.url, options: [
            AVURLAssetAllowsCellularAccessKey: cellular
        ]))
        player.replaceCurrentItem(with: item)
        watchTimeout(token)
        item.publisher(for: \.status, options: [.initial, .new])
            .sink { @Sendable [weak self] _ in
                Task { @MainActor in self?.status(token) }
            }.store(in: &observations)
        player.publisher(for: \.timeControlStatus)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor in self?.transport(token) }
            }.store(in: &observations)
        let center = NotificationCenter.default
        center.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor in self?.skip(token) }
            }.store(in: &observations)
        center.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor in self?.advance(token) }
            }.store(in: &observations)
    }

    private func status(_ token: UUID) {
        guard token == generation, let item = player.currentItem, let id = owner else { return }
        if item.status == .failed { skip(token); return }
        guard phase == .loading, !seeking, item.status == .readyToPlay, !interrupted else { return }
        seeking = true
        // Correct approximate metadata once the actual media is ready.
        if let film = current, let url = films[film.id]?.url, ChannelClock.valid(item.duration.seconds) {
            if measured.count >= 512 { measured.removeAll() }
            measured[url] = item.duration.seconds
            for (id, source) in films where source.url == url && durations[id] != nil {
                durations[id] = item.duration.seconds
            }
        }
        let date = max(now(), earliest)
        programme = guide(at: date)
        guard let slot = programme.first, slot.id == current?.id else { retuneExpired(token); return }
        let seek = CMTime(seconds: slot.offset(at: date), preferredTimescale: 600)
        activation = Task { [weak self, player] in
            // A cancelled task may still begin executing after another channel
            // has replaced the item. Never issue that seek on the shared player.
            guard !Task.isCancelled, self?.generation == token, self?.owner == id,
                  player.currentItem === item else { return }
            let success = await item.seek(to: seek, toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled, let self, token == self.generation, !self.interrupted else { return }
            guard success else { self.skip(token); return }
            do {
                try await FilmAudio.shared.activate(for: id)
                guard token == self.generation, !self.interrupted else {
                    if self.owner != id { await FilmAudio.shared.release(id) }
                    return
                }
                guard self.now() < slot.end else { self.retuneExpired(token); return }
                self.phase = .ready
                self.starting = true
                self.seeking = false
                player.play()
                self.transport(token)
            } catch {
                if token == self.generation { self.stop(); self.phase = .unavailable }
            }
        }
    }

    private func retuneExpired(_ token: UUID) {
        // A slow seek may outlive its programme slot. Bound consecutive
        // attempts so a channel of exceptionally short clips can recover.
        expiredStarts += 1
        if expiredStarts <= 2 { joinLive() }
        else { skip(token) }
    }

    private func transport(_ token: UUID) {
        guard token == generation, phase == .ready else { return }
        isPlaying = player.timeControlStatus == .playing
        if starting && isPlaying {
            if let slot = programme.first, now() >= slot.end { retuneExpired(token); return }
            starting = false
            expiredStarts = 0
        }
        timeout?.cancel()
        if player.timeControlStatus == .waitingToPlayAtSpecifiedRate { watchTimeout(token) }
    }

    private func advance(_ token: UUID) {
        guard token == generation, let end = programme.first?.end else { return }
        // Sub-frame early end notifications must not restart the same film.
        // If a viewer scrubbed to the end, rejoin the broadcast as it is now.
        joinLive(after: end.timeIntervalSince(now()) <= 0.25 ? end.addingTimeInterval(0.001) : .distantPast)
    }

    private func skip(_ token: UUID) {
        guard token == generation, let id = current?.id else { return }
        durations[id] = nil   // at most one attempt per film until the next manual tune
        joinLive()
    }

    private func watchTimeout(_ token: UUID) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            self?.skip(token)
        }
    }

    private func observeInterruptions(for id: UUID) {
        interruption = NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .sink { @Sendable [weak self] note in
                let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                Task { @MainActor in
                    guard let self, self.owner == id else { return }
                    if raw == AVAudioSession.InterruptionType.began.rawValue {
                        self.interruptionBegan()
                    } else if raw == AVAudioSession.InterruptionType.ended.rawValue {
                        self.interruptionEnded(allowed: AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume))
                    }
                }
            }
    }

    func interruptionBegan() {
        guard owner != nil, !interrupted else { return }
        resumeAfterInterruption = phase == .loading || isPlaying || player.timeControlStatus != .paused
        interrupted = true
        timeout?.cancel()
        player.pause()
    }

    func interruptionEnded(allowed: Bool) {
        guard interrupted else { return }
        interrupted = false
        guard resumeAfterInterruption else { return }
        if allowed {
            // An in-flight duration probe will join the programme when ready.
            if preparation == nil { joinLive() }
        } else if phase == .loading {
            stop()
            phase = .unavailable
        }
    }

    private func cancelItem() {
        generation = UUID()
        timeout?.cancel()
        activation?.cancel()
        observations.removeAll()
        player.pause()
        player.currentItem?.cancelPendingSeeks()
        seeking = false
        starting = false
        isPlaying = false
    }

    func stop() {
        preparation?.cancel()
        preparation = nil
        interruption = nil
        interrupted = false
        cancelItem()
        player.replaceCurrentItem(with: nil)
        if let owner { Task { await FilmAudio.shared.release(owner) } }
        owner = nil
        phase = .idle
        programme = []
        current = nil
        films = [:]
        durations = [:]
    }
}
