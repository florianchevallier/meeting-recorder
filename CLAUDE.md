# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## ⚠️ IMPORTANT RULES FOR CLAUDE

**DO NOT CREATE NEW MARKDOWN FILES**

- ❌ **NEVER** create files like `SETUP_GUIDE.md`, `DEPLOYMENT_GUIDE.md`, `TROUBLESHOOTING.md`, etc.
- ✅ **ALWAYS** put documentation directly in `CLAUDE.md` (this file)
- ✅ **ONLY** create files when explicitly requested by the user

**DO NOT ADD CO-AUTHORS TO GIT COMMITS**

- ❌ **NEVER** add any AI assistant as co-author in commits
- ✅ **ALWAYS** keep commits attributed to the human developer only

**NEVER COMMIT ON BEHALF OF THE USER**

- ❌ **NEVER** run `git commit` commands without explicit user instruction
- ✅ **ALWAYS** stage changes with `git add` and show status
- ✅ **ONLY** commit if the user explicitly asks "commit this" or "make a commit"

---

# Meety — macOS Meeting Recorder

## Project Overview

Native macOS status bar application that records meetings (system audio via Core Audio
process taps + microphone) with automatic Teams meeting detection and optional Whisper
transcription. Produces AAC M4A files in `~/Library/Application Support/Meety/Recordings/`.

**Brand Name**: **Meety** — **Requirements**: macOS 26.0+ (Tahoe), Swift 6 language mode, `swift-tools-version: 6.2`, Xcode 26.x

## Essential Commands

### Build & Run
```bash
# ⚠️ Always build with the Xcode toolchain. The Command Line Tools on macOS 27
# ship a Swift 6.4 / SDK 27 combo where SwiftUI's `@State` is a macro whose
# plugin (SwiftUIMacros) only exists inside Xcode → "plugin for module
# 'SwiftUIMacros' not found". Either `sudo xcode-select -s /Applications/Xcode.app`
# once, or prefix every command:
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

# Debug build and run (primary method)
swift build
./.build/debug/MeetingRecorder

# NEVER use `swift run` — always the direct executable
# (proper status bar behavior and permission handling)

# Release build
swift build -c release

# Create app bundle for distribution
./debug_app.sh
# Output: .build/MeetingRecorder.app, installed to /Applications
```

### Tests (Swift Testing)
```bash
swift test                                   # same DEVELOPER_DIR caveat as above

# CI runs exactly this (see "Quality gates" below):
scripts/check.sh              # lint + build; `lint` / `build` / `fast` for one stage
```

### Quality gates (`scripts/check.sh`)
Tools: `brew bundle --file=Brewfile`. Pre-commit hook (opt-in): `git config core.hooksPath .githooks`.
- `lint`: swift-format `--strict`, SwiftLint `--strict` (`.swiftlint.yml`: semantic rules only,
  layout is swift-format's), ShellCheck, actionlint, zizmor (workflow security: SHA-pinned actions,
  read-only `permissions`, no caches in the release path), Ruff (`ruff.toml`, release-notes script),
  `plutil -lint`, `brew style` on the cask, gitleaks over the git history.
- `build`: `-warnings-as-errors` build and tests, Sources line coverage ≥ `COVERAGE_FLOOR` (only
  ever raise it), Periphery `--strict` (unused code), tests under TSan, then ASan + UBSan.
- Baselines `.swiftlint-baseline.json` / `.periphery-baseline.json` grandfather what existed on
  2026-10-20; anything new fails. Regenerate them only after *removing* findings
  (`swiftlint lint --write-baseline …`, `periphery scan --write-baseline …`), never to hide new ones.
- An action bump needs its new commit SHA (`gh api repos/<o>/<r>/commits/<tag> --jq .sha`) with the
  tag in a trailing comment.

### Debugging
```bash
# Real-time logs (macOS Unified Logging; subsystem = bundle identifier)
log stream --predicate 'subsystem == "com.meetingrecorder.meety"' --level debug
log stream --predicate 'subsystem == "com.meetingrecorder.meety.debug" AND category == "capture"' --level debug

# Last 100 entries
log show --predicate 'subsystem == "com.meetingrecorder.meety"' --last 100

# Reset permissions for testing (AudioCapture = "System Audio Recording Only")
tccutil reset Microphone com.meetingrecorder.meety
tccutil reset AudioCapture com.meetingrecorder.meety
tccutil reset Accessibility com.meetingrecorder.meety
tccutil reset Calendar com.meetingrecorder.meety
tccutil reset All com.meetingrecorder.meety.debug   # safe catch-all for the debug bundle

# Check recordings
ls -la ~/Library/Application\ Support/Meety/Recordings/meeting_*.m4a
```

## Architecture

SwiftPM executable, **zero dependencies**, Swift 6 language mode, `swift-tools-version: 6.2`
with upcoming features `NonisolatedNonsendingByDefault`, `InferIsolatedConformances`,
`MemberImportVisibility`, `ExistentialAny`. Composition root is `AppDependencies`
(created by `AppDelegate`); dependencies flow by initializer injection. No singletons
(`Log` is a namespace of `os.Logger` values).

```
Sources/
├── App/                    # Composition root & lifecycle (pure AppKit, no SwiftUI scene)
│   ├── MeetingRecorderApp.swift   # @main enum → NSApplication + AppDelegate, terminate handshake
│   └── AppDependencies.swift      # Object graph (settings, permissions, coordinators…)
├── StatusBar/              # Status bar UI
│   ├── StatusBarController.swift  # NSStatusItem + NSPopover, IconState (pure) + cached NSImages, icon only (discreet: duration in the popover)
│   ├── StatusBarMenu.swift        # Popover SwiftUI: now row, banner, agenda, footer; 1 s TimelineView only on the duration
│   ├── StatusBarMenuButtons.swift # Record disc
│   ├── StatusBarStrings.swift     # `extension L10n` for the popover + menu bar icon (parity test reads it too)
│   ├── TranscriptionMenuSection.swift # WhisperX progress / error + Retry row
│   ├── CalendarMenuSection.swift  # Today's meetings; TimelineView(.everyMinute) over a pure agenda
│   ├── RecordingCoordinator.swift # Drives CaptureEngine, permission gating, RecordingError + Remedy
│   └── RecordingState.swift       # idle/starting/recording/recovering/stopping + pure transition()
├── Capture/                # Core Audio process-tap pipeline (audio only, AAC direct)
│   ├── CaptureEngine.swift        # actor: tap restarts, health loop, deterministic stop/finalize
│   ├── ProcessTapController.swift # CATapDescription + private aggregate device + IOProc
│   ├── AudioFileWriter.swift      # AVAssetWriter .m4a (AAC mono 48 kHz), converters, mixdown
│   ├── DeviceChangeObserver.swift # Default in/out device listeners → AsyncStream
│   ├── CaptureCounters.swift      # Atomic counters/peaks written by the IO path
│   ├── VoiceActivity.swift        # Mic vs system RMS per 250 ms → `<rec>.activity.json`
│   ├── CaptureHealth.swift        # HealthEvaluator (pure): stalled / dropping / systemSilent
│   ├── CaptureStreamLayout.swift  # Aggregate buffer index → tap / microphone (pure)
│   ├── CaptureFormat.swift        # Canonical format + AAC settings
│   ├── CaptureFailure.swift       # Error enum (+ OSStatus FourCC rendering)
│   ├── CaptureErrorClassifier.swift # CaptureFailure → restartTap / fatal (pure)
│   ├── CaptureEvent.swift         # started/restarting/restarted/degraded/systemAudioDetected/failed
│   ├── CoreAudioProperties.swift  # Typed AudioObjectGetPropertyData wrappers
│   └── SystemAudioPermissionProbe.swift # Tone + self-tap probe for the TCC status (no private API)
├── TeamsDetection/         # Event-driven Teams meeting detection (@MainActor)
│   ├── TeamsMonitor.swift         # Merges signals, 3 s debounce, AsyncStream<Bool>
│   ├── TeamsSignalSource.swift    # TeamsSignalEvent, protocol, TeamsApp, TeamsWindowClassifier
│   ├── LiveTeamsSignalSource.swift # Composes the three observers below
│   ├── TeamsProcessObserver.swift # NSWorkspace launch/terminate → Teams pids
│   ├── TeamsMicrophoneObserver.swift # CoreAudio listener trigger + per-process "running input" read
│   ├── TeamsWindowObserver.swift  # AXObserver + coalesced rescan + 15 s fallback poll
│   └── TeamsMeetingDecider.swift  # Pure: window && mic
├── Calendar/               # EventKit agenda, event-named recordings, reminders (@MainActor)
│   ├── CalendarEvent.swift        # Sendable snapshot + Participant, expectedSpeakerCount
│   ├── CalendarEventSource.swift  # Protocol + EventKitCalendarSource (EKEventStore, EKEventStoreChanged)
│   ├── CalendarMatcher.swift      # Pure: event ↔ recording, filename date, meeting link
│   ├── CalendarAgenda.swift       # Pure: upcoming/past for the popover + MeetingReminderPlanner
│   ├── CalendarMonitor.swift      # @Observable: today's events + recordings on disk, event-driven
│   ├── MeetingMetadata.swift      # `<recording>.meeting.json` sidecar (participants)
│   └── MeetingReminderScheduler.swift # UNUserNotificationCenter + Record action (inert without bundle)
├── Permissions/
│   ├── PermissionMonitor.swift    # @Observable, 4 permissions, synchronous refresh, injected probes
│   └── PermissionStatus.swift     # PermissionKind, PermissionStatus, SystemAudioOutcome, errors
├── Settings/
│   ├── SettingsStore.swift        # @Observable, DefaultsKey-backed, UserDefaults injectable
│   ├── SettingsWindow.swift       # SettingsTab (toolbar order, title, icon) + settingsTabFrame()
│   ├── GeneralSettingsTab.swift, TranscriptionSettingsTab.swift, CalendarSettingsTab.swift,
│   │   PermissionsSettingsTab.swift, MCPSettingsTab.swift  # one file per tab
│   ├── TranscriptionAdvancedSection.swift, VocabularyPacksField.swift, VocabularyPackEditor.swift
│   ├── SettingsComponents.swift   # PermissionRow (+ .microphone/.systemAudio/… factories)
│   ├── SettingsStrings.swift      # L10n of the settings + onboarding windows
│   └── SettingsWindowController.swift # NSTabViewController (.toolbar), one hosting controller per tab
├── Onboarding/
│   ├── OnboardingCoordinator.swift # decide() pure + Observations-driven completion
│   └── OnboardingWindow.swift     # 520×640 window: Welcome → Permissions (required: mic + system audio; recommended: accessibility + calendar) → Ready
├── Transcription/          # WhisperX server client + transcript rendering
│   ├── TranscriptionCoordinator.swift # @Observable queue: upload → poll → JSON → .txt, resume, cancel
│   ├── TranscriptionState.swift   # struct + pure reducer + TranscriptionProgress (log → %)
│   ├── TranscriptionHints.swift   # Pure: calendar → speaker range + sanitized prompt
│   ├── RecordingLanguage.swift    # Per-recording language: picked (.library.json) > event title guess > setting
│   ├── VocabularyPack.swift       # Ready-made jargon packs (dev, DevOps, agile, data, design, business)
│   ├── Transcript.swift           # WhisperX JSON model (segments, words, SPEAKER_xx)
│   ├── SpeakerLabeler.swift       # Pure: manual names > mic-dominant "me" > last 1:1 match
│   ├── TranscriptRenderer.swift   # Pure: header + `[mm:ss] Name: text` turns
│   ├── TranscriptFiles.swift      # Sidecars ↔ Document, (re)writes the .txt, saves names
│   ├── SpeakerNamesWindow.swift   # NSWindow + SwiftUI to name speakers
│   ├── WhisperAPIClient.swift     # Sendable HTTP client (X-API-Key, upload from file, DELETE)
│   ├── EndpointResolver.swift     # Pure URLs: <base>/process, /jobs/{id}, /jobs/{id}/result
│   ├── MultipartBuilder.swift     # Multipart body streamed to a temp file
│   └── TranscriptionModels.swift  # Request/response models, PendingTranscriptionJob, APIError
├── LiveTranscription/      # On-device live transcript while recording (Apple SpeechAnalyzer)
│   ├── LiveTranscript.swift       # Pure: segments per speaker (volatile → final), Markdown lines
│   ├── LiveSpeechTranscriber.swift # actor: one SpeechAnalyzer + SpeechTranscriber per source
│   ├── LiveTermCorrector.swift    # Pure: phonetic respelling of names / jargon (1–3 word runs), panel only
│   ├── LiveMentionDetector.swift  # Pure: user's name in "them" → alert, 20 s cooldown
│   ├── LiveTranscriptionCoordinator.swift # @Observable: session per recording, `<rec>.live.md`
│   ├── LiveTranscriptPanel.swift  # Floating non-activating NSPanel + SwiftUI transcript view
│   ├── LiveLanguageMenu.swift     # Panel header: language spoken, switches the analyzers mid-recording
│   └── LiveSegmentRow.swift       # One segment: speaker bar, turn label, volatile/final text
├── Library/                # "Library" window: every recording, full-text search
│   ├── RecordingLibrary.swift     # Pure: sidecars → LibraryEntry, search + turn snippet, LibraryScope
│   │                              #   filters, client(of:), seriesKey, LibraryState (`.library.json`)
│   ├── RecordingEditor.swift      # Rename (all sidecars), re-link event, remove participant
│   ├── LibraryWindow.swift        # NSWindow + 3-column NavigationSplitView: smart views, list by day, detail
│   ├── LibraryDetail.swift        # One recording: turns, toolbar actions, inline rename, speakers sheet
│   ├── LibraryDetailRows.swift    # List row, turn rows, speaker colors, actions menu, formats, link-to-event sheet
│   ├── LibraryTurnList.swift      # Scrolling turn list (search match) + toolbar transcription progress
│   ├── LibraryParticipants.swift  # Participants tab + rows, "File under client…" sheet
│   ├── LibraryTranscript.swift    # Pure: .transcript.json / .txt / .live.md → speaker turns, matches
│   ├── LibraryPlayer.swift        # AVPlayer model + bottom player bar (seek, 1×/1.5×/2×)
│   ├── LibraryNotes.swift         # Pure: `.notes.md` → blocks (headings/lists/checkboxes), NoteTask, toggle
│   ├── LibraryNotesView.swift     # Notes tab: rendered lines, tickable boxes, Edit/Done, empty state
│   ├── LibraryActionList.swift    # "Open actions" view: every unchecked box, by recording
│   └── LibraryStrings.swift       # `extension L10n` for the window (parity test reads it too)
├── MCP/
│   ├── MCPServer.swift            # `MeetingRecorder mcp`: stdio MCP server; reads, except save_notes / transcribe_file
│   ├── MCPTranscriber.swift       # transcribe_file: upload with the app's settings, waits, writes .txt + .transcript.json
│   └── MCPInstall.swift           # Pure: Claude Code command + `mcpServers` JSON for the Settings tab
├── Utils/
│   ├── Log.swift                  # os.Logger per category (app, capture, recording, teams, …)
│   ├── DefaultsKey.swift          # Every UserDefaults key (legacy raw values preserved)
│   ├── Localization.swift         # L10n (EN/FR)
│   ├── Constants.swift            # UI, TeamsDetection, Recording, App, Transcription, Permissions
│   ├── Theme.swift                # Design tokens: Theme.Spacing / Theme.Radius + semantic colors
│   ├── SharedComponents.swift     # StatusPill, MenuBanner (+ BannerAction), IconButton
│   ├── FileSystemUtilities.swift  # Recordings folder (Application Support), timestamped filenames (local TZ)
│   ├── RecordingsMigration.swift  # ~/Documents → recordings folder at launch (skips busy groups)
│   ├── RecordingFiles.swift       # Every sidecar URL of a recording
│   └── KeychainStore.swift        # Generic passwords (transcription API key)
└── Resources/              # en/fr .strings, app icons
```

### Key Design Decisions

- **Audio only.** System audio comes from a Core Audio process tap
  (`CATapDescription(stereoGlobalTapButExcludeProcesses:)`, private, unmuted) inside a
  private aggregate device whose clock master is the default output device; the default
  microphone is a drift-compensated sub-device. One IOProc delivers both streams in
  sync. No ScreenCaptureKit, no video, no MOV, no conversion step.
- **One writer, many taps.** `AudioFileWriter` keeps the `.m4a` open for the whole
  recording; a device change or a stall (no IO callback for 3 s) rebuilds only the tap
  (≤3 attempts, 1 s apart) and inserts silence for the gap (capped at 10 s) so the file
  stays aligned with wall-clock time. Fragments every 10 s keep a crashed recording playable.
- **Sample-rate changes rebuild the tap.** A Bluetooth headset in A2DP (44.1/48 kHz) drops
  to its hands-free profile (16 kHz) as soon as the mic opens; formats built for the old
  rate made the whole file (and the live transcript) play ~3× fast. `DeviceChangeObserver`
  listens to the default devices' nominal rate, and `HealthEvaluator` compares the frames
  actually delivered per second with the format's rate (`.sampleRateMismatch`, ≥ 10 % over
  2 intervals, ≤ `maxSampleRateRestarts` rebuilds) as a safety net. Device-list changes
  ignore Meety's own private aggregates (`aggregateUIDPrefix`), otherwise every rebuild
  triggered the next one (restart loop every ~1.6 s).
- **Deterministic stop.** `stop()` returns the same task to concurrent callers, awaits any
  restart in flight, tears the tap down, finishes the writer (10 s ceiling) and renames
  `<name>.partial.m4a` → `<name>.m4a`. No stored continuation, no file-stability polling.
- **IO path stays lean.** The IO block copies each stream into a PCM buffer, updates
  atomics (`CaptureCounters`) and hops to the writer queue; back-pressure drops cycles
  above ~5 s of queued audio and counts them. `AudioFileWriter` is the only
  `@unchecked Sendable` in the module (queue-confined by construction).
- **Mixdown**: tap and mic are rate-converted to 48 kHz keeping channels, averaged to
  mono, summed, soft-clipped above ±0.8, encoded AAC-LC 96 kbps. One track on purpose
  (Whisper/ffmpeg only decode the first stream; QuickTime plays one).
- **State machine** (`RecordingState.transition`) is pure and tested; the coordinator
  stores every `Task` it creates (start, stop, events, permission watch).
- **Everything UI-facing is `@MainActor @Observable`**; AppKit observes it through
  `Observations { }` loops (macOS 26), never re-armed `withObservationTracking`.
- **Termination handshake**: `applicationShouldTerminate` → `.terminateLater` while a
  session exists, `shutdown()` finalizes, `Constants.App.terminationWatchdog` (15 s,
  above the 10 s finalization ceiling) guarantees exit.
- `.defaultIsolation(MainActor.self)` is deliberately **not** enabled yet (follow-up).

## Teams Detection

Event-driven, zero periodic work while Teams is not running (`TeamsMonitor`, `@MainActor`):
1. **Teams running** — NSWorkspace launch/terminate notifications; any bundle id starting
   with `com.microsoft.teams` (new Teams, classic, helpers).
2. **Meeting window** — `AXObserver` on each Teams pid (window created / focused /
   title changed / destroyed) → coalesced (300 ms) rescan off-main → `TeamsWindowClassifier`
   (exclusions beat keywords). AX messaging timeout 0.5 s. Fallback rescan every 15 s
   while Teams runs; nothing at all without Accessibility.
3. **Mic active** — trigger: `kAudioDevicePropertyDeviceIsRunningSomewhere` on the default
   input (plus process-list / default-device listeners); truth: `kAudioProcessPropertyIsRunningInput`
   read for every Teams process object, so Meety's own capture never counts. Teams audio
   objects are matched by `kAudioProcessPropertyBundleID`, not by pid: new Teams opens the
   mic from `ModuleHost` (`LSBackgroundOnly`), whose launch NSWorkspace never notifies, so a
   Teams restart after Meety's launch made the mic invisible (no auto-record).

Decision (pure, tested): window **and** mic → active. Transitions are debounced 3 s.
The old `logs.txt` signal was removed (new Teams never writes it).

**Recording auto-starts on meeting begin and intentionally continues after the meeting ends.**

## Permissions (4)

`PermissionMonitor` — `refresh()` is synchronous and side-effect free; triggers are app
activation, System Settings (de)activation, and a bounded 30 × 1 s recheck after a deep link.
1. **Microphone** — `AVAudioApplication.recordPermission` / `requestRecordPermission()`.
2. **System Audio Recording** (TCC "System Audio Recording Only", `Privacy_AudioCapture`) —
   no public query API. Status is `unknownUntilFirstUse` until either a recording receives
   non-silent system audio (`.systemAudioDetected`) or the user runs **Verify**
   (`SystemAudioPermissionProbe`: plays a −30 dBFS tone and taps our own process; silence ⇒
   denied). Persisted in `DefaultsKey.systemAudioPrompted/Verified`. The first tap start
   shows the TCC prompt and blocks until answered — `start()` has no timeout for that reason.
3. **Accessibility** — `AXIsProcessTrusted`; prompt via `AXIsProcessTrustedWithOptions` then
   deep link. `denied` only after we prompted once.
4. **Calendar** (optional) — `EKEventStore.authorizationStatus(for: .event)`; only
   `.fullAccess` counts (write-only ⇒ denied). Prompt via `requestFullAccessToEvents()`,
   deep link `Privacy_Calendars`. Needs `NSCalendarsFullAccessUsageDescription` and the
   hardened-runtime entitlement `com.apple.security.personal-information.calendars`.
   Blocks neither onboarding nor recording.

Onboarding shows at first launch until the user finishes or closes it (`hasCompletedOnboarding`,
`OnboardingCoordinator.decide`), even if permissions are already granted (reinstall). Continue is
never greyed (system audio can't be granted without recording, a microphone not asked yet is asked at
the first start). `PermissionMonitor.blocker` is the one "recording blocked" rule (popover now row and
Settings → Permissions badge): microphone or system audio **denied**; not asked yet isn't blocked.
`RecordingCoordinator.start()` gates on
microphone granted and system audio not denied, checks that the recordings folder is writable, and
surfaces `RecordingError` with a `Remedy` (deep link / open folder). Microphone revocation
mid-recording stops and finalizes the recording.

## Calendar

EventKit, i.e. every account already in Calendar.app (Exchange/Outlook, iCloud, Google):
no OAuth, no network. `CalendarMonitor` fetches today → now + 24 h (all-day and cancelled
events dropped, rooms/resources dropped from attendees) on events only: `EKEventStoreChanged`,
`NSCalendarDayChanged`, permission grant / Settings toggle (store `reset()` first), popover
open, and the end of each recording. No polling.
- **Calendar picker** (Settings → Calendar): `calendarSelectedIDs` (`EKCalendar.calendarIdentifier`);
  `nil` = all (default). The first toggle makes it explicit, so calendars added later stay out.
  Filtering happens in the EventKit predicate; an empty selection means no events.
  "Check all" resets to `nil` (future calendars included), "Uncheck all" to `[]`.
- **Popover**: a top "now" row (record disc, the meeting in progress or starting within
  `nowRowLead` 15 min, else "New recording"; duration or state; Join; a denied mic / system audio
  shows the problem + remedy and disables the disc), then up to 3 upcoming and 3 past meetings of
  today, one visible action per row (Join / Play), the others on hover and in the context menu.
  `CalendarMonitor.refresh()` dates today's recordings and checks their sidecars once
  (`AgendaRecording`): no file I/O in `body`. The popover shows first, then refreshes;
  `currentEvent` (recording start) matches the events in memory, no refresh.
- **Menu bar icon**: `IconState` (pure) adds recovering and transcribing; while recording, a red
  (non-template) dot + `mm:ss` title, ticking once a second only then.
- **Recording ↔ event** (`CalendarMatcher`, pure): a recording started in
  `[start − 10 min, end)` belongs to the event; a meeting link wins, then the closest start.
  Linking reads the start from the filename, so it works for old recordings too.
- **Filename**: `meeting_<timestamp>_<sanitized title>.m4a` (≤60 chars, no `/:\?*"<>|`). Pre-0.6
  files are `meeting_unified_<timestamp>.m4a`: `CalendarMatcher.nameAfterPrefix` is the one place
  that strips the prefix, so date, title and rename read both. Lists sort by start date, never by
  filename (`unified` would outrank every newer name).
- **Sidecar**: `<recording>.meeting.json` (event, organizer, attendees + status) for
  diarization: the attendee count (minus declined, ≥2) becomes `maxSpeakers`, the title and
  names go into the prompt (see Transcription).
- **Reminders** (Settings → Calendar, off by default): notifications N min before, `Record`
  action → `coordinator.start()`. Replaced wholesale on every change (`meety.reminder.` ids).
  Inert when run as a bare binary (`UNUserNotificationCenter` needs a bundle id).
- **Auto-join** (Settings → General, off by default): `MeetingAutoJoiner` keeps one timer for
  the next event with a meeting link that hasn't started (`MeetingAutoJoinPlanner`, pure) and
  opens the link with `NSWorkspace.open` (default browser) at its start, unless already over.

## Transcription (WhisperX server)

Server: `apps/api` of `~/Projects/innovation-transcript` (WhisperX + pyannote), on OVHcloud
AI Deploy (L4 GPU, sleeps after ~7 min idle, answers 503 for ~3 min 30 while waking up). Base URL
setting ends with `/api`, default `https://whisperx.atecna.fr/api` (a stored `ngrok-free.app` URL,
the old dead server, migrates to it at launch). API key (Settings → Transcription, stored in the
keychain, required by that server) goes in `X-API-Key`; every request also sends
`ngrok-skip-browser-warning`. Early wake-up: a recording matched to a calendar event (and
auto-transcribed) fires one `GET /status` 5 min before the event ends, or at stop if not done.

Automatic after a recording when Settings → General → Transcription is on (optionally only
for recordings with a calendar event: `transcriptionOnlyWithMeeting`, decided by
`SettingsStore.shouldAutoTranscribe`), or on demand
from the popover (Transcribe / Transcribe again on past meetings). `TranscriptionCoordinator`
runs one recording at a time from a queue. **Language** (`RecordingLanguage`, per recording): the one picked
in the live panel or with "Transcribe again" → language in the Library (`.library.json` `language`), else a guess
from the event title (`NLLanguageRecognizer` over fr/en/es/de, 0.97 prior on the setting, another language needs
≥ 0.9: without the prior "Point managers" read as English), else the setting. Forcing `fr` on an English call made
WhisperX *translate* half of it into French, hence conservative.
1. `TranscriptionHints` (pure) from the `.meeting.json` event: `minSpeakers = 1`,
   `maxSpeakers = invitees` (a range: `nbSpeaker` would force pyannote to find exactly that
   many voices); without an event `maxSpeakers` = the setting. `initialPrompt` = title +
   participant names + glossary setting + selected pack terms, the user's
   `CustomVocabularyPack`s (Settings → Transcription: "New Pack…", "Edit…" on its row, JSON in
   `customVocabularyPacks`) before the built-in `VocabularyPack`s (last, so the 400-char cut
   drops them first), quotes/`$`/backticks/control chars stripped, ≤ 400 chars.
2. `WhisperAPIClient.waitUntilAwake`: probe the public `GET /status` every 10 s while it answers
   502/503/504 or a transient network error ("Waking up the server…"), 25 min max
   (room for the PWA worker to switch GPUs, then restart the OVH app)
   (`serverDidNotWake`); any other answer goes on. Then `POST /process` (`outputFormat=json`),
   body streamed from a temp file → `<rec>.transcription-job.json` {jobId} so a relaunch resumes
   (`resumePending` at launch). A 502/503/504 on the upload probes again and resends (3 tries).
3. Poll `GET /jobs/{id}` every 2 s (max 900, i.e. 30 min); `[NN%]` in `lastLog` feeds the progress bar.
   502/503/504 and network errors are skipped, not fatal (2 jobs run at once, others stay `pending`).
4. `GET /jobs/{id}/result` → `<rec>.transcript.json` (raw) → `<rec>.txt` rendered (`TranscriptFiles.save`:
   JSON decoded once, off the main actor, like the multipart body written by `startTranscription`) →
   `DELETE /jobs/{id}` (audio and result gone from the server).
Network errors keep the job file (resumed next launch); a failed/unknown job deletes it
(Retry re-uploads). Cancel deletes the server job.

**Speaker names** (`SpeakerLabeler`, pure), in priority order: names typed in the
Speakers window (`<rec>.speakers.json`); "me" = the speaker whose words mostly (≥ 60 %,
25 pts ahead of the next) fall in windows where the mic is ≥ −40 dBFS and ≥ 10 dB above the
system audio (`<rec>.activity.json`, written by `AudioFileWriter` at finalize, not written
without a microphone); then, if exactly one speaker and one expected participant are left,
they match (names both sides of a 1:1). Rooms and laptop-speaker echo give no "me".
Thresholds are first guesses, to calibrate on real recordings. Renaming re-renders the
`.txt` from the JSON, no network.

**Settings tab layout**: language, vocabulary (with the `n/400` prompt counter), packs (checkboxes),
"Advanced options" (model, max speakers; Reset = `resetTranscriptionOptions`, keeps the server),
then the server: host + Edit… (sheet: URL + key) + Test Connection (`GET /status`). The compute
type is no longer shown (the server is a GPU, float16); `SettingsStore.migratedComputeType` resets any stored value to `float16` at launch.

Note: the app is **not sandboxed**. If sandboxing is ever enabled, add
`com.apple.security.network.client = true` (uploads) to the entitlements.

## Live Transcription (on-device)

Settings → General → Live transcription (on by default). While recording, what's said
shows up in a floating panel (opens at each session; `Transcript` in the popover) about
0.5 s after it's spoken, split **Me** (microphone) / **Them** (system tap), and final
segments are appended to `<rec>.live.md` as they come (crash-safe). No network, no model
to ship: Apple's `SpeechTranscriber` (locale from the Transcription language setting,
assets via `AssetInventory`, downloaded once by the system).
  Language: `RecordingLanguage` from the event title at `begin`; the header's language menu (`switchLanguage`)
  writes it to `.library.json` and restarts both analyzers (old ones cancelled, text already shown kept). The
  feeders live for the session and count samples, so a new analyzer's times are shifted by what was fed before it;
  audio read while it prepares is dropped.
- **Audio**: `AudioFileWriter` hands each source, already 48 kHz mono, to a `LiveAudioSink`
  on its queue (inserted restart silence included, so times match the file). The sink only
  yields into bounded `AsyncStream`s (`Constants.Live.maxBufferedChunks`, newest kept):
  live text can drop, the recording never does.
- **Engine**: `reportingOptions: [.volatileResults, .fastResults]` — `.fastResults` is what
  gives ~0.5 s; without it volatile text lags 5–6 s. Volatile results are ~final prefixes
  (≤ 1 % revised), finals cover long stretches (10–30 s), so the panel shows volatile text
  greyed and the file only gets finals. `AnalysisContext.contextualStrings` has no effect
  on `SpeechTranscriber` (measured), hence the term correction below.
- **Term correction** (`LiveTermCorrector`, pure but memoized per session: each run of ≤ 3 words is
  matched once, the volatile text repeats them): display only. `transcript` and `.live.md` keep Apple's
  raw text (and so do the panel's Copy, the MCP and the Library); the panel shows
  `LiveTranscriptionCoordinator.displayText` (the session's corrector, kept after the stop). French only
  (`language` starting with `fr`): the phonetic key is French, other languages are left as heard.
  Terms = `TranscriptionHints.terms` (other participants' name words, `personName` dropping
  "(Company)" and commas, capitalized title words, glossary entries, pack terms), minus any term
  sharing a word with the user's names (`LiveMentionDetector.isUserName`): a respelling never
  produces the user's name. Runs of 1–3 words vs each term on a simple French phonetic key, Levenshtein
  similarity ≥ 0.8, best score wins (longer run on a tie). Conservative: a word the lexicon knows
  (`NSSpellChecker` in the live language, injected, `@MainActor`; only asked about runs that would
  be rewritten), as written or lowercased, is never rewritten, nor a run of such words ("Laurence"
  stays, never "Laurent"; terms are filtered on the lowercased form only, so "Laurent" stays a term);
  a run led by a common word yields to the run starting at the next word unless it scores higher
  ("ou Le Roy" keeps "ou"); a word already spelled like a term stays; terms made only of common words
  are dropped. Known miss: homophones the lexicon doesn't know ("Ugo" → "Hugo"). Bench of Dec 2026
  (45 real meetings): name recall 0.67 → 0.76 (excerpts 0.49 → 0.57) but extra name occurrences
  93 → 129; these figures predate the guards above (as-written names, common-word lead, user's
  names out) and were not re-measured since. DictationTranscriber
  with a custom language model and a hybrid with another engine were measured and dropped.
- **Mention alert** (Settings → General → "Alert me when someone says my name", off by default,
  `liveMentionAlertEnabled` + `liveMentionNicknames`): `LiveMentionDetector` (pure) looks for the
  user's name in **Them** only, volatile included, on the raw text (before correction, so a
  respelling can't raise a false alert): the event's `isCurrentUser` participant, else
  `NSFullUserName()` (`personName`: no "(Company)", no commas), its first and last words alone
  only when ≥ 3 letters and unknown to the lexicon lowercased ("Pierre", "Le" don't stand alone),
  plus the comma-separated nicknames as typed (whole words, case/accents ignored). One notification
  per mention (body: the name said + the time, never the meeting's words), then quiet for
  `Constants.Live.mentionCooldown` (20 s of recording time); the segment is highlighted
  (`mentionedSegmentIDs`, recomputed at each result: a revised volatile without the name loses
  it). `UNUserNotificationCenter` is inert without a bundle id, like the reminders; authorization
  is asked when the setting is turned on (`GeneralSettingsTab` → `requestMentionAuthorization`).
- **Stop**: after the writer finishes, `end()` drains the feeders, finalizes both analyzers,
  waits for the last results; `Constants.Live.finalizationTimeout` (5 s) cancels past it.
  A stop while the model is still downloading cancels the setup instead of waiting.
- **Why Apple** (bench of Sept 2026 on an M4 Pro, 3 × 3 min of real meetings, hand-corrected
  refs): WER ≈ 18 % vs 16 % for Voxtral Realtime 960 ms (best, but GPU-bound: two streams
  fall behind real time), Parakeet v3 23 % (drifts to English, hallucinates in silences),
  Nemotron 3.5 fr 26 %, WhisperKit turbo too slow for two streams. Two Apple streams ran
  30 min with no latency drift, ~1 % CPU in-process (the work runs on the Neural Engine).
- **Panel UI**: the `NSPanel`'s content view is one `NSGlassEffectView` hosting the SwiftUI
  view; glass shows only in the transparent title bar row (status pill "Live" / "En direct" + elapsed time,
  Copy menu) and the "Back to live" pill. Under the text, `windowBackgroundColor` at 92 %
  keeps it readable over a video call. Rows: 2 pt speaker bar, label + time only at a turn
  start (`LiveTranscript.startsTurn`), volatile text at 55 % opacity; an utterance keeps its id
  from volatile to final. Text size ⌘+ / ⌘− (`SettingsStore.liveTranscriptFontSize`). Copy
  (finals only): menu all / last 5, 10, 30 min / Markdown, ⌘⇧C last 5 min; ⌘C is left to the
  text selection. First open on the right edge of the screen; closing it by hand *during a
  session* (`SettingsStore.livePanelClosedByUser`) stops the auto-open until the popover's
  Transcript button opens it again (closing it after the session ended doesn't). **Follow tail**
  (`LiveFollowTail`, pure): off only when the user scrolls up (a trackpad scroll phase, or for a
  wheel, which emits no phase, an upward move while neither content nor window changed size),
  back on at the bottom or via "Back to live", which adds a bottom content margin so it never hides the
  last line. Short content sits at the top (`.defaultScrollAnchor(.top, for: .alignment)`); only the
  initial offset and size changes anchor at the bottom. The pill shows "Preparing" in grey (orange =
  error); the recording's calendar event title (passed by `RecordingCoordinator` to `begin`) sits next to it while a
  session runs and is the panel's title.
  An unsupported language is named in the interface language (`unavailableStatus`, tested) with a "Change
  Language…" button to the Transcription tab.
- **Popover record button** is a flat red 36 pt disc (hover = slight brightness only), not tinted glass:
  `.glassProminent` / `.glassEffect(.tint)` render grey in the status-item popover (the app
  isn't activated when it opens, so its glass is drawn inactive).
- Known gap: with laptop speakers, "them" echoes into the mic and can show up under **Me**.

## MCP server (for LLM clients)

`MeetingRecorder mcp` (checked in `MeetyMain.main` before `NSApplication`) speaks MCP over stdio,
one JSON-RPC message per line, hand-written (`MCPServer`, zero dependency). It works on the
recordings folder with the app closed; stdout carries JSON-RPC only. Every tool reads, except two that
write: `save_notes` (`<rec>.notes.md` only) and `transcribe_file` (`.txt` + `.transcript.json` next to the file).
Arguments are typed (`MCPServer.Arguments`): a value of the wrong type is a tool error, not a default.
Install: `claude mcp add meety -- /Applications/Meety.app/Contents/MacOS/MeetingRecorder mcp`.
In the app: Settings → AI assistants (`MCPSettingsTab`) shows the Claude Code command and the
`mcpServers` JSON for Claude Desktop, both built by `MCPInstall` from `Bundle.main.executablePath`
(so they follow the copy of Meety that is running), each with a Copy button.
- `list_recordings(query?, client?, since?, until?, has_notes?, untranscribed?, limit?)` →
  `RecordingLibrary.load/search` (notes searched too); each line gives client, series and notes yes/no;
  `since`/`until` are ISO days (local, inclusive) or ISO date-times. `get_transcript(id)` → `.txt`,
  else `.live.md`; `get_notes(id)`; `save_notes(id, markdown)` → atomic write of `<rec>.notes.md` only,
  ≤ 200 KB (`LibraryNotes.maxSize`), blank refused; different notes already there go to the Trash first
  (`MCPServer.trash`, injected by tests; said in the tool description); its description asks for Summary / Decisions /
  Actions as `- [ ] Who: what (due date)` / Open questions; `get_live_transcript()` → the `*.partial.m4a` touched < 60 s ago (older = crash).
- `id` comes from the LLM: plain `meeting_*.m4a` filename only, no path, no `.partial` (one check,
  `recording(_:in:)`, for every tool taking an id).
- Live text = `.live.md` finals (10–30 s behind); the volatile text only exists in the app process.
- `transcribe_file(path, vocabulary?, speakers?, language?)` (`MCPTranscriber`) → any absolute file path: uploads it with
  the app's settings + keychain key (`vocabulary` = LLM-picked terms, prepended to the glossary), blocks until the job ends, writes `.transcript.json` + `.txt` next to the
  file (same sidecars as a recording) and returns the text. `language` (ISO code, validated) else
  `RecordingLanguage.resolve` for that file, else the setting. A file with both sidecars is not re-sent;
  a network error keeps `.transcription-job.json`, so a second call resumes the job.

## Recordings folder & Library

Recordings and every sidecar live flat in `~/Library/Application Support/Meety/Recordings/`
(`FileSystemUtilities.recordingsDirectory()`, fixed name so debug and release share it).
Up to 0.7 they were written to `~/Documents`: `RecordingsMigration` runs first in
`applicationDidFinishLaunching` (before listing recordings or resuming transcription jobs) and
moves every `meeting_*` file, grouped by recording (`groupKey` strips the sidecar suffix, titles
may contain dots). A group touched in the last 10 min is left for the next launch (another Meety
instance may be recording); an existing destination is never overwritten. Same volume ⇒ rename.

The Library window ("Library" / "Bibliothèque" everywhere, title included; popover → Library) has three columns: smart views, recordings by day, detail.
Views (`LibraryScope`, pure filters in `RecordingLibrary`): All, Pinned, This week, To review (not
transcribed, or a "Speaker N" / "Intervenant N" turn left in the `.txt`), Open actions, then Clients and Series.
Client = `.library.json` `client` if set ("File under client…", a sheet), else the most frequent
participant email domain that is neither the user's (`userDomain`: first `isCurrentUser` email of the
whole Library) nor a webmail. Series = `event.id` before "@" (the `calendarItemIdentifier` shared by
every occurrence), else the folded title; listed from two different start dates.
`<rec>.library.json` {pinned, client?, language?} is written only when not default; pin / client update the
entry in memory (no reload). Like every sidecar it is renamed by `RecordingEditor` (`<base>.*`);
`groupKey` must know its suffix (`RecordingsMigration`) for that. Search applies to the chosen
view and is in memory (fields folded for case and accents once at load, every word must match title,
participants with their emails, `.txt`, `.live.md` or `.notes.md`, 150 ms debounce), no index; a hit's snippet
comes from the matching turn ("Claire Martin · 00:18" + text). The popover's Play opens the Library on that recording and plays it, a click on a past meeting
just opens it (`LibraryWindowController.show(selecting:playing:)`), never the audio file. Detail tabs with no content are left out, except Notes.
**Notes** (`<rec>.notes.md`, written by an MCP client's `save_notes` or in the Library): first tab,
selected when the file exists. `LibraryNotes` (pure) splits it into lines: headings, bullets,
`- [ ]` / `- [x]` boxes (`NoteTask` = line, text, done), numbered items keep their number, a tab is one
level, ``` blocks render monospaced and their boxes don't count; inline styling by
`AttributedString(markdown:)`. Ticking a box re-reads the file and flips that line only if it still
holds that task in that state (else no-op), then writes atomically. Edit = plain `TextEditor`; Done
re-reads the file and asks Replace / Cancel if it changed since the editor opened (MCP write); Cancel /
Escape on a changed draft asks first; blank text moves the file to the Trash. The draft lives in
`LibraryNavigation.notesDrafts` ([audio URL: draft], follows a rename), so a tab or recording change
(popover included) keeps it and coming back reopens the editor on the Notes tab. ⌘⏎ is Done only
(Transcribe has no shortcut). A notes write re-reads
that one entry (`LibraryEntry.with(notes:)`), no folder reload. Without notes: explanation + "Write notes" + a button to
Settings → AI assistants (`onOpenAssistantSettings`, wired in `AppDependencies`). **Open actions**
(sidebar, badge = count): every unchecked box of the view's recordings, grouped by recording; the box
ticks it in the file, a click opens the recording. **Popover "Last time"**: under an upcoming / in-progress
meeting, `RecordingLibrary.lastTime(before:in:)` (pure) = newest recording of the same series started
before `start − 10 min`, else of the same client, with the open actions of that whole group; click →
Library on it. `CalendarMenuSection` loads the entries off main when `calendar.recordings` changes,
without audio headers (`load(_:withDuration: false)`, as `list_recordings` does).
Colors: "Me" (and the event's `isCurrentUser` name) `.meetyMe`, "Them" `.meetyThem`, others a
palette without red or pink; the speakers sheet uses the same names, numbering and colors. "Link to event" is a sheet: a reopened popover crashed on macOS 27. It reloads on `calendar.recordings` changes, when a
transcription ends and after an edit (speaker names included, also from the popover's speakers
window: `SpeakerNamesWindowController(onSaved:)` → `LibraryWindowController.reload()`). The detail shows speaker turns
(`LibraryTranscript`: `.transcript.json`, else the `.txt`; the `.live.md` the same way) and an
in-window player (`LibraryPlayer`, shared with the speakers sheet's 5 s samples): click a timestamp
to seek, space toggles play, ⌘G / ⇧⌘G walk the search matches. Speaker naming is a sheet here;
the popover still opens `SpeakerNamesWindowController`. Durations come from `AVAudioFile` at load.
Edits go through `RecordingEditor` (disabled while that recording is being transcribed):
rename (title in `.meeting.json` + every `<base>.*` file, timestamp kept, all names checked
before any move), re-link to another event of the same day (`CalendarMonitor.events(onDayOf:)`,
closest start first), remove a participant. All of them only touch `.meeting.json` (which the next
transcription reads for its hints) and re-render the `.txt` header; "Transcribe again" applies them.

## Localization

EN (default) + FR via `L10n` (`Bundle.resources`, **not** `Bundle.module`: the SwiftPM
accessor for an executable only looks at the `.app` root and at the compile machine's
absolute build path, so a CI-built release trapped on launch — 0.2.0-beta). Both `.strings` files must carry
identical key sets, and every key referenced from `Localization.swift`, `LibraryStrings.swift`, `SettingsStrings.swift` or
`StatusBarStrings.swift` must exist —
both enforced by `Tests/L10nParityTests.swift`. Format arguments go through
`L10n.string(_:arguments:)` (never pass a `[CVarArg]` to the variadic overload).
Plurals: one key per form (`….one` / `….other`) picked in `L10n`, never a `%@` suffix.
UI text: "…" (not "..."), no emoji, "System Settings" / "Réglages Système", no "Please" / "Veuillez".

### Design system

Native first. Text uses system text styles (`.body`, `.callout`, `.caption`…), not `.system(size:)`
(one exception: the live panel's transcript text, `.system(size: settings.liveTranscriptFontSize)`, since ⌘+ / ⌘−
set a point size no text style can follow);
hierarchy comes from weight and `.primary` / `.secondary` / `.tertiary`, accent = the system accent
color, no decorative gradients. `Theme.Spacing` (xs 4, s 8, m 12, l 16, xl 24) and `Theme.Radius`
(row 8, card 12) in `Utils/Theme.swift`; semantic colors `.meetyRecording` (red: the only
strong color, recording / live), `.meetyMe` (accent), `.meetyThem` (teal), `.meetyWarning` (orange).
Shared views in `Utils/SharedComponents.swift`: `StatusPill` (dot + label status), `MenuBanner`
(inline error / job in progress, `.quaternary` card, one `.borderedProminent` action), `IconButton`
(24 × 24 pt, `help` = tooltip + VoiceOver label). Every icon-only button gets an `.accessibilityLabel`.
Settings and onboarding are native `Form { Section }.formStyle(.grouped)` (`Toggle { title; help }`,
`LabeledContent`, help in section footers); the settings window is a toolbar-style `NSTabViewController`,
600 pt wide, sized to each tab (`preferredContentSize`, capped at 640 pt), Permissions badged while recording
is blocked. General → "Open at login" uses `SMAppService.mainApp` (hidden for a bare binary).

## Logging

`Log.<category>` (`app`, `capture`, `recording`, `teams`, `permissions`, `transcription`,
`settings`, `ui`, `calendar`) are `os.Logger`s with subsystem = bundle identifier. Interpolate
directly and mark what must stay readable in release with `privacy: .public`
(interpolated `String`s are private by default). Filter with
`--predicate 'subsystem == "…" AND category == "teams"'`.

## Code Signing & Distribution (GitHub Actions)

CI (`macos-26`, Xcode 26.5): `lint` (`scripts/check.sh lint`) and `test`
(`scripts/check.sh build`) on every push to `main`, PR and tag. A `v*` tag additionally
builds the arm64 binary, signs **inside-out without `--deep`** (resource bundle, then the
app with entitlements), creates + signs the DMG, notarizes via notarytool, staples and
creates the GitHub Release (AI-generated notes only); `scripts/release.sh` then updates
the Homebrew cask (`depends_on macos: :tahoe`).

The cask is `Casks/meety.rb` **in this repo** (no separate `homebrew-*` tap repo), so the
tap needs the explicit URL: `brew tap florianchevallier/meeting-recorder
https://github.com/florianchevallier/meeting-recorder`. Keep it `brew style`-clean
(post-install text goes in `caveats`, never `postflight`; `zap` never touches recordings).

```bash
./scripts/release.sh 0.2.0   # full release (tag → CI → cask)
scripts/check.sh lint                                                # what the CI lint job runs
swift format --in-place --recursive Sources Tests Package.swift      # fix formatting
```

**7 GitHub secrets required** (already configured): `DEVELOPER_ID_CERTIFICATE` (base64 P12),
`CERTIFICATE_PASSWORD`, `KEYCHAIN_PASSWORD`, `SIGNING_IDENTITY`, `APPLE_ID`,
`APPLE_TEAM_ID`, `APPLE_APP_PASSWORD`.

Release notes are AI-generated (Gemini, OpenAI fallback) from conventional commits
by `.github/scripts/generate-release-notes.py` (`GOOGLE_API_KEY` secret).

`debug_app.sh` signs the debug bundle with the first Apple Development identity found
(or `MEETY_SIGN_IDENTITY`) so TCC grants survive rebuilds; ad-hoc signing resets them.

## Testing

Swift Testing (`@Test`/`#expect`) in `Tests/`, run by CI on every push/PR/tag:
- `RecordingStateTransitionTests` — action × state matrix (incl. stop during starting)
- `CaptureErrorClassifierTests` — OSStatus → policy, FourCC rendering
- `HealthEvaluatorTests`, `CaptureStreamLayoutTests` — pure capture logic
- `AudioFileWriterTests` — real AAC encode of synthetic tap + mic (format, duration, silence)
- `TeamsMonitorTests` — fake source + `ManualClock`: debounce, flicker, reset, stop
- `TeamsMeetingDeciderTests`, `TeamsWindowClassifierTests`
- `PermissionMonitorTests` — fake probes + UUID `UserDefaults` suite
- `OnboardingDecisionTests`, `DefaultsKeyTests`, `IconStateTests`
- `CalendarMatcherTests`, `CalendarAgendaTests` (+ reminder planner), `MeetingMetadataTests`,
  `CalendarMonitorTests` (fake source)
- `FilenameGenerationTests`, `SettingsStoreTests`, `EndpointResolverTests`,
  `MultipartBuilderTests`, `TranscriptionStateMachineTests` (+ progress parsing), `L10nParityTests`
- `ServerWakeUpTests`, `TranscriptionCoordinatorTests` — `StubServer` (`URLProtocol`, one host per
  test) + `InstantClock`: 503 → 200 probe, timeout, 503 on upload / while polling, early wake-up
- `TranscriptionHintsTests`, `VocabularyPackTests`, `TranscriptTests` (server JSON shape), `SpeakerLabelerTests`,
  `TranscriptRendererTests`, `VoiceActivityRecorderTests`, `RecordingFilesTests`
- `LiveTranscriptTests` — volatile/final reducer, speaker interleaving, Markdown
- `RecordingLanguageTests` — title guess (plainly English vs mixed French titles), picked > title > setting
- `LiveTermCorrectorTests` (fictitious names, `Set` lexicon), `LiveMentionDetectorTests` — respelling, common
  words untouched, no double replacement, "Laurence" ≠ "Laurent", "ou Le Roy"; name variants, directory
  names, whole words, "them" only, cooldown; `LiveTranscriptionCoordinatorTests` — `handle` volatile → final:
  one highlight, one alert, no alert from a respelling, respelling on display only (injected
  `prepareLocale` / `notifyMention`)
- `LibraryTranscriptTests` — JSON / `.txt` / `.live.md` → turns, matches, duration format, highlight, speaker sample start
- `RecordingsMigrationTests` (temp dirs: groups, busy skip, no overwrite), `RecordingLibraryTests`, `RecordingEditorTests`
- `MCPServerTests` (+ `MCPInstallTests`) — JSON-RPC lines in/out on a temp recordings folder: tools, bad ids, live freshness,
  notes (only the sidecar written, size cap, replaced notes trashed through an injected trash), list filters
- `LibraryNotesTests` — blocks, tasks (CRLF), toggle (stale line refused), write / blank removes;
  `RecordingLibraryTests` also covers notes search, the Open actions scope and `lastTime`
- Tests needing `UserDefaults` use `ScratchDefaults.make()` (in-memory subclass), never
  `UserDefaults(suiteName:)`: cfprefsd persists every suite to `~/Library/Preferences`,
  asynchronously and even after the process exits, so cleanup can't keep up.

Manual smoke checklist after touching Capture: record 2 min with audio playing while
switching output to AirPods and back → one file, `restarting → restarted` in logs, both
voices audible, `<rec>.activity.json` present; Cmd-Q while recording → finalized in < 15 s; `tccutil reset All <bundle>`
then deny the prompt → Verify reports denied and the deep link opens the pane.

## Coding guidelines (Karpathy-inspired)

Source: https://github.com/multica-ai/andrej-karpathy-skills — behavioral
guidelines targeting common LLM coding mistakes (wrong silent assumptions,
overcomplication, non-surgical edits, weak success criteria).

**Tradeoff:** these bias toward caution over speed. For trivial tasks, use
judgment.

### 1. Think Before Coding

Don't assume. Don't hide confusion. Surface tradeoffs.

- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them — don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

### 2. Simplicity First

Minimum code that solves the problem. Nothing speculative.

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

### 3. Surgical Changes

Touch only what you must. Clean up only your own mess.

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it — don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: every changed line should trace directly to the user's request.

### 4. Goal-Driven Execution

Define success criteria. Loop until verified.

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
```
