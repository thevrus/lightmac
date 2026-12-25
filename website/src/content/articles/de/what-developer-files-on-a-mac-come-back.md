---
title: "Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt"
description: DerivedData, Simulatoren, node_modules und Docker-Images kommen meist zurück. Archive, Volumes und eine fehlende Lockfile tun das nicht. Hier ist die Wartezeit für jedes.
date: 2026-12-10
updated: 2026-12-18
---

Die meisten großen Entwicklerordner auf einem Mac kommen zurück. Die nützliche Frage ist, wie lange Sie warten und welche Ordner kein Cache sind. DerivedData wird bei der nächsten Kompilierung neu aufgebaut. Ein `node_modules`-Baum kommt aus einer Lockfile zurück. Ein Xcode-Archiv kommt nicht zurück. Ein Docker-Volume ebenso wenig oder ein Projekt ohne Lockfile.

## Kann ich Xcode DerivedData löschen?

Ja. `~/Library/Developer/Xcode/DerivedData` ist Build-Ausgabe: kompilierte Produkte, der Index, Protokolle und Paket-Checkouts. Ihr Quellcode, Ihre Git-Historie und Ihre Archive sind nicht darin.

Xcode 27 hat einen Menüpunkt „Derived Data löschen“ hinzugefügt. Im [WWDC26 Xcode-Labor](https://developer.apple.com/videos/play/wwdc2026/8013/) dankte ein Zuschauer dem Team dafür, nach Jahren des manuellen Löschens des Ordners. Die Antwort des Xcode-Teams ist es wert, sie zu behalten: Kein Platz mehr auf der Festplatte ist ein echter Grund, es zu tun, und ebenso ein hängender Build. Sie sagten auch, sie glaubten nicht, dass Sie es tun müssen sollten. Es zu löschen ist oft ein Workaround für einen Bug, Ihren oder ihren, und wenn derselbe Fehler zurückkommt, sollten Sie ihnen einen Bericht statt einer Gewohnheit schicken.

Nutzen Sie dieses Menü für das Projekt, das Sie geöffnet haben. Leeren Sie den Ordner stattdessen im Finder, beenden Sie Xcode zuerst. Der nächste Build jedes Projekts ist ein vollständiger Build, und die Indizierung beginnt von vorn. Das ist der ganze Preis.

Ist das Projekt selbst verschwunden, gibt es nichts neu aufzubauen. LightMac behandelt diesen DerivedData-Ordner aus diesem Grund als Müll. Ein Ordner, dessen Projekt noch auf der Festplatte liegt, ist der Fall mit der Wartezeit.

## Kann ich iOS DeviceSupport und Xcode-Archive löschen?

DeviceSupport, ja. Archive, nein. `~/Library/Developer/Xcode/iOS DeviceSupport` (und der danebenliegende watchOS-Ordner) hält Debug-Symbole für Geräte, die Sie angesteckt haben. Stecken Sie dasselbe Gerät erneut an, kopiert Xcode sie erneut. Das ist eine Wartezeit, keine verlorene Datei.

Archive sind der andere Ordner in demselben Bereich, und sie sind kein Cache. Ein Archiv ist ein Build, den Sie exportiert oder hochgeladen haben. LightMacs Hinweis zu dieser Zeile lautet: „Builds, die Sie ausgeliefert haben; behalten Sie die, die Sie vielleicht zum Debuggen brauchen.“ Werfen Sie eines nur weg, wenn Sie sicher sind, dass Sie die Symbole dieses Builds nie wieder brauchen. Nichts erstellt es neu.

## Kann ich iOS-Simulatoren löschen?

Nur die, die nicht mehr starten können, es sei denn, Sie wissen, was auf den anderen ist. Ein Simulator-Gerät unter `~/Library/Developer/CoreSimulator/Devices` enthält die Apps und Daten, die Sie darauf gelegt haben. Das ist näher an einem Telefon als an einem Cache. LightMac überlässt einen Simulator, der noch starten kann, Ihrer Auswahl. Einer, den simctl als nicht verfügbar meldet, dessen Runtime nicht installiert ist, kann nie starten. Dieser ist sicher als kalt zu behandeln.

Die Runtimes selbst sind groß. Entfernen Sie eine, die Sie nicht mehr starten, aus Xcode oder mit `simctl`, eine Runtime nach der anderen. Ziehen Sie den CoreSimulator-Ordner nicht in den Papierkorb. Aufzulisten, was installiert ist, liest nur:

```
xcrun simctl runtime list
```

## Kann ich node_modules löschen?

Ja, wenn das Projekt eine Lockfile hat. Ein `node_modules`-Ordner enthält die installierten Abhängigkeiten eines Projekts. [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/) erfordert eine `package-lock.json` (oder `npm-shrinkwrap.json`), entfernt die vorhandenen Inhalte von `node_modules` und installiert exakt, was die Lockfile sagt. Es schreibt keine neue Lockfile. Yarn, pnpm und Bun haben ihre eigenen Lockfiles und tun dieselbe Aufgabe. Die Wartezeit ist die Installation, und sie braucht das Netz, wenn die Pakete nicht bereits zwischengespeichert sind.

Keine Lockfile neben dem Projekt bedeutet, nichts kann diesen Baum so zurückbringen, wie er war. LightMac bietet diesen Ordner nicht an. Ein Projekt, dessen Lockfile uncommittete Änderungen hat, bleibt ebenfalls Ihnen überlassen. Die Abhängigkeitsliste ist ihr eigener Bildschirm mit eigener Schaltfläche. Die Bereinigung mit einem Klick nimmt die Ordner eines Projekts nur, wenn sich 90 Tage lang keine Datei im Projekt geändert hat und nichts es geöffnet hat. Die Details stehen in [Kann ich node_modules in alten Projekten löschen?](/de/folders/node-modules/).

Der Download-Cache des Paketmanagers ist ein anderer Ordner: npms Cache, Yarns, pnpm-Store. Die nächste Installation füllt ihn erneut. Den Cache zu löschen löscht nicht das `node_modules` des Projekts, und `node_modules` zu löschen leert den Cache nicht. Zehn Kopien eines Baums können zudem Festplattenblöcke teilen, sodass eine Schlagzeile, die ihre Größen addiert, nicht der zurückgegebene Platz ist.

## Wie gebe ich Docker-Platz frei, ohne Daten zu verlieren?

Images und Build-Cache kommen beim nächsten Pull oder Build zurück. Volumes tun das nicht. Sie halten Datenbanken und andere Daten, die Sie in Docker erstellt haben. `docker system df` zeigt, was zurückgewinnbar ist. `docker system prune` entfernt gestoppte Container, ungenutzte Netzwerke, baumelnde Images und Build-Cache und fragt zuerst. Lassen Sie Volumes aus diesem Befehl heraus.

Die Disk-Image-Datei `Docker.raw` ist keines davon. Finder kann ihre maximale Größe zeigen statt der genutzten Bytes, und sie zu löschen wirft jedes Image und jeden Container weg. Diese Unterscheidung steht in [Warum Mac-Speicherzahlen nach dem Löschen von Dateien nicht übereinstimmen](/de/articles/why-mac-storage-numbers-disagree/). Docker zu beenden, wenn Sie fertig sind, ist die Geschwindigkeitsfrage, in [Warum ist mein Mac langsam?](/de/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Wo speichert Ollama Modelle, und kann ich sie löschen?

[Ollama speichert Modelle in `~/.ollama/models`](https://docs.ollama.com/faq) auf einem Mac, es sei denn, `OLLAMA_MODELS` zeigt andernorts hin. `ollama ls` listet sie auf. `ollama rm` entfernt ein Modell. Nutzen Sie das, statt Dateien im Ordner von Hand zu löschen. Die Modelle kommen mit `ollama pull` zurück. Sie sind groß und keine Protokolle. LightMac nimmt sie nicht in die Bereinigung mit einem Klick.

Hugging Face hält den Hub-Cache standardmäßig in `~/.cache/huggingface/hub`. Der Ordner darüber, `~/.cache/huggingface`, ist `HF_HOME`, und [Hugging Face sagt, dieser Ordner hält Ihr Token und den Cache.](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) Die Token-Datei ist `~/.cache/huggingface/token`. Löschen Sie ein Modell aus dem Hub-Cache oder mit `hf cache rm`. Lassen Sie die Token-Datei, wo sie ist.

## Die Wartezeit, in einer Tabelle

| Was | Kommt zurück? | Die Wartezeit |
| --- | --- | --- |
| DerivedData, Projekt noch auf der Festplatte | Ja, nächster Build | Ein vollständiger Build und ein neuer Index |
| DerivedData, Projekt verschwunden | Nichts neu aufzubauen | Keine |
| Geräteunterstützungs-Symbole | Ja, nächstes Mal, wenn Sie dieses Gerät anstecken | Die Kopie, die Xcode macht |
| Archive | Nein | Behalten Sie jeden Build, den Sie vielleicht noch debuggen müssen |
| Simulator, der noch starten kann | Die Daten darauf sind Ihre | Ihre Entscheidung |
| Simulator, dessen Runtime verschwunden ist | Nur, wenn Sie diese Runtime neu installieren | Ein Download von mehreren Gigabyte |
| `node_modules` mit einer Lockfile | Ja | `npm ci` oder das Äquivalent für Yarn, pnpm oder Bun |
| `node_modules` ohne Lockfile | Nein | Lassen Sie es |
| npm-, Yarn- oder pnpm-Cache | Ja, nächste Installation | Ein Download |
| Docker-Images und Build-Cache | Ja, nächster Pull oder Build | Der Download oder der Build |
| Docker-Volumes | Nein | Lassen Sie sie |
| Ollama- oder Hugging-Face-Modelle | Ja, ein Download | Oft ein langer. Das Hugging-Face-Token bleibt |

Jeder Ordner hat seine eigene Seite mit dem genauen Pfad, den Befehlen und dem, was LightMac damit tut, unter [Ordner](/de/folders/).

Sagt eine Zeile, der Ordner komme nicht zurück, gehört er nicht in eine Bereinigung mit einem Klick. Die Dateien, die ein Bereiniger ablehnen muss, selbst wenn sie neben einem Cache liegen, stehen in [Was ein Mac-Bereiniger niemals löschen darf](/de/articles/what-a-mac-cleaner-must-never-delete/).

## Quellen

- Apple, [Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/), WWDC26-Sitzung 8013. Der Menüpunkt „Derived Data löschen“ und warum das Xcode-Team lieber hätte, dass Sie ihn nicht brauchen.
- npm, [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/). Erfordert eine Lockfile, entfernt vorhandene Inhalte von `node_modules`, schreibt die Lockfile nicht neu.
- Ollama, [FAQ: wo Modelle gespeichert werden](https://docs.ollama.com/faq). Auf macOS `~/.ollama/models`.
- Hugging Face, [Umgebungsvariablen](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME` hält Token und Cache. Standard `~/.cache/huggingface`.
- Docker Docs, [FAQs zu Docker Desktop für Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Was `docker system prune` entfernt und was das Löschen des Disk-Images zerstört.
