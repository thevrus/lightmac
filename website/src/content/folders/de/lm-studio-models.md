---
title: "Wo speichert LM Studio Modelle, und kann ich sie löschen?"
description: Ja. LM Studio hält Modelle in ~/.lmstudio/models, einen Ordner pro Herausgeber und Modell. Laden Sie sie mit lms get erneut herunter und ändern Sie den Ordner in „Meine Modelle“.
date: 2026-12-18
path: ~/.lmstudio/models
safe: Ja, sobald Sie den erneuten Download akzeptieren. Entfernen Sie ein Modell aus „Meine Modelle“ oder löschen Sie seinen Ordner.
comesBack: Ja, mit lms get oder dem In-App-Downloader. Die Wartezeit ist der Download.
lightmac: Nur Prüfung. Modelle stehen niemals in der Bereinigung mit einem Klick. „Bereinigen“ in der App nimmt Server-Protokolle und App-Caches.
measured: Leer auf einem unserer Macs im Dezember 2026 (8 KB)
---

LM Studio hält heruntergeladene Modelle in `~/.lmstudio/models`, und ja, Sie können sie löschen. Jedes lädt aus der App oder mit `lms get` erneut herunter. Sie sind groß, also ist der echte Preis die Wartezeit, und der Ordner lohnt einen Blick, wenn Ihnen Platz fehlt.

## Wo ist der Ordner für LM-Studio-Modelle?

Die Import-Anleitung von LM Studio zeigt das Layout als `~/.lmstudio/models/`, dann einen Herausgeber-Ordner, einen Modell-Ordner und die Modelldatei darin. Ihr Beispiel ist `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`. Dieses Layout folgt der Benennung von Modellen von Hugging Face.

Die Doku von LM Studio nennt den Standardpfad nicht als Regel, also prüfen Sie den Reiter „Meine Modelle“ für den Ordner, den Ihre Kopie nutzt. Der Reiter ist auch der Ort, an dem der Ordner geändert wird. Auf dem gemessenen Mac war `~/.lmstudio/models` 8 KB und leer, also haben wir keine Größenzahl.

LightMac schaut auch an einem zweiten Ort, `~/.cache/lm-studio/models`. Dieser Pfad ist ein LightMac-Detail und stammt nicht aus der Doku von LM Studio.

## Wie liste ich die Modelle auf der Festplatte auf?

```
lms ls
```

Die CLI-Doku von LM Studio beschreibt es als Auflistung der auf Ihre Maschine heruntergeladenen Modelle, mit Größe, Architektur und Parametern. `lms ls --detailed` zeigt mehr pro Modell, `--llm` und `--embedding` filtern nach Art, und `--json` ist für Skripte.

## Wie lade ich ein Modell erneut herunter?

```
lms get <model>
```

Die Doku beschreibt `lms get` als Suche und Download. Fügen Sie `@` und eine Quantisierung hinzu, um eine zu wählen, zum Beispiel `llama-3.1-8b@q4_k_m`. `--gguf` und `--mlx` begrenzen die Auswahl auf ein Format. Ohne Modellname zeigt es vom Team gewählte Empfehlungen.

## Wie lösche ich ein Modell?

Löschen Sie es in der App oder entfernen Sie seinen Ordner unter dem Modellverzeichnis. Wir fanden keinen `lms`-Befehl zum Entfernen eines Modells in der CLI-Doku von LM Studio, deren Liste lokaler Modelle chat, get, import, load, ls und ps umfasst. Wir können Ihnen also keinen nennen.

## Wie ändere ich das Modellverzeichnis?

Die Download-Anleitung von LM Studio sagt, Sie ändern das Modellverzeichnis im Reiter „Meine Modelle“. Verschieben Sie die vorhandenen Herausgeber-Ordner in demselben Layout in das neue Verzeichnis oder laden Sie erneut herunter. `lms ls` liest den dort gesetzten Ordner.

## Was schreibt LM Studio sonst noch?

| Was | Wo | Kommt zurück |
| --- | --- | --- |
| Modelle | `~/.lmstudio/models` | Erneut herunterladen |
| Server-Protokolle | `~/.lmstudio/server-logs` | Wird geschrieben, während der Server läuft |
| App-Caches | In `~/Library/Caches` | Wird von der App neu aufgebaut |

Chats sind ein anderer Ordner, `~/.lmstudio/conversations`, laut der Chat-Doku von LM Studio. Sie sind Ihre eigenen Daten und kein Cache.

## Was LightMac mit LM Studio tut

Modelle in `~/.lmstudio/models` und `~/.cache/lm-studio/models` stehen in der Prüfung. LightMac zeigt sie und wartet auf Sie, weil jedes ein großer Download ist. Server-Protokolle in `~/.lmstudio/server-logs` sind Müll und gehen in die Bereinigung mit einem Klick, und „Bereinigen“ in der App nimmt die App-Caches, auch kürzlich verwendete. Der Befehl `clm` wartet, bis sie 3 Tage ungenutzt waren. Alles, was LightMac entfernt, geht in den Papierkorb, und Rückgängig legt es zurück. Die vollständige Liste steht in [Was LightMac bereinigt](/de/safety/).

Ein Modell, das Sie auch andernorts gezogen haben, belegt zweimal Platz: Siehe [Ollama-Modelle](/de/folders/ollama-models/) und den [Hugging-Face-Cache](/de/folders/huggingface-cache/). Die Wartezeit für jeden Entwicklerordner steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- LM Studio, [Modelle importieren](https://lmstudio.ai/docs/app/advanced/import-model). Das Layout `~/.lmstudio/models/`.
- LM Studio, [Ein LLM herunterladen](https://lmstudio.ai/docs/app/basics/download-model). Das Modellverzeichnis in „Meine Modelle“ ändern.
- LM Studio, [lms get](https://lmstudio.ai/docs/cli/local-models/get) und [lms ls](https://lmstudio.ai/docs/cli/local-models/ls). Flags und Nutzung.
- LM Studio, [CLI](https://lmstudio.ai/docs/cli). Die Liste der `lms`-Befehle.
- LM Studio, [Chat](https://lmstudio.ai/docs/app/basics/chat). Der Gespräche-Ordner.
