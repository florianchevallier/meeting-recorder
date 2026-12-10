---
title: The release script reports success even when it skipped the build watch and the cask update
author: Florian
date: 2026-11-16
branch: main
cost: { minutes: 2, tokens: 15244 }
id: l-bc2737ce
scope: repo
status: active
src: agent
touches:
  - Casks/meety.rb
  - scripts/release.sh
  - update_formula.sh
---

## Decided
When the release script cannot use the GitHub CLI, it only pushes the tag, then still prints
"RELEASE SUCCESS" and "Homebrew cask updated automatically". Read its log: on "GitHub CLI not
available", watch the tag's run yourself and update the cask by hand once the DMG is published.

## Watch out
`gh` worked in an interactive shell but the script, run in the background, did not see it; cause not
investigated. The script also refuses a dirty tree (tracked files only).

In the code: scripts/release.sh (check_requirements, wait for the run, update cask),
update_formula.sh v<X.Y.Z> then commit "chore: update Meety to vX.Y.Z" and push;
`gh run list --json databaseId,headBranch` filtered on headBranch == "vX.Y.Z", then `gh run watch`.
