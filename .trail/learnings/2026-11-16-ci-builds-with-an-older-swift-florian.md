---
title: "CI builds with an older Swift than the Mac, so code that compiles locally can fail there"
author: Florian
date: 2026-11-16
branch: main
cost: { minutes: 7, tokens: 25113 }
id: l-a44a2860
scope: repo
status: active
src: agent
touches:
  - Tests/ServerWakeUpTests.swift
  - CLAUDE.md
  - Sources/MCP/MCPTranscriber.swift
  - Sources/Resources/en.lproj/Localizable.strings
  - Sources/Resources/fr.lproj/Localizable.strings
  - Sources/Settings/SettingsStore.swift
  - Sources/StatusBar/RecordingCoordinator.swift
  - Sources/Transcription/EndpointResolver.swift
  - Sources/Transcription/TranscriptionCoordinator.swift
  - Sources/Transcription/TranscriptionModels.swift
---

## Decided
The CI pins Xcode 26.5 (Swift 6.2) while the dev Mac builds with Xcode 27.x. Keep test and source
code to syntax Swift 6.2 accepts; a green `scripts/check.sh` locally does not prove the CI compiles.

## Tried and ruled out
- `$0` used inside a `defer` in a closure (`Mutex.withLock { defer { $0 += 1 }; return $0 }`):
  accepted by Xcode 27, rejected by 6.2 ("anonymous closure argument not contained in a closure").
  Name the closure parameter instead.

## Watch out
Bumping the CI to Xcode 27 is three `xcode-version` lines, but the same workflow signs and
notarizes releases, and runner availability of Xcode 27 on `macos-26` was not checked.

In the code: .github/workflows/ci.yml (`xcode-version: '26.5'`), Tests/ServerWakeUpTests.swift (Counter.next).
