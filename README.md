# Meety

Meety enregistre vos réunions sur Mac depuis la barre de menus : l'audio système (Teams, Zoom, Meet…) et votre micro dans un seul fichier M4A, avec démarrage automatique sur les réunions Teams, transcription en direct sur le Mac et transcription complète optionnelle.

Pour qui : quiconque veut garder une trace fiable de ses réunions sans jongler entre plusieurs outils.

[![Swift](https://img.shields.io/badge/Swift-6.2-orange.svg)](https://swift.org)
[![Platform](https://img.shields.io/badge/Platform-macOS%2026+-blue.svg)](https://www.apple.com/macos/)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

## Fonctionnalités

- **Enregistrement audio** : audio système par les « process taps » de Core Audio (pas de capture d'écran ni de vidéo) et micro, mixés en un seul fichier AAC mono 48 kHz. Un changement de périphérique (AirPods, casque USB) relance la capture sans fermer le fichier.
- **Réunions Teams** : l'enregistrement démarre tout seul quand une fenêtre de réunion Teams est ouverte et que le micro est actif.
- **Calendrier** : les réunions du jour dans le menu, les enregistrements nommés d'après l'événement, des rappels et l'ouverture automatique du lien de réunion (optionnels).
- **Transcription en direct** : sur le Mac, sans réseau, dans un panneau flottant séparé « Moi » / « Eux ». Les noms des participants y sont corrigés à l'affichage, et une alerte peut vous prévenir quand quelqu'un dit votre nom.
- **Transcription complète** (optionnelle) : envoi à un serveur WhisperX avec identification des intervenants, puis le texte `.txt` à côté de l'enregistrement.
- **Bibliothèque** : tous les enregistrements, recherche plein texte, vues par client et par série de réunions, lecteur, notes et actions à cocher.
- **Assistants IA** : un serveur MCP intégré permet à Claude (ou à un autre client MCP) de lire les transcriptions et d'écrire les notes d'une réunion.

## Configuration requise

- macOS 26 (Tahoe) ou plus récent, Mac Apple Silicon uniquement.
- Pour compiler : Xcode 26 ou plus récent (Swift 6.2).

## Installation

### Homebrew (recommandé)

Le cask vit dans ce dépôt, d'où l'URL explicite :

```bash
brew tap florianchevallier/meeting-recorder https://github.com/florianchevallier/meeting-recorder
brew install --cask meety
```

Mise à jour : `brew update && brew upgrade --cask meety`.

### Téléchargement direct

Téléchargez le DMG depuis la [dernière release](https://github.com/florianchevallier/meeting-recorder/releases/latest) et glissez Meety dans Applications. L'app est signée et notarisée par Apple.

## Utilisation

Au premier lancement, une fenêtre guide les autorisations :

| Autorisation | Pourquoi | Obligatoire |
|---|---|---|
| Micro | Enregistrer votre voix | Oui |
| Enregistrement audio système | Capturer le son des autres apps ; macOS la demande au premier enregistrement | Oui |
| Accessibilité | Détecter les fenêtres de réunion Teams | Pour l'enregistrement auto |
| Calendrier | Nommer les enregistrements, rappels | Non |

Pour enregistrer, cliquez sur l'icône de Meety dans la barre de menus, puis sur le bouton d'enregistrement. Pendant l'enregistrement, l'icône devient un point rouge ; la durée s'affiche dans le menu.

Les enregistrements et leurs fichiers associés (transcriptions, notes) sont dans `~/Library/Application Support/Meety/Recordings/`, nommés `meeting_<date>_<titre de la réunion>.m4a`. Le menu ouvre ce dossier et la Bibliothèque.

### Assistants IA (MCP)

Réglages → Assistants IA donne la commande à copier. Pour Claude Code :

```bash
claude mcp add meety -- /Applications/Meety.app/Contents/MacOS/MeetingRecorder mcp
```

## Confidentialité

- L'enregistrement et la transcription en direct restent sur votre Mac.
- La transcription complète, si vous l'activez, envoie l'audio au serveur configuré dans Réglages → Transcription. Le job et l'audio y sont supprimés une fois le texte récupéré.
- Aucune télémétrie.

## Développement

```bash
git clone https://github.com/florianchevallier/meeting-recorder.git
cd meeting-recorder
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer   # toolchain Xcode, pas les Command Line Tools
swift build && ./.build/debug/MeetingRecorder
swift test
scripts/check.sh          # ce que lance la CI : lint + build, tests, sanitizers, code mort
```

Projet SwiftPM sans dépendance. Le code est rangé par domaine dans `Sources/` : `Capture/`, `StatusBar/`, `TeamsDetection/`, `Calendar/`, `LiveTranscription/`, `Transcription/`, `Library/`, `MCP/`, `Settings/`. L'architecture détaillée est dans [CLAUDE.md](CLAUDE.md), les règles de contribution dans [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

MIT, voir [LICENSE](LICENSE).
