---
title: "Kann ich Xcode-Archive löschen? Warum Apple sagt, ausgelieferte Builds zu behalten"
description: Nur, wenn der Build nicht im App Store oder in TestFlight ist. Apple sagt, das Archiv jedes vertriebenen Builds zu behalten, weil Absturzberichte sein dSYM brauchen.
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: Nur für Builds, die Sie nie ausgeliefert haben. Apple sagt, das Archiv jedes vertriebenen Builds zu behalten.
comesBack: Nein. Ein Archiv ist ein einmalig erstellter Build. Derselben Quellcode später neu zu bauen gibt nicht dasselbe dSYM.
lightmac: Nur Prüfung, niemals mit einem Klick. LightMac führt Archive auf, und auch .xcarchive-Dateien in Projekten, zu Ihrer Entscheidung.
---

Nur, wenn Sie diesen Build nie ausgeliefert haben. `~/Library/Developer/Xcode/Archives` hält die Archive, die Sie mit Produkt > Archiviert haben, und Apples Anweisung in der Xcode-Dokumentation ist unverblümt: „Sie müssen das Xcode-Archiv für jeden Build Ihrer App, den Sie vertreiben, behalten.“ Anders als bei den meisten Entwicklerordnern erstellt nichts ein Archiv erneut.

## Was ist in einem Xcode-Archiv?

Ein Archiv ist ein Build Ihrer App mit seinen Debugging-Informationen, gespeichert als `.xcarchive`-Bundle. Apples [Ein Archiv Ihrer App erstellen](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app) sagt, beim Vertreiben packt Xcode die Inhalte des Archivs für die gewählte Methode neu. Beim Archivieren [sammelt Xcode alle Binaries und `dSYM`-Dateien](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information) für Ihre App und speichert sie darin.

Sie sehen sie im Archives-Organizer: Fenster > Organizer, wählen Sie Ihre App und klicken Sie unter Produkte auf Archive. Die Dateien sitzen unter dem Pfad oben, also zeigt Finder sie ebenfalls.

## Warum sagt Apple, Archive zu behalten?

Für Absturzberichte. Eine Binary und ihre `dSYM`-Datei sind durch eine Build-UUID aneinander gebunden, und die beiden sind nur kompatibel, wenn die UUIDs identisch sind. Bauen Sie denselben Quellcode erneut mit einer anderen Xcode-Version oder anderen Build-Einstellungen und die UUIDs stimmen nicht überein. Apples Seite sagt, „die `dSYM`-Dateien für die bestimmten Builds, die Sie vertreiben“ zu behalten.

Ohne das passende dSYM ist ein Absturzbericht eine Liste von Hexadezimal-Adressen. Xcode fügt Symbolnamen zu Absturzberichten hinzu, wenn die richtigen dSYM-Dateien auf dem Mac sind. Apple sagt auch, ohne das Archiv „könnten Sie womöglich ein Problem aus Absturzberichten nicht diagnostizieren.“

## Welche Archive sind sicher zu löschen?

| Archiv | Sicher zu löschen? |
| --- | --- |
| Ein Build, den Sie nie hochgeladen oder exportiert haben | Meist ja |
| Ein Build in TestFlight oder im App Store | Behalten, es sei denn, Sie haben seine dSYMs andernorts gespeichert |
| Der neueste Build jeder ausgelieferten Version | Behalten |
| Ein Build aus einer Version, die niemand mehr ausführen kann | Ihre Entscheidung |

Haben Sie Symbole mit einem Build hochgeladen, kann App Store Connect den Absturzberichten, die es an den Crashes-Organizer liefert, Symbolnamen hinzufügen. Sie können auch ein Archiv im Archives-Organizer auswählen und Debug-Symbole darin herunterladen, laut [Apples Xcode-Hilfe](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html), was hilft, wenn das noch vorhandene Archiv sie entbehrt.

Prüfen Sie ein dSYM gegen eine Binary, bevor Sie das Archiv wegwerfen:

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

Übereinstimmende UUIDs bedeuten, das Paar gehört zusammen.

## Gibt das Löschen eines Archivs viel Platz frei?

Das hängt von der App ab. Jedes Archiv trägt einen vollständigen Build und seine Symbole, also wächst der Ordner mit jeder ausgelieferten Version. Prüfen Sie ihn, bevor Sie entscheiden, da der Befehl nur liest:

```
du -sh ~/Library/Developer/Xcode/Archives
```

Wir hatten keinen Archives-Ordner auf dem gemessenen Mac, also gibt diese Seite keine Größe an.

## Was LightMac mit Archiven tut

LightMac nimmt ein Archiv niemals mit einem Klick. Archive stehen in der Stufe Prüfung: aufgeführt, damit Sie sie sehen können, und entfernt nur, wenn Sie wählen. Das umfasst `~/Library/Developer/Xcode/Archives` und jedes `.xcarchive` in einem Projekt. Alles, was Sie entfernen, geht in den Papierkorb, und Rückgängig legt es zurück, aber ein aus dem Papierkorb geleertes Archiv kommt nicht zurück. Was „Bereinigen“ nehmen darf, steht in [Was LightMac bereinigt](/de/safety/).

Andere Xcode-Ordner sind sicherer zu leeren. [DerivedData](/de/folders/xcode-deriveddata/) wird von der nächsten Kompilierung neu aufgebaut, und [Geräteunterstützung](/de/folders/xcode-device-support/) wird erneut kopiert, wenn ein Gerät verbunden wird. Wie lange jede Wartezeit ist: [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- Apple, [Ihre App mit Debugging-Informationen bauen](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). Build-UUIDs, dSYM-Dateien behalten und die Anweisung, jedes vertriebene Archiv zu behalten.
- Apple, [Ein Archiv Ihrer App erstellen](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app). Was ein Archiv ist und der Archives-Organizer.
- Apple, [Probleme mithilfe von Absturzberichten und Geräteprotokollen diagnostizieren](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs). Das Archiv vor dem Vertreiben behalten.
- Apple, [Debug-Symbole herunterladen](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html). Xcode fügt dSYM-Dateien in das ausgewählte Archiv ein.
