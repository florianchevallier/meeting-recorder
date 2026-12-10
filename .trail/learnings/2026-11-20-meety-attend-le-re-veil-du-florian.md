---
title: Meety attend le réveil du serveur assez longtemps pour que le worker de la PWA débloque OVH
author: Florian
date: 2026-11-20
branch: main
id: l-b177439e
scope: repo
status: active
src: agent
touches:
  - AGENTS.md
---

## Decided
Meety attend jusqu'à 25 min le réveil du serveur de transcription. Quand le réveil est coincé sur OVH, c'est le worker de la PWA (dépôt whisper-front-pwa) qui débloque l'app : 5 min par GPU sur trois GPU, puis arrêt et relance, soit environ 21 min au pire.

## Tried and ruled out
Raccourcir le délai du worker à 2 min : après un changement de GPU, OVH peut retélécharger l'image (vu jusqu'à 3 min 30), et le worker basculerait en plein démarrage normal.

## Watch out
Si on change le délai ou la liste des GPU du worker, revoir l'attente de Meety en même temps.

In the code:
- Constants.Transcription.wakeTimeout (25 min)
- côté PWA : OVHAI_STUCK_AFTER_SECONDS (300 par défaut), OVHAI_FLAVORS
