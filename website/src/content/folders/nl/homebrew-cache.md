---
title: "Kan ik de Homebrew-cache verwijderen? brew cleanup en waar hij woont"
description: Ja. ~/Library/Caches/Homebrew bevat alleen downloads. Voer brew cleanup uit, voeg --prune=all toe om hem te legen, en gebruik eerst -n om te zien wat weg zou gaan.
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: Ja. Het bevat gedownloade bottles, casks en metadata. Geïnstalleerde software woont elders.
comesBack: Een download, de volgende keer dat je een pakket opnieuw installeert of upgradet waarvan het bestand werd verwijderd.
lightmac: Opschonen in de app neemt Homebrew-downloads (downloads en Cask) mee, ook recente.
measured: 2.7 GB in ~/Library/Caches/Homebrew, waarvan downloads 2.3 GB waren, op een van onze Macs in december 2026
---

Ja, je kunt de Homebrew-cache verwijderen. `~/Library/Caches/Homebrew` bevat de bestanden die Homebrew downloadde, dus ze verwijderen kost een download als je dat pakket later opnieuw installeert. Je geïnstalleerde formulae en casks staan in de prefix van Homebrew, niet in deze map. De veiligste manier om hem te legen is Homebrew's eigen `brew cleanup`.

## Waar staat de Homebrew-cache?

Vraag het aan Homebrew:

```
brew --cache
```

Op macOS is de standaard `~/Library/Caches/Homebrew`. De [Homebrew-manpage](https://docs.brew.sh/Manpage) zegt dat `$HOMEBREW_CACHE` hem instelt ("Gebruik deze map als de downloadcache"), dus een ander antwoord betekent dat die variabele is ingesteld. Op een van onze Macs was de map 2.7 GB, en 2.3 GB daarvan stond in `downloads`.

## Wat verwijdert brew cleanup?

Per `brew help cleanup` verwijdert het verouderde lock-bestanden en verouderde downloads voor alle formulae en casks, en oude versies van geïnstalleerde formulae. Met namen erachter doet het dit alleen voor die pakketten. Het verwijdert ook downloads ouder dan 120 dagen. Je kunt die limiet veranderen met `$HOMEBREW_CLEANUP_MAX_AGE_DAYS`.

Gewone `brew cleanup` is bewust conservatief. Een recente download, of een voor de versie die je hebt geïnstalleerd, kan blijven staan.

## Hoe maak ik de meeste ruimte vrij?

Gebruik de opties, in deze volgorde:

| Commando | Wat het doet |
| --- | --- |
| `brew cleanup -n` | Droogloop. Toont wat zou worden verwijderd, verwijdert niets. |
| `brew cleanup` | De standaardopschoning hierboven beschreven. |
| `brew cleanup --prune=all` | Verwijdert alle cachebestanden. `--prune=<days>` verwijdert die ouder dan dat aantal dagen. |
| `brew cleanup -s` | Schrob de cache, inclusief downloads voor de nieuwste versies. Downloads voor geïnstalleerde formulae en casks worden nog steeds bewaard. |
| `brew cleanup --prune-prefix` | Snoeit alleen symlinks en mappen uit de prefix en verwijdert geen andere bestanden. |

Voer `brew cleanup -n` eerst uit. De `-n` is kort voor `--dry-run`, en het is het ene commando hier dat je niets kan kosten.

Als je de map helemaal weg wilt hebben, geeft dezelfde helptekst `rm -rf "$(brew --cache)"`. Dat slaat de prullenbak over, en de gewone commando's hierboven doen het werk met minder risico.

## Schoont Homebrew zichzelf op?

Deels. Na `brew install`, `brew upgrade` en `brew reinstall` voert Homebrew opschoning uit voor de pakketten die hij aanraakte, tenzij `$HOMEBREW_NO_INSTALL_CLEANUP` is ingesteld. Een volledige opschoning draait ook na het aantal dagen in `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, dat standaard op 30 staat. Omdat die runs aan installaties en upgrades vastzitten, bewaart een Mac waar je zelden `brew` gebruikt oude downloads lange tijd. Zo bereikt een cache een paar gigabyte.

## Wat gebeurt er als ik hem verwijder en opnieuw installeer?

Niets breekt. Homebrew downloadt het bottle- of cask-bestand opnieuw. Je betaalt de downloadtijd.

## Wat LightMac doet met de Homebrew-cache

LightMac behandelt `~/Library/Caches/Homebrew/downloads` en de map `Cask` als downloads die opnieuw kunnen worden gehaald, en Opschonen in de app neemt ze mee, ook recent gebruikte. Het commando `clm` wacht tot ze 3 dagen ongebruikt zijn. Alles wat het verwijdert, gaat naar de prullenbak, en Ongedaan maken zet het terug. Opschonen voert nooit `brew install`, `uninstall` of `upgrade` uit. Wat het mag opschonen, staat op [Wat LightMac opschoont](/nl/safety/).

De andere pakketcaches staan op hun eigen pagina's: [npm, pnpm en Yarn](/nl/folders/npm-pnpm-yarn-caches/) en [Gradle, Cargo en Maven](/nl/folders/gradle-cargo-maven-caches/). De wachttijd per stuk staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- Homebrew, [Manpage](https://docs.brew.sh/Manpage). Opties voor `brew cleanup`, `brew --cache`, `HOMEBREW_CACHE`, `HOMEBREW_CLEANUP_MAX_AGE_DAYS`, `HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, `HOMEBREW_NO_INSTALL_CLEANUP`.
- Lokaal gecontroleerd: `brew help cleanup`, `brew --cache`, `du -sh`.
