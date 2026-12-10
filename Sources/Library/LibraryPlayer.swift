import AVFoundation
import SwiftUI

/// The Library's audio player: one `AVPlayer` for the selected recording, shared by the
/// player bar, the transcript timestamps and the speaker samples.
@MainActor
@Observable
final class LibraryPlayer {
    private(set) var url: URL?
    private(set) var time: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var isPlaying = false
    var rate: Float = 1 {
        didSet { if isPlaying { player.rate = rate } }
    }

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: (any NSObjectProtocol)?
    /// End of a speaker sample, in audio time (so 2× plays it for half as long).
    @ObservationIgnored private var stopAt: TimeInterval?

    init() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) {
            [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated {
                guard let self, item === self.player.currentItem else { return }
                self.pause()
                self.seek(to: 0)
            }
        }
    }

    isolated deinit {
        timeObserver.map(player.removeTimeObserver)
        endObserver.map(NotificationCenter.default.removeObserver)
    }

    /// Switches to `url` (paused at 0); nothing happens if it is already loaded.
    func load(_ url: URL?) {
        guard url != self.url else { return }
        pause()
        self.url = url
        time = 0
        duration = 0
        player.replaceCurrentItem(with: url.map { AVPlayerItem(url: $0) })
        guard let url else { return }
        Task {
            let seconds = (try? await AVURLAsset(url: url).load(.duration).seconds) ?? 0
            if self.url == url { duration = seconds.isFinite ? seconds : 0 }
        }
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    /// Plays from `start` (else from where it is), for `length` seconds of audio if given (speaker samples).
    func play(from start: TimeInterval? = nil, for length: TimeInterval? = nil) {
        guard url != nil else { return }
        if let start { seek(to: start) }
        stopAt = length.map { (start ?? time) + $0 }
        player.playImmediately(atRate: rate)
        isPlaying = true
    }

    private func tick(_ seconds: TimeInterval) {
        time = seconds
        if let stopAt, seconds >= stopAt { pause() }
    }

    func pause() {
        stopAt = nil
        player.pause()
        isPlaying = false
    }

    func seek(to seconds: TimeInterval) {
        time = seconds
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
}

/// Play / pause, progress and speed, pinned under the transcript.
struct LibraryPlayerBar: View {
    @Bindable var player: LibraryPlayer
    /// Slider position while dragging; the player seeks on release.
    @State private var scrub: TimeInterval?

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            IconButton(
                icon: player.isPlaying ? "pause.fill" : "play.fill",
                help: player.isPlaying ? L10n.libraryPause : L10n.libraryPlay
            ) { player.toggle() }
            Text(TranscriptRenderer.timestamp(scrub ?? player.time))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Slider(
                value: Binding(get: { scrub ?? player.time }, set: { scrub = $0 }),
                in: 0...max(player.duration, 1)
            ) { editing in
                guard !editing, let scrub else { return }
                player.seek(to: scrub)
                self.scrub = nil
            }
            .controlSize(.small)
            .accessibilityLabel(L10n.libraryPosition)
            Text(TranscriptRenderer.timestamp(player.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Picker(L10n.librarySpeed, selection: $player.rate) {
                ForEach([Float(1), 1.5, 2], id: \.self) { rate in
                    Text("\(rate.formatted())×").tag(rate)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .help(L10n.librarySpeed)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
