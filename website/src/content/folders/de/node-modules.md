---
title: "Kann ich node_modules in alten Projekten löschen? Zuerst Lockfile prüfen"
description: Ja, wenn das Projekt eine Lockfile hat. npm ci oder Ihr Paketmanager installiert denselben Baum erneut. Ohne Lockfile kann nichts ihn exakt wiederherstellen.
date: 2026-12-18
path: <project>/node_modules
safe: Ja, wenn eine Lockfile daneben liegt. Ohne Lockfile können dieselben Versionen nicht wiederhergestellt werden, also lassen Sie ihn.
comesBack: Bei der nächsten Installation, aus der Lockfile. Sie braucht das Netz, es sei denn, der Cache des Paketmanagers hat die Pakete.
lightmac: Wird auf seinem eigenen Bildschirm aufgeführt. Die Bereinigung mit einem Klick nimmt ihn nur, wenn sich 90 Tage lang keine Datei im Projekt geändert hat, nichts das Projekt geöffnet hat und eine Lockfile ihn neu erstellen kann.
---

Ja, Sie können `node_modules` in einem Projekt löschen, das Sie eine Weile nicht berührt haben, solange eine Lockfile daneben liegt. Der Ordner hält die installierten Abhängigkeiten eines Projekts. Die Lockfile zeichnet exakt auf, welche Versionen das waren. Mit `package.json` und der Lockfile baut eine Installation denselben Baum neu auf. Ohne die Lockfile kann sie das nicht.

## Ist es sicher, node_modules zu löschen?

Es ist sicher, wenn das Projekt `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml` oder `yarn.lock` hat. Ihr Quellcode ist nicht in `node_modules`. Prüfen Sie zuerst drei Dinge:

1. Die Lockfile existiert und liegt im Projektordner, nicht nur in einem übergeordneten Ordner.
2. Sie haben keine Dateien in `node_modules` bearbeitet. Ein dort von Hand angelegter Patch geht verloren.
3. Die Lockfile hat keine uncommitteten Änderungen. Hat sie welche, passt die nächste Installation möglicherweise nicht zum Baum, den Sie löschen.

## Wie bekomme ich node_modules zurück?

Mit npm führen Sie `npm ci` aus. Seine [Dokumentation](https://docs.npmjs.com/cli/v11/commands/npm-ci) sagt, es brauche eine vorhandene `package-lock.json` oder `npm-shrinkwrap.json`, entfernt ein bereits vorhandenes `node_modules` und endet mit einem Fehler, wenn Lockfile und `package.json` nicht übereinstimmen, statt die Lockfile neu zu schreiben. pnpm und Yarn lesen ihre eigenen Lockfiles und installieren auf dieselbe Weise aus ihnen.

Pakete kommen aus dem Download-Cache des Managers, wenn sie darin sind, und aus dem Netz, wenn sie es nicht sind. Haben Sie auch diesen Cache geleert, ist die erste Installation ein vollständiger Download. Beide Ordner stehen auf [der Seite zu npm-, pnpm- und Yarn-Caches](/de/folders/npm-pnpm-yarn-caches/).

## Wie finde ich node_modules-Ordner auf meinem Mac?

Dieser Befehl liest nur. Er führt jeden `node_modules`-Ordner unter einem Verzeichnis auf, ohne in sie hineinzugehen:

```
find ~/Developer -name node_modules -type d -prune
```

Ersetzen Sie `~/Developer` durch den Ort, an dem Ihre Projekte liegen. Um Größen zu sehen, leiten Sie die Liste in `du` um:

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

Ihr ganzes Home-Verzeichnis so zu durchsuchen ist langsam. Beginnen Sie mit dem Ordner, in dem Sie Code halten.

## Warum summieren sich viele node_modules-Ordner auf weniger als ihre Größen?

Mit pnpm sind Dateien in `node_modules` Hardlinks zu einer Kopie im Store. Die [Dokumentation](https://pnpm.io/symlinked-node-modules-structure) von pnpm sagt, jede Datei jedes Pakets in `node_modules` ist ein Hardlink zum contentadressierbaren Store, und die symbolischen Links bauen nur den Abhängigkeitsgraphen auf. Zwei Projekte mit demselben Paket teilen die Festplattenblöcke. Also gibt das Löschen des `node_modules` eines pnpm-Projekts wenig frei, und die Zahlen in einer Auflistung können sich auf mehr summieren, als Sie zurückbekommen.

npm und Yarn classic kopieren Dateien, sodass der Ordner jedes Projekts seinen eigenen Platz belegt. Darum sind alte npm-Projekte die großen.

| Fall | Löschen? | Was zurückkommt |
| --- | --- | --- |
| Lockfile, keine lokalen Bearbeitungen | Ja | Dieselben Versionen, bei der nächsten Installation |
| Keine Lockfile | Lassen Sie ihn | Eine neue Installation kann neuere Versionen wählen |
| Lockfile mit uncommitteten Änderungen | Schauen Sie zuerst | Was die bearbeitete Lockfile sagt |
| pnpm-Projekt | Gibt wenig frei | Links zum Store, in Sekunden zurück |

## Was LightMac mit node_modules tut

LightMac führt Abhängigkeitsordner auf ihrem eigenen Bildschirm mit eigener Schaltfläche auf. Die Bereinigung mit einem Klick nimmt die Ordner eines Projekts nur, wenn all dies gilt: Keine Datei im Projekt hat sich 90 Tage lang geändert, nichts hat das Projekt geöffnet (ein Editor, ein Terminal, ein laufendes `node`), eine Lockfile kann sie neu erstellen, und nichts von Ihnen liegt darin. Ein Projekt ohne Lockfile wird niemals angeboten, und eines, dessen Lockfile uncommittete Änderungen hat, wird Ihnen überlassen. Abhängigkeiten zu entfernen berührt niemals Ihren Quellcode. Was LightMac entfernt, geht in den Papierkorb, und Rückgängig legt es zurück. Siehe [Was LightMac bereinigt](/de/safety/).

Die eigenen Caches der Paketmanager sind getrennt und werden getrennt geleert: [npm-, pnpm- und Yarn-Caches](/de/folders/npm-pnpm-yarn-caches/). Ein weiterer Cache, der sich während Ihrer Arbeit füllt, ist [der von Homebrew](/de/folders/homebrew-cache/). Die Wartezeit für jeden steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- npm, [npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci). Erfordert eine Lockfile, entfernt vorhandene Inhalte von `node_modules`, meldet einen Fehler bei Nichtübereinstimmung.
- pnpm, [Struktur verlinkter node_modules](https://pnpm.io/symlinked-node-modules-structure). Dateien sind Hardlinks in den Store.
