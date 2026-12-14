---
title: "La langue de transcription se choisit par enregistrement, devinée prudemment par le titre"
author: Florian
date: 2026-12-14
branch: feature/recording-language
cost: { minutes: 10, tokens: 244913 }
id: l-2d6e710f
scope: repo
status: active
src: agent
touches:
  - Sources/Transcription/RecordingLanguage.swift
  - Sources/Library/RecordingLibrary.swift
  - Sources/Transcription/TranscriptionCoordinator.swift
  - Sources/LiveTranscription/LiveTranscriptionCoordinator.swift
  - Sources/Library/LibraryDetail.swift
  - Sources/Library/LibraryDetailRows.swift
  - Sources/Settings/TranscriptionSettingsTab.swift
  - Sources/MCP/MCPTranscriber.swift
  - Sources/MCP/MCPServer.swift
  - Sources/LiveTranscription/LiveLanguageMenu.swift
---

## Decided
La langue de transcription se choisit pour chaque enregistrement, plus seulement dans le réglage global. L'ordre : la langue choisie à la main (menu du panneau live pendant le call, ou « Retranscrire » en choisissant une langue dans la Bibliothèque), sinon une langue devinée d'après le titre de l'événement, sinon le réglage. La même langue sert au live Apple, à WhisperX et au MCP transcribe_file (paramètre language). Pourquoi : sur un call en anglais, WhisperX avec --language=fr a traduit la moitié du call en français, et le live français était illisible.

## Tried and ruled out
- Bascule manuelle seule : écartée, la devinette par le titre corrige déjà la plupart des calls en anglais sans rien faire.
- Détection automatique par WhisperX (language=auto côté serveur) : écartée, il fallait modifier et redéployer le serveur, et le live Apple ne sait de toute façon pas détecter la langue.
- NLLanguageRecognizer sans a priori sur les titres : trop de faux positifs anglais sur des titres français mêlés d'anglais (« Point managers » 0.98, « Synchro … service » 0.92). Forcer l'anglais sur une réunion en français ferait traduire la réunion par WhisperX.

## Watch out
La devinette est volontairement prudente : a priori de 0.97 sur la langue du réglage, et il faut au moins 0.9 pour en choisir une autre. Mesuré en décembre 2026 sur environ 45 vrais titres, seul le titre vraiment anglais a passé (0.95) ; le pire titre français mêlé d'anglais est resté à 0.78. Elle vaut aussi pour les anciens enregistrements au moment de les retranscrire.

In the code: Sources/Transcription/RecordingLanguage.swift (prior 0.97, threshold 0.9), LibraryState.language dans .library.json, LiveTranscriptionCoordinator.switchLanguage (feeders pour toute la session, décalage des horodatages = samplesFed / 48 kHz), RetranscribeMenu, MCPTranscriber language.
