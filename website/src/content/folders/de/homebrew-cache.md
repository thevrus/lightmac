---
title: "Kann ich den Homebrew-Cache löschen? brew cleanup und wo er liegt"
description: Ja. ~/Library/Caches/Homebrew hält nur Downloads. Führen Sie brew cleanup aus, fügen Sie --prune=all hinzu, um ihn zu leeren, und nutzen Sie -n zuerst, um zu sehen, was ginge.
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: Ja. Er hält heruntergeladene Bottles, Casks und Metadaten. Installierte Software lebt andernorts.
comesBack: Ein Download, das nächste Mal, wenn Sie ein Paket neu installieren oder aktualisieren, dessen Datei entfernt wurde.
lightmac: „Bereinigen“ in der App nimmt Homebrew-Downloads (Downloads und Cask), auch kürzlich verwendete.
measured: 2,7 GB in ~/Library/Caches/Homebrew, davon waren 2,3 GB Downloads, auf einem unserer Macs im Dezember 2026
---

Ja, Sie können den Homebrew-Cache löschen. `~/Library/Caches/Homebrew` hält die Dateien, die Homebrew heruntergeladen hat, also kostet ihr Entfernen einen Download, wenn Sie dieses Paket später neu installieren. Ihre installierten Formeln und Casks liegen im Präfix von Homebrew, nicht in diesem Ordner. Der sicherste Weg, ihn zu leeren, ist Homebrews eigenes `brew cleanup`.

## Wo ist der Homebrew-Cache?

Fragen Sie Homebrew:

```
brew --cache
```

Auf macOS ist der Standard `~/Library/Caches/Homebrew`. Die [Homebrew-Manpage](https://docs.brew.sh/Manpage) sagt, `$HOMEBREW_CACHE` setzt ihn („Nutzen Sie dieses Verzeichnis als Download-Cache“), also bedeutet eine andere Antwort, dass diese Variable gesetzt ist. Auf einem unserer Macs war der Ordner 2,7 GB groß, und 2,3 GB davon waren in `downloads`.

## Was entfernt brew cleanup?

Laut `brew help cleanup` entfernt es veraltete Lock-Dateien und veraltete Downloads für alle Formeln und Casks sowie alte Versionen installierter Formeln. Mit Namen dahinter tut es dies nur für diese Pakete. Es entfernt auch Downloads, die älter als 120 Tage sind. Sie können diese Grenze mit `$HOMEBREW_CLEANUP_MAX_AGE_DAYS` ändern.

Ein einfaches `brew cleanup` ist absichtlich konservativ. Ein Download, der aktuell ist oder für die installierte Version gilt, kann bleiben.

## Wie gebe ich am meisten Platz frei?

Nutzen Sie die Optionen, in dieser Reihenfolge:

| Befehl | Was er tut |
| --- | --- |
| `brew cleanup -n` | Trockenlauf. Zeigt, was entfernt würde, entfernt nichts. |
| `brew cleanup` | Die oben beschriebene Standard-Bereinigung. |
| `brew cleanup --prune=all` | Entfernt alle Cache-Dateien. `--prune=<Tage>` entfernt die, die älter als so viele Tage sind. |
| `brew cleanup -s` | Leert den Cache, einschließlich Downloads für die neuesten Versionen. Downloads für installierte Formeln und Casks bleiben dennoch erhalten. |
| `brew cleanup --prune-prefix` | Bereinigt nur Symlinks und Verzeichnisse aus dem Präfix und entfernt keine anderen Dateien. |

Führen Sie zuerst `brew cleanup -n` aus. Das `-n` steht für `--dry-run`, und es ist der eine Befehl hier, der Sie nichts kosten kann.

Wollen Sie den Ordner ganz weg haben, gibt derselbe Hilfetext `rm -rf "$(brew --cache)"`. Das überspringt den Papierkorb, und die einfachen Befehle oben erledigen die Aufgabe mit weniger Risiko.

## Bereinigt Homebrew sich selbst?

Teilweise. Nach `brew install`, `brew upgrade` und `brew reinstall` führt Homebrew eine Bereinigung für die berührten Pakete aus, es sei denn, `$HOMEBREW_NO_INSTALL_CLEANUP` ist gesetzt. Eine vollständige Bereinigung läuft auch nach der Anzahl Tage in `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, was standardmäßig 30 ist. Weil diese Läufe an Installationen und Upgrades gebunden sind, behält ein Mac, auf dem Sie selten `brew` nutzen, alte Downloads lange. So erreicht ein Cache einige Gigabyte.

## Was geschieht, wenn ich ihn lösche und neu installiere?

Nichts geht kaputt. Homebrew lädt die Bottle- oder Cask-Datei erneut herunter. Sie zahlen die Download-Zeit.

## Was LightMac mit dem Homebrew-Cache tut

LightMac behandelt `~/Library/Caches/Homebrew/downloads` und den Ordner `Cask` als Downloads, die erneut abgerufen werden können, und „Bereinigen“ in der App nimmt sie, auch kürzlich verwendete. Der Befehl `clm` wartet, bis sie 3 Tage ungenutzt waren. Alles, was es entfernt, geht in den Papierkorb, und Rückgängig legt es zurück. Das Bereinigen führt niemals `brew install`, `uninstall` oder `upgrade` aus. Was es bereinigen darf, steht in [Was LightMac bereinigt](/de/safety/).

Die anderen Paket-Caches stehen auf ihren eigenen Seiten: [npm, pnpm und Yarn](/de/folders/npm-pnpm-yarn-caches/) und [Gradle, Cargo und Maven](/de/folders/gradle-cargo-maven-caches/). Die Wartezeit für jeden steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- Homebrew, [Manpage](https://docs.brew.sh/Manpage). Optionen von `brew cleanup`, `brew --cache`, `HOMEBREW_CACHE`, `HOMEBREW_CLEANUP_MAX_AGE_DAYS`, `HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, `HOMEBREW_NO_INSTALL_CLEANUP`.
- Lokal geprüft: `brew help cleanup`, `brew --cache`, `du -sh`.
