---
title: "Kann ich den Hugging-Face-Cache löschen? Wo Modelle und Tokens liegen"
description: Ja. ~/.cache/huggingface/hub hält erneut herunterladbare Modelle und Datensätze. Nutzen Sie hf cache rm, um sie zu entfernen, und lassen Sie die Token-Datei im Ordner darüber in Ruhe.
date: 2026-12-18
path: ~/.cache/huggingface
safe: Ja für hub, datasets und xet, die bei nächster Nutzung erneut herunterladen. Nein für die Token-Datei daneben.
comesBack: Ja. Das nächste Mal, wenn eine Bibliothek ein Modell oder einen Datensatz anfordert, lädt sie ihn erneut herunter.
lightmac: Nur Prüfung. hub, datasets und xet werden aufgeführt, niemals in der Bereinigung mit einem Klick, und die Token-Datei steht nie auf der Liste.
measured: Leer auf einem unserer Macs im Dezember 2026 (0 Bytes)
---

Ja, Sie können löschen, was im Hugging-Face-Cache ist. `~/.cache/huggingface/hub` hält Modelle und Datensätze, die beim nächsten Mal, wenn etwas sie anfordert, erneut heruntergeladen werden. Die eine Datei, die Sie behalten sollten, ist das Token, das im Ordner darüber sitzt.

## Wo speichert Hugging Face Modelle auf einem Mac?

Standardmäßig in `~/.cache/huggingface/hub`. Die Doku von Hugging Face nennt den Ordner darüber `HF_HOME` und sagt, er hält Ihr Token und den Cache. Ist `XDG_CACHE_HOME` gesetzt und `HF_HOME` nicht, wird das Home zu `$XDG_CACHE_HOME/huggingface`.

| Ordner oder Datei | Variable | Was sie hält |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | Die Eltern der folgenden |
| `hub` | `HF_HUB_CACHE` | Modelle, Datensätze und Spaces vom Hub |
| `datasets` | `HF_DATASETS_CACHE` | Von der Bibliothek `datasets` geladene Datensätze |
| `xet` | `HF_XET_CACHE` | Upload-Shards und Staging-Daten der Xet-Speicherschicht |
| `assets` | `HF_ASSETS_CACHE` | Dateien, die andere Bibliotheken cachen, etwa vorverarbeitete Daten |
| `token` | `HF_TOKEN_PATH` | Ihr Zugangstoken |

Der Cache auf dem gemessenen Mac war leer, also gibt es keine Größenzahl dafür. Modelle sind routinemäßig mehrere GB groß, weshalb dieser Ordner einen Blick auf einem Mac wert ist, der `transformers` oder `diffusers` ausgeführt hat.

## Wie sehe ich, was im Cache ist?

```
hf cache ls
```

Standardmäßig gruppiert er nach Repository und gibt Größe, letzten Zugriff und letzte Änderungszeit aus. Fügen Sie `--revisions` hinzu, um jeden Snapshot aufzuführen. Filter nehmen Größen und Alter, etwa `--filter "size>1GB"` und `--filter "accessed>30d"`. `--sort size:desc` stellt die größten zuerst.

## Wie lösche ich sicher einen Teil davon?

Nutzen Sie `hf cache rm`. Es nimmt ein Repository wie `model/bert-base-cased` oder einen Revisions-Hash, fragt vor dem Löschen und hat eine Vorschau:

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

Es löscht dauerhaft, also gibt es keinen Papierkorb-Schritt. Um alles zu leeren, was seit einem Jahr nicht genutzt wurde, kombiniert die Doku es mit `ls`:

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

Um eine Datei zu entfernen, etwa eine einzelne GGUF-Quantisierung, übergeben Sie eine `hf://`-Datei-URI. Hugging Face sagt, die Datei werde erneut heruntergeladen, wenn sie das nächste Mal gebraucht wird.

`hf cache prune` entfernt Revisionen, auf die kein Zweig oder Tag zeigt, übrige `.incomplete`-Dateien abgebrochener Downloads und gemeinsame Blobs, die kein gecachtes Repository nutzt. Es nimmt auch `--dry-run`.

## Warum ist der Cache-Ordner voller Symlinks?

In jedem Repository-Ordner hält `snapshots` Symlinks, die auf Dateien in `blobs` zeigen. Eine Datei, die in zwei Revisionen gleich ist, wird einmal gespeichert. Darum kann das handschriftliche Löschen eines Snapshot-Ordners die Blobs zurücklassen, und darum ist `hf cache rm` der bessere Weg. Es löscht Blobs nur, wenn keine andere gecachte Revision sie nutzt. Hugging Face schreibt auch eine Datei `CACHEDIR.TAG`, damit Sicherungs-Tools wissen, der Ordner sei erneut herunterladbar.

## Kann ich den xet-Ordner löschen?

Ja. Die Anleitung von Hugging Face sagt, um den von Xet genutzten Platz zurückzugewinnen oder ein Cache-Problem zu debuggen, können Sie das Verzeichnis `xet` vollständig entfernen. Es hält Shards und Staging-Daten für Uploads, und heruntergeladene Dateien bleiben in `hub`. Wurde ein Upload abgebrochen, muss er möglicherweise von vorn beginnen.

## Kann ich die Token-Datei löschen?

Das können Sie, aber dann sind Sie abgemeldet, und gegatete oder private Modelle laden erst wieder herunter, wenn Sie sich erneut anmelden. LightMac führt sie nie auf. Die Datei ist `~/.cache/huggingface/token` oder wohin `HF_TOKEN_PATH` zeigt. Ist `HF_TOKEN` in Ihrer Umgebung gesetzt, hat dieser Wert Vorrang vor der Datei.

## Was LightMac mit dem Hugging-Face-Cache tut

`~/.cache/huggingface/hub`, `datasets` und `xet` stehen in der Prüfung. Sie werden mit ihren Größen gezeigt und warten auf Ihre Auswahl, da ein großes Modell ein langsamer Download ist. Sie sind nicht Teil der Bereinigung mit einem Klick. Die Token-Datei steht nie auf der Liste. Alles, was LightMac entfernt, geht in den Papierkorb, und Rückgängig legt es zurück. Die vollständige Liste steht in [Was LightMac bereinigt](/de/safety/).

Führen Sie Modelle lokal aus, haben Sie wahrscheinlich mehr als einen Speicher: [Ollama](/de/folders/ollama-models/) und [LM Studio](/de/folders/lm-studio-models/) halten je eine eigene Kopie eines Modells, das Sie auch hier gezogen haben. Die Wartezeit für jedes steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- Hugging Face, [Caching verstehen](https://huggingface.co/docs/huggingface_hub/guides/manage-cache). Standardstandort, Ordnerlayout, `hf cache ls`, `rm`, `prune`, das Verzeichnis `xet`, `CACHEDIR.TAG`.
- Hugging Face, [Umgebungsvariablen](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME`, `HF_HUB_CACHE`, `HF_XET_CACHE`, `HF_ASSETS_CACHE`, `HF_TOKEN`, `HF_TOKEN_PATH`, `XDG_CACHE_HOME`.
