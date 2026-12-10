---
title: Un Meety signé ad hoc reste refusé en Accessibilité alors que le réglage est coché
author: Florian
date: 2026-12-07
branch: fix/settings-width
cost: { minutes: 1, tokens: 1542 }
id: l-cec1bca6
scope: repo
status: active
src: agent
touches:
  - debug_app.sh
  - Info.plist
  - Casks/meety.rb
---

## Decided
Pour réparer, réinstaller le cask notarisé plutôt que de recocher le réglage. Le recocher ne suffit pas, parce qu'un binaire signé ad hoc n'est reconnu que par son cdhash, qui change à chaque build. TCC garde l'autorisation de l'ancien hash : le réglage reste coché, mais AXIsProcessTrusted renvoie false et Meety affiche « Ouvrir Préférences ». Une icône vide devant l'app dans la liste en est le signe. Après la réinstallation, lancer `tccutil reset Accessibility com.meetingrecorder.meety`, puis accorder de nouveau l'autorisation.

## Watch out
Ne pas lancer debug_app.sh en mode release sans certificat de signature, sinon /Applications/Meety.app, l'app de prod, est remplacée par un build ad hoc. Le 2026-12-07, Meety affichait 0.1.17 dans son Info.plist alors que le cask en était à 0.12.0. Ne pas corriger non plus l'erreur FrozenStringLiteralComment que brew style 7.x signale en local sur Casks/meety.rb : la CI ne la signale pas, puisqu'elle est verte avec ce même cask.

In the code: debug_app.sh (SIGN_IDENTITY, cherche « Apple Development|Developer ID Application|Meety Debug »), `codesign -d -r- /Applications/Meety.app` montre « designated => cdhash » quand c'est ad hoc.
