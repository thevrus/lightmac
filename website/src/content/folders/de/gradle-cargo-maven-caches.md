---
title: "Kann ich ~/.gradle, ~/.cargo und ~/.m2 löschen? Was jeder enthält"
description: Größtenteils ja. Die Download-Caches von Gradle, Cargo und Maven werden beim nächsten Build neu aufgebaut, aber ~/.cargo/bin hält Tools, die Sie installiert haben. Hier ist, was jeder Ordner ist.
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: Die Caches darin, ja. Nicht ~/.cargo/bin und keine Konfigurationsdateien wie ~/.m2/settings.xml oder Gradle-Init-Skripte.
comesBack: Abhängigkeiten werden beim nächsten Build erneut heruntergeladen, sodass der erste Build danach langsam ist und das Netz braucht.
lightmac: „Bereinigen“ in der App nimmt die Caches von Gradle, Maven und Cargo, auch kürzlich verwendete. Ein gemeinsames CARGO_TARGET_DIR ist immer Ihre Entscheidung.
---

Größtenteils ja. `~/.gradle`, `~/.cargo` und `~/.m2` halten je einen Download-Cache, den das Build-Tool beim nächsten Build erneut füllt. Jeder hält auch etwas, das kein Cache ist: Cargos Ordner `bin` hat Programme, die Sie installiert haben, und Mavens `settings.xml` und Gradles Init-Skripte sind Konfiguration. Löschen Sie die Cache-Ordner, nicht das ganze Verzeichnis.

## Was ist in ~/.gradle?

Dies ist das Gradle-Benutzer-Home, und die [Gradle-Dokumentation](https://docs.gradle.org/current/userguide/directory_layout.html) sagt, `GRADLE_USER_HOME` kann es verschieben. Er hält:

| Ordner | Was er ist |
| --- | --- |
| `caches` | Heruntergeladene Abhängigkeiten und andere Caches |
| `wrapper/dists` | Von Projekt-Wrappern heruntergeladene Gradle-Versionen |
| `jdks` | Für Toolchains heruntergeladene JDKs |
| `daemon` | Daemon-Registry und Protokolle |
| `init.d` | Ihre globalen Init-Skripte. Behalten Sie sie. |
| `gradle.properties` | Ihre globalen Einstellungen, oft mit Anmeldedaten. Behalten Sie sie. |

Gradle bereinigt bereits selbst. Laut seiner Doku werden nicht mehr genutzte freigegebene Wrapper-Versionen 30 Tage und Snapshot-Versionen 7 Tage behalten, und der Abhängigkeits-Cache lässt Artefakte fallen, die länger als 30 Tage ungenutzt waren. Die Bereinigung läuft im Hintergrund, wenn der Daemon stoppt, höchstens einmal alle 24 Stunden. Sie ändern die Aufbewahrung in einem Init-Skript unter `init.d`, zum Beispiel `cache-settings.init.gradle.kts`, mit Einstellungen wie `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)`, und `cleanup = Cleanup.DISABLED` schaltet sie aus. Gradle sagt, die Cache-Bereinigung könne nur über Init-Skripte konfiguriert werden. Nach einer manuellen Leerung scheitert ein Build mit `--offline`, wenn ein Modul nicht zwischengespeichert ist.

## Was ist in ~/.cargo?

Cargos [Home-Ordner](https://doc.rust-lang.org/cargo/guide/cargo-home.html) hält:

| Ordner | Was er ist |
| --- | --- |
| `bin` | Mit `cargo install` oder `rustup` installierte Programme. Kein Cache. |
| `config.toml`, `credentials.toml` | Ihre Cargo-Einstellungen und Registry-Token. Behalten Sie sie. |
| `registry/index` | Metadaten zu den Crates einer Registry |
| `registry/cache` | Heruntergeladene `.crate`-Archive |
| `registry/src` | Diese Archive, entpackt |
| `git/db`, `git/checkouts` | Git-Abhängigkeiten |

Das Cargo-Buch sagt, Sie können theoretisch jeden Teil des Caches entfernen, und Cargo stellt Quellen durch Entpacken eines Archivs, Auschecken eines Repos oder erneutes Herunterladen wieder her. Cargo bereinigt auch selbst. Es verfolgt die Nutzung des globalen Caches und löscht heruntergeladene Dateien, die 3 Monate nicht genutzt wurden, und Dateien, die es ohne Netz nach 1 Monat regenerieren kann. Diese Prüfung läuft standardmäßig höchstens einmal täglich, und `cache.auto-clean-frequency` (oder `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`) ändert sie. Sie läuft nicht offline. Build-Ausgabe im `target`-Ordner eines Projekts wird nicht verfolgt: `cargo clean` entfernt sie, und `cargo clean -n` zeigt, was das löschen würde.

## Was ist in ~/.m2?

Mavens lokales Repository ist standardmäßig `~/.m2/repository`, wie [`localRepository`](https://maven.apache.org/settings.html) dokumentiert. Maven sagt, es cached entfernte Downloads und hält Artefakte, die Sie lokal gebaut und noch nicht veröffentlicht haben. Seine Anleitung sagt, Sie müssten es nicht verwalten, „außer löschen Sie es, wenn Ihnen Festplattenplatz fehlt“. Der Haken ist der zweite Teil. Ein Artefakt, das Sie mit `mvn install` gebaut und nie veröffentlicht haben, existiert nur dort, also schauen Sie, bevor Sie den Ordner löschen. Daneben halten `~/.m2/settings.xml` und `settings-security.xml` Ihre Einstellungen und verschlüsselten Passwörter; sie sind nicht Teil des Repositorys und sollten bleiben.

Für eine engere Leerung entfernt das Ziel [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) des Dependency-Plugins die Abhängigkeiten des aktuellen Projekts aus dem lokalen Repository:

```
mvn dependency:purge-local-repository -DreResolve=false
```

Standardmäßig löst es sie nach dem Löschen erneut auf, und `-DreResolve=false` schaltet das aus. Außerhalb eines Projekts benennt `-DmanualInclude=group:artifact`, was zu entfernen ist.

## Wie prüfe ich zuerst die Größen?

Diese lesen nur:

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

Dann zeigt `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` die Teile, die fort können. Keiner dieser Ordner existierte auf dem Mac, den wir gemessen haben, also haben wir keine Größe zu nennen.

## Was LightMac mit diesen Caches tut

„Bereinigen“ in der App nimmt `~/.gradle/caches`, `native`, `wrapper/dists` und `jdks`, Mavens `~/.m2/repository` und `wrapper/dists` sowie Cargos `registry` (Cache, Src, Index) und `git`, auch kürzlich verwendete. Der Befehl `clm` wartet, bis sie 3 Tage ungenutzt waren. Die Ausnahme ist ein `~/.m2/repository` mit eigenen lokalen Builds (siehe unten). Gradle-Daemon-Protokolle, die älter als 7 Tage sind, zählen als Müll. Ein zwischen Projekten geteiltes `CARGO_TARGET_DIR` ist immer Ihre Entscheidung. Es berührt `~/.cargo/bin` niemals. Alles Entfernte geht in den Papierkorb, und Rückgängig legt es zurück. Siehe [Was LightMac bereinigt](/de/safety/).

Mavens unveröffentlichte lokale Builds sind das eine in diesen Ordnern, das ein Download nicht ersetzen kann. Enthält `~/.m2/repository` etwas, das `mvn install` oder `publishToMavenLocal` dort abgelegt hat, stellt LightMac den ganzen Ordner in die Prüfung und hakt ihn nie an. Enthält er nur Downloads, wird er wie die anderen Caches behandelt. Verwandt: [npm-, pnpm- und Yarn-Caches](/de/folders/npm-pnpm-yarn-caches/) und [der Homebrew-Cache](/de/folders/homebrew-cache/). Die Wartezeit für jeden steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- Gradle, [Gradle-Benutzer-Home-Verzeichnis](https://docs.gradle.org/current/userguide/directory_layout.html) und [Abhängigkeits-Caching](https://docs.gradle.org/current/userguide/dependency_caching.html). Layout, Aufbewahrungsstandards, Init-Skript-Einstellungen, `--offline`.
- Cargo, [Cargo-Home](https://doc.rust-lang.org/cargo/guide/cargo-home.html), [Konfiguration: Cache](https://docs.rust-lang.org/cargo/reference/config.html) und [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html). Ordner, Alter und Häufigkeit der Auto-Bereinigung.
- Maven, [Einführung in Repositories](https://maven.apache.org/guides/introduction/introduction-to-repositories.html), [Einstellungen](https://maven.apache.org/settings.html) und [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html).
