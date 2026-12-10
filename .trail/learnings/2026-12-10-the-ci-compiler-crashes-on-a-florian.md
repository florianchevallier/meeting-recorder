---
title: The CI compiler crashes on a method reference passed as a SwiftUI setter
author: Florian
date: 2026-12-10
branch: main
cost: { minutes: 1, tokens: 0 }
id: l-f5aed558
scope: repo
status: active
src: agent
touches:
  - Sources/Settings/GeneralSettingsTab.swift
---

## Decided
Pass a closure literal, never a method reference, where SwiftUI expects a setter or action closure (for example `Binding(get:set:)`). The CI compiler (Swift 6.3.3, Xcode 26.6) crashed in IR generation with "SmallVector unable to grow" on the reabstraction thunk that a method reference needs for an `@isolated(any)` setter. Swift 6.4 on the dev Mac compiled the same code without a warning, so the crash only showed up on the release tag, after the local checks had all passed.

## Watch out
A CI log ending in "compile command failed due to signal 6" names the file being compiled and the SIL function. Demangle the function with `xcrun swift-demangle` to find the construct that triggers it. No Xcode 26.x is installed locally, so a fix can only be checked by running the CI. A job that reports "not acquired by Runner ... capacity constraints" is a GitHub queue problem, not the code, and the gh token can't rerun it (it needs admin rights).

In the code: Sources/Settings/GeneralSettingsTab.swift openAtLogin (`set: { setOpenAtLogin($0) }`).
