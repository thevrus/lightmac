---
title: "Wo speichert Ollama Modelle auf einem Mac, und kann ich sie löschen?"
description: Ollama hält Modelle in ~/.ollama/models. Entfernen Sie eines mit ollama rm und ziehen Sie es später erneut. Löschen Sie Dateien nicht von Hand, und OLLAMA_MODELS verschiebt den Ordner.
date: 2026-12-18
path: ~/.ollama/models
safe: Ja, sobald Sie den erneuten Download akzeptieren. Nutzen Sie ollama rm, nicht Finder, damit Ollamas eigene Aufzeichnungen korrekt bleiben.
comesBack: Ja, mit ollama pull. Die Wartezeit ist der Download, und die Modelle sind groß.
lightmac: Nur Prüfung. Modelle stehen niemals in der Bereinigung mit einem Klick. „Bereinigen“ in der App nimmt Ollama-Protokolle und seine App-Caches.
measured: 46 GB in ~/.ollama/models auf einem unserer Macs, drei Modelle mit 7,7 GB, 18 GB und 23 GB (Dezember 2026)
---

Ollama speichert Modelle in `~/.ollama/models` auf einem Mac. Sie können jedes davon entfernen, weil `ollama pull` eines erneut herunterlädt. Nutzen Sie dafür `ollama rm`, damit Ollamas eigene Liste mit der Festplatte schritthält.

## Wo hält Ollama seine Modelle?

Die FAQ von Ollama gibt `~/.ollama/models` auf macOS an. Auf einem unserer Macs hielt dieser Ordner 46 GB für drei Modelle mit 7,7 GB, 18 GB und 23 GB, und `ollama list` zeigte alle zuletzt vor zwei Monaten geändert. Darin sahen wir Ordner `blobs` und `manifests`. Die Blobs sind nach Hash benannte Dateien, also können Sie aus Finder nicht sagen, welches Modell welche Datei besitzt.

## Wie sehe und entferne ich Modelle?

```
ollama list
ollama rm MODEL
```

`ollama list` zeigt jedes Modell mit seiner Größe und seiner Änderungszeit. Der Hilfetext von `ollama rm` lautet „Remove a model“ und nimmt einen oder mehrere Modellnamen, also ist `ollama rm gemma4` die Form, die die CLI-Doku von Ollama nutzt.

Um eines zurückzubekommen:

```
ollama pull MODEL
```

## Kann ich Dateien im Blobs-Ordner von Hand löschen?

Tun Sie es nicht. Die Blob-Namen sind Hashes, und Ihre Manifeste zeigen auf sie. Eine von Hand entfernte Datei kann ein Modell zurücklassen, das noch in `ollama list` erscheint und nicht läuft. `ollama rm` entfernt ein Modell durch Ollama, das weiß, was es besitzt. Wir konnten die Doku von Ollama dazu nicht finden, wie Blobs zwischen Modellen geteilt werden, also lassen wir dieses Detail aus und sagen nur dies: Nutzen Sie den Befehl.

## Wie verschiebe ich die Modelle auf ein anderes Laufwerk?

Setzen Sie `OLLAMA_MODELS` auf den gewünschten Ordner. Die FAQ von Ollama sagt, wenn Sie Ollama als macOS-App ausführen, setzen Sie Umgebungsvariablen mit `launchctl` und starten Sie dann die App neu:

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

Kopieren oder ziehen Sie die Modelle erneut in den neuen Ordner, weil der neue Standort leer beginnt. Nach einem Umzug ist das alte `~/.ollama/models` der zu leerende Ordner.

## Lohnt es sich, selten genutzte Modelle zu entfernen?

Meist ja, wenn Ihnen Platz fehlt. Drei Modelle belegten 46 GB auf jenem Mac, und jedes ist einen Download bekannter Größe entfernt. Ein Modell, das Sie letzte Woche geöffnet haben, ist nicht zu entfernen. Ein Modell von vor zwei Monaten, das Sie seither nicht ausgeführt haben, ist es.

| Was | Wo | Kommt zurück |
| --- | --- | --- |
| Modelle | `~/.ollama/models` | `ollama pull MODEL`, ein vollständiger Download |
| Protokolle | `~/.ollama/logs` | Wird erneut geschrieben, während Ollama läuft |
| App-Caches | `~/Library/Caches/com.electron.ollama`, `~/Library/Caches/ollama` | Wird von der App neu aufgebaut |

## Was LightMac mit Ollama tut

Modelle stehen in der Prüfung. Sie sind groß und kein Cache, also zeigt LightMac sie und wartet auf Ihre Auswahl. Ollamas Protokolle in `~/.ollama/logs` sind Müll und gehen in die Bereinigung mit einem Klick. „Bereinigen“ in der App nimmt die App-Caches in `~/Library/Caches/com.electron.ollama` und `~/Library/Caches/ollama`, auch kürzlich verwendete. Der Befehl `clm` wartet, bis sie 3 Tage ungenutzt waren. Alles, was LightMac entfernt, geht in den Papierkorb, und Rückgängig legt es zurück. Die vollständige Liste steht in [Was LightMac bereinigt](/de/safety/).

Andere lokale Modellordner arbeiten auf dieselbe Weise: [LM-Studio-Modelle](/de/folders/lm-studio-models/) und [der Hugging-Face-Cache](/de/folders/huggingface-cache/) warten beide auf Sie. Führen Sie auch Dockers Modell-Runner aus, siehe [Docker.raw](/de/folders/docker-raw/). Die Wartezeit für jeden Entwicklerordner steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- Ollama, [FAQ](https://docs.ollama.com/faq). Modellstandort auf macOS, `OLLAMA_MODELS` und das Setzen von Variablen mit `launchctl` für die Mac-App.
- Ollama, [CLI-Referenz](https://docs.ollama.com/cli). `ollama pull`, `ollama rm`, `ollama ls`.
- `ollama --help` und `ollama rm --help`, lokal ausgeführt. Befehlsliste und die Nutzungszeile von `rm`.
