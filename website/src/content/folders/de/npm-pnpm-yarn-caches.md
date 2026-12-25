---
title: "Kann ich den Cache von npm, pnpm und Yarn löschen? Pfade und Befehle"
description: Ja. Die Caches von npm, pnpm und Yarn halten nur Downloads, also ruft die nächste Installation sie erneut ab. Hier sind die Pfade, die richtigen Befehle und warum _npx anders ist.
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: Ja für die Download-Caches. Die nächste Installation ruft erneut ab. ~/.npm/_npx ist anders, weil npx Tools daraus ausführt.
comesBack: Ein Download bei der nächsten Installation, sodass Sie das Netz einmal für jedes genutzte Paket brauchen.
lightmac: „Bereinigen“ in der App nimmt die Download-Caches von npm, pnpm und Yarn, auch kürzlich verwendete. npx-Tools und der globale Yarn-Berry-Cache warten auf Sie.
measured: 65 MB in ~/.npm/_cacache und 13 GB im pnpm-Store (v3 5,3 GB, v10 148 MB, v11 7,7 GB), auf einem unserer Macs im Dezember 2026
---

Ja, Sie können die Caches von npm, pnpm und Yarn löschen. Sie halten Pakete, die der Manager heruntergeladen hat, also ist das schlimmste Ergebnis ein Download bei Ihrer nächsten Installation. Ihre Projekte, ihre `node_modules`-Ordner und ihre Lockfiles sind nicht darin. Der eine Ordner in demselben Bereich, der kein einfacher Cache ist, ist `~/.npm/_npx`, unten behandelt.

## Wo hält jeder Paketmanager seinen Cache?

| Manager | Standardpfad auf macOS | Fragen Sie das Tool |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

Die [Dokumentation](https://docs.npmjs.com/cli/v11/commands/npm-cache) von npm verortet den Cache auf POSIX-Systemen bei `~/.npm`, mit den Daten in einem Ordner namens `_cacache`. Die [Store-Einstellung](https://pnpm.io/settings/store) von pnpm ist standardmäßig `~/Library/pnpm/store` auf macOS, es sei denn, `$PNPM_HOME` oder `$XDG_DATA_HOME` ist gesetzt. Weicht Ihr Pfad ab, sind diese Variablen oder eine `storeDir`-Einstellung der Grund. Fragen Sie das Tool, wie in der Tabelle, statt anzunehmen.

## Wie leere ich den npm-Cache?

Führen Sie `npm cache clean --force` aus. Die Doku von npm nennt das Leeren „typischerweise unnötig“, weil der Cache selbstheilend ist und beschädigte Daten gelöscht und erneut abgerufen werden. Das Flag `--force` ist nötig, weil der Cache nur geleert werden sollte, um Festplattenplatz zurückzugewinnen.

Um ihn stattdessen zu prüfen, führen Sie `npm cache verify` aus. Es arbeitet offline, entfernt nicht mehr benötigte Daten und prüft die Integrität des Übrigen. Auf einem unserer Macs hielt `~/.npm/_cacache` 65 MB, also ist dies für viele der kleine.

## Wie leere ich den pnpm-Store?

Führen Sie `pnpm store prune` aus. Es entfernt Pakete, die kein Projekt im System nutzt. Die [Store-Doku](https://pnpm.io/cli/store) von pnpm sagt, das Bereinigen habe keine Nebeneffekte auf Ihre Projekte, und ein entferntes Paket werde bei Bedarf erneut heruntergeladen. Sie sagt auch, pnpm behalte alte Versionen nach einem Update, sodass ungenutzte Pakete sich aufstauen, bis Sie bereinigen.

pnpm spart Festplatte, indem es jede Datei in `node_modules` per [Hardlink](https://pnpm.io/symlinked-node-modules-structure) mit einer Kopie im Store verbindet. Das hat zwei Folgen. Das `node_modules` eines Projekts belegt für sich allein wenig zusätzlichen Platz. Und ein Paket, das ein beliebiges Projekt noch verlinkt, ist nicht ungenutzt, also lässt Prune es.

Auf einem unserer Macs war der Store 13 GB, in drei nach der Store-Version benannten Ordnern: v3 mit 5,3 GB, v10 mit 148 MB und v11 mit 7,7 GB. `pnpm store path` gibt den aus, den Ihr pnpm jetzt nutzt. Wir fanden keine pnpm-Doku, die die älteren Versionsordner erklärt, also behandeln Sie die anderen zwei als zu prüfende Überreste, nicht als durch Prune als sicher erwiesen. Sie sind Download-Daten wie der Rest, aber der Weg, sicher zu sein, ist `pnpm store path`, dann ein Blick darauf, was sonst daneben sitzt.

## Wie leere ich den Yarn-Cache?

In Yarn classic [leert `yarn cache clean`](https://classic.yarnpkg.com/en/docs/cli/cache) den globalen Cache, und das nächste `yarn install` füllt ihn erneut. `yarn cache dir` gibt aus, wo er ist, und `yarn cache list` führt die Pakete darin auf. Sie können auch Modulnamen angeben, um nur diese zu bereinigen.

In Yarn Berry verhält sich der Befehl anders. [`yarn cache clean`](https://yarnpkg.com/cli/cache/clean) entfernt standardmäßig den cache pro Projekt, `--mirror` entfernt stattdessen den globalen Mirror, und `--all` entfernt beide. Mit dem Standard `enableGlobalCache: true` speichert Yarn [Cache-Dateien in seinem globalen Ordner](https://yarnpkg.com/configuration/yarnrc) statt im Projekt, und `globalFolder` setzt, wo dieser ist. Führen Sie nach der Bereinigung `yarn install` aus.

## Warum ist ~/.npm/_npx anders?

Er ist kein Download-Cache in demselben Sinne. `npx` installiert ein Tool dort und führt es aus diesem Ordner aus. MCP-Server, die mit `npx` starten, sind ein Beispiel. Löschen Sie den Ordner, während einer läuft, verliert dieses Tool seine Module. npm hat eigene Befehle dafür: `npm cache npx ls` führt die Einträge auf, `npm cache npx rm` entfernt manche oder alle, und `npm cache npx info` zeigt einen. Beenden Sie zuerst die Tools, die ihn nutzen.

## Was LightMac mit diesen Caches tut

Der npm-Cache (`~/.npm/_cacache` und `_prebuilds`), der pnpm-Store und sein Metadaten-Cache, pnpm-`dlx`-Installationen und der Yarn-Classic-Cache sind Download-Caches, die „Bereinigen“ in der App nimmt, auch kürzlich verwendete. Der Befehl `clm` wartet, bis sie 3 Tage ungenutzt waren. `~/.npm/_npx` und der globale Yarn-Berry-Cache (`~/.yarn/berry/cache`) sind als Prüfung markiert, also warten sie auf Sie. Alles, was LightMac entfernt, geht in den Papierkorb, und Rückgängig legt es zurück. Die Liste steht in [Was LightMac bereinigt](/de/safety/).

Verwandt: Die Projektordner, die diese Caches speisen, stehen auf der [Seite zu node_modules](/de/folders/node-modules/), und die anderen Paket-Caches stehen in [dem Cache von Homebrew](/de/folders/homebrew-cache/) und [Gradle, Cargo und Maven](/de/folders/gradle-cargo-maven-caches/). Die Wartezeit für jeden steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- npm, [npm cache](https://docs.npmjs.com/cli/v11/commands/npm-cache). Standort, `clean --force`, `verify`, `npx`-Unterbefehle, Selbstheilung.
- pnpm, [pnpm store](https://pnpm.io/cli/store) und [Store-Einstellungen](https://pnpm.io/settings/store). `store path`, `store prune`, Standard-`storeDir`.
- pnpm, [Struktur verlinkter node_modules](https://pnpm.io/symlinked-node-modules-structure). Hardlinks zum Store.
- Yarn classic, [yarn cache](https://classic.yarnpkg.com/en/docs/cli/cache). `dir`, `list`, `clean`.
- Yarn, [yarn cache clean](https://yarnpkg.com/cli/cache/clean) und [.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc). `--mirror`, `--all`, `enableGlobalCache`, `globalFolder`.
- Lokal geprüft: `npm cache --help`, `du -sh`.
