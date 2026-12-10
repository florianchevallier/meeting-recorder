import Foundation
import CoreGraphics

// MARK: - Application Constants

/// Centralized constants to avoid magic numbers throughout the codebase.
/// Only sections actually referenced by the code are kept.
enum Constants {

    // MARK: - UI Constants

    enum UI {
        // Status Bar Menu
        static let menuWidth: CGFloat = 320
        static let menuNowRowHeight: CGFloat = 56
        static let menuRecordButtonSize: CGFloat = 36
        static let menuAgendaRowHeight: CGFloat = 32
        static let menuFooterHeight: CGFloat = 36

        // Settings Window
        /// Settings window: fixed width, height follows the selected tab up to this cap (then it scrolls).
        static let settingsWidth: CGFloat = 600
        static let settingsMaxHeight: CGFloat = 640
    }

    // MARK: - Teams Detection Constants

    enum TeamsDetection {
        /// A signal transition must hold this long before a meeting start/end is emitted
        static let debounce: TimeInterval = 3.0
        /// Slow safety-net rescan of Teams windows while Teams runs (AX notifications are the fast path)
        static let windowFallbackPollInterval: TimeInterval = 15.0
        static let windowFallbackPollTolerance: TimeInterval = 5.0
        /// Coalesce bursts of AX notifications before rescanning
        static let windowRescanCoalesce: TimeInterval = 0.3
        /// Max time an Accessibility request may block (default is 6 s)
        static let axMessagingTimeout: Float = 0.5
        /// The per-process "running input" flag lags the device-level trigger
        static let microphoneRecheckDelay: TimeInterval = 0.5
    }

    // MARK: - Transcription Constants

    enum Transcription {
        /// Maximum polling attempts before timeout (900 × 2 s = 30 minutes)
        static let maxPollingAttempts: Int = 900
        /// Interval between job status polls
        static let pollingInterval: TimeInterval = 2.0
        /// Initial delay before first poll
        static let initialPollingDelay: TimeInterval = 2.0

        /// URLSession request timeout
        static let defaultTimeout: TimeInterval = 30.0
        /// URLSession resource timeout (upload of large audio files)
        static let uploadTimeout: TimeInterval = 300.0

        /// Diarization bound accepted by the server.
        static let maxSpeakers: Int = 20
        /// Header required by the server when it defines `API_KEY`.
        static let apiKeyHeader = "X-API-Key"

        /// The server sleeps after ~7 min idle and answers 503 for ~3 min 30 while it wakes up.
        static let wakeProbeInterval: TimeInterval = 10
        /// When the wake-up gets stuck on OVH, the PWA worker tries 3 GPUs (5 min each), then stops
        /// and restarts the app: up to ~21 min before the server answers.
        static let wakeTimeout: TimeInterval = 25 * 60
        /// Uploads refused with 502/503/504 (server fell asleep again) before giving up.
        static let maxUploadAttempts = 3
        /// Ping the server this long before a calendar meeting ends, so it is awake at stop.
        static let wakeUpLead: TimeInterval = 5 * 60
    }

    // MARK: - Recording Constants

    enum Recording {
        // Tap restart policy (device change, stall)
        static let maxRecoveryAttempts: Int = 3
        static let recoveryDelay: TimeInterval = 1.0
        /// Coalesce bursts of Core Audio device notifications
        static let deviceChangeDebounce: TimeInterval = 0.5

        // Health monitoring
        static let healthPollInterval: TimeInterval = 2.0
        /// No IO callback for this long = stalled → restart the tap
        static let healthStallTimeout: TimeInterval = 3.0
        /// System tap silent for this long = informational `degraded` event
        static let systemSilenceTimeout: TimeInterval = 30.0
        /// Writer back-pressure: drop IO cycles above this many queued frames (≈5 s at 48 kHz)
        static let maxPendingFrames: Int = 240_000
        /// Tap rebuilds allowed per recording for a sample-rate change (Bluetooth A2DP ↔ HFP)
        static let maxSampleRateRestarts: Int = 5

        // Finalization
        static let finalizationTimeout: TimeInterval = 10.0
        /// Silence inserted to keep wall-clock alignment across a restart is capped here
        static let maxSilenceGapFill: TimeInterval = 10.0
        /// AVAssetWriter fragment interval (keeps a crashed recording playable)
        static let fragmentInterval: TimeInterval = 10.0
    }

    // MARK: - Live Transcription Constants

    enum Live {
        /// Audio chunks buffered per source while the model loads or the analyzer lags
        /// (one chunk per IO cycle, ~10 ms → ~60 s); older chunks are dropped, never the recording.
        static let maxBufferedChunks = 6_000
        /// Ceiling for flushing the last results after a recording stops
        static let finalizationTimeout: TimeInterval = 5.0
        /// One "someone said your name" alert per this many seconds of recording
        static let mentionCooldown: TimeInterval = 20

        static let panelInitialWidth: CGFloat = 360
        static let panelInitialHeight: CGFloat = 560
        static let panelMinWidth: CGFloat = 320
        static let panelMinHeight: CGFloat = 200
        /// First open: this far from the right and top edges of the visible screen
        static let panelScreenMargin: CGFloat = 16
        static let panelAutosaveName = "LiveTranscriptPanel"
        static let panelCornerRadius: CGFloat = 16
        /// Lines longer than this are hard to read in a wide panel
        static let textMaxWidth: CGFloat = 620
        /// ⌘+ / ⌘− bounds for the transcript text (points)
        static let minFontSize: Double = 11
        static let maxFontSize: Double = 24
        /// "Copy the last N minutes" choices in the panel's Copy menu
        static let copyWindowsMinutes = [5, 10, 30]
        /// ⌘⇧C copies this many minutes
        static let quickCopyMinutes = 5
    }

    // MARK: - App Lifecycle

    enum App {
        /// Must exceed `Recording.finalizationTimeout` plus a margin
        static let terminationWatchdog: TimeInterval = 15.0
    }

    // MARK: - Permission Constants

    enum Permissions {
        /// Bounded recheck after deep-linking into System Settings (stops early once granted)
        static let recheckCount: Int = 30
        static let recheckInterval: TimeInterval = 1.0

        /// Recording filename prefix / extension
        static let recordingPrefix = "meeting"
        static let recordingExtension = "m4a"
    }

    // MARK: - Calendar Constants

    enum Calendar {
        /// A recording started this long before an event still belongs to it
        static let earlyStartTolerance: TimeInterval = 600
        /// Events are fetched from the start of today to now + this (reminders need tomorrow morning)
        static let lookahead: TimeInterval = 24 * 3600
        /// Reminders are scheduled for events starting within this window
        static let reminderHorizon: TimeInterval = 24 * 3600
        static let defaultReminderLeadMinutes = 1
        /// Upcoming / past rows shown in the popover (each)
        static let menuEntriesLimit = 3
        /// The popover's top row names the next meeting once it starts within this
        static let nowRowLead: TimeInterval = 15 * 60
        /// Event title length kept in recording filenames
        static let maxFilenameTitleLength = 60
    }

    // MARK: - Date Formatting

    enum DateFormat {
        static let timestamp = "yyyy-MM-dd_HH-mm-ss"
    }
}
