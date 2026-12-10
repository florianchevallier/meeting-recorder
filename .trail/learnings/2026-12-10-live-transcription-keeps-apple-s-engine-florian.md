---
title: "Live transcription keeps Apple's engine and fixes names only on screen"
author: Florian
date: 2026-12-10
branch: main
cost: { minutes: 25, tokens: 49144 }
id: l-a3dbd56d
scope: repo
status: active
src: agent
touches:
  - Casks/meety.rb
  - README.md
  - Sources/LiveTranscription/LiveTermCorrector.swift
---

## Decided
Live transcription stays on Apple SpeechTranscriber. Calendar and glossary names are respelled phonetically in the panel only. The bench of 2026-12-09 compared the live text with WhisperX on 45 real meetings, which is only a rough reference: WhisperX echoes names from its prompt. Name recall went from 0.67 to 0.76, but false replacements went from 93 to 129. So the respelled text is only displayed, and `.live.md` keeps Apple's raw text: an LLM that reads that file together with the participant list can fix the names itself, while a wrong substitution can't be undone.

## Tried and ruled out
- DictationTranscriber with a custom language model (`customizedLanguage`): term recall 0.25 to 0.45, below plain SpeechTranscriber (0.49). At weight 1.0 the word error rate rose to 0.79.
- `contextualStrings` on SpeechTranscriber: no measurable effect.
- Re-decoding each final segment with Orukeet (Parakeet): recall +4 points (0.49 to 0.53), but it needs a ~740 MB runtime and the app has no dependencies. Hex's `transcribe` CLI ignores its vocabulary.
- Streaming models (Nemotron 3.5, Voxtral Realtime): worse than Apple on our real meetings, or GPU-bound with two streams.

## Watch out
The phonetic key is French: it turned female first names into male ones (Laurence to Laurent) until a word the spell checker knows, as written or in lowercase, became exempt. "Ugo" still becomes "Hugo". Mention alerts must be detected on the raw text, otherwise a respelling can trigger a false "someone said your name".

In the code: Sources/LiveTranscription/LiveTermCorrector.swift, LiveMentionDetector.swift, LiveTranscriptionCoordinator.swift (displayText).
