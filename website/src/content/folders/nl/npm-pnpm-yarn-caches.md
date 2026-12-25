---
title: "Kan ik de cache van npm, pnpm en Yarn verwijderen? Paden en commando's"
description: Ja. De caches van npm, pnpm en Yarn bevatten alleen downloads, dus de volgende installatie haalt ze opnieuw. Hier staan de paden, de juiste commando's, en waarom _npx anders is.
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: Ja voor de downloadcaches. De volgende installatie haalt opnieuw. ~/.npm/_npx is anders, omdat npx er tools uit uitvoert.
comesBack: Een download bij de volgende installatie, dus je hebt het netwerk één keer nodig voor elk pakket dat je gebruikt.
lightmac: Opschonen in de app neemt de downloadcaches van npm, pnpm en Yarn mee, ook recent gebruikte. npx-tools en de globale Yarn Berry-cache wachten op jou.
measured: 65 MB in ~/.npm/_cacache, en 13 GB in de pnpm-store (v3 5.3 GB, v10 148 MB, v11 7.7 GB), op een van onze Macs in december 2026
---

Ja, je kunt de caches van npm, pnpm en Yarn verwijderen. Ze bevatten pakketten die de manager downloadde, dus de slechtste uitkomst is een download bij je volgende installatie. Je projecten, hun `node_modules`-mappen en hun lockfiles staan er niet in. De ene map in hetzelfde gebied die geen gewone cache is, is `~/.npm/_npx`, hieronder behandeld.

## Waar bewaart elke pakketmanager zijn cache?

| Manager | Standaardpad op macOS | Vraag het aan de tool |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

De [documentatie](https://docs.npmjs.com/cli/v11/commands/npm-cache) van npm plaatst de cache op `~/.npm` op POSIX-systemen, met de gegevens in een map genaamd `_cacache`. De [store-instelling](https://pnpm.io/settings/store) van pnpm staat standaard op `~/Library/pnpm/store` op macOS, tenzij `$PNPM_HOME` of `$XDG_DATA_HOME` is ingesteld. Als je pad afwijkt, zijn die variabelen of een instelling `storeDir` de reden. Vraag het aan de tool, zoals in de tabel, in plaats van aan te nemen.

## Hoe leeg ik de npm-cache?

Voer `npm cache clean --force` uit. De docs van npm noemen legen "meestal onnodig", omdat de cache zelfherstellend is en corrupte gegevens worden verwijderd en opnieuw gehaald. De vlag `--force` is vereist omdat de cache alleen moet worden geleegd om schijfruimte terug te winnen.

Om hem in plaats daarvan te controleren, voer je `npm cache verify` uit. Het werkt offline, verwijdert gegevens die niet meer nodig zijn en controleert de integriteit van wat overblijft. Op een van onze Macs bevatte `~/.npm/_cacache` 65 MB, dus voor veel mensen is dit de kleine.

## Hoe leeg ik de pnpm-store?

Voer `pnpm store prune` uit. Het verwijdert pakketten die geen project op het systeem gebruikt. De [store-documentatie](https://pnpm.io/cli/store) van pnpm zegt dat snoeien geen bijwerkingen op je projecten heeft, en een pakket dat het verwijderde, wordt opnieuw gedownload als het nodig is. Het zegt ook dat pnpm oude versies na een update bewaart, dus ongebruikte pakketten bouwen op tot je snoeit.

pnpm bespaart schijf door elk bestand in `node_modules` [hard te linken](https://pnpm.io/symlinked-node-modules-structure) naar één kopie in de store. Dat heeft twee gevolgen. De `node_modules` van een project neemt op zichzelf weinig extra ruimte in. En een pakket waaraan enig project nog linkt, is niet ongebruikt, dus snoeien laat het staan.

Op een van onze Macs was de store 13 GB, in drie mappen genaamd naar de storeversie: v3 op 5.3 GB, v10 op 148 MB en v11 op 7.7 GB. `pnpm store path` drukt degene af die je pnpm nu gebruikt. We vonden geen pnpm-documentatie die de oudere versiemappen uitlegt, dus behandel de andere twee als resten om te controleren, niet als bewezen veilig door snoeien. Het zijn downloadgegevens zoals de rest, maar de manier om zeker te zijn, is `pnpm store path`, daarna een blik op wat er verder naast staat.

## Hoe leeg ik de Yarn-cache?

In Yarn classic [leegt](https://classic.yarnpkg.com/en/docs/cli/cache) `yarn cache clean` de globale cache, en de volgende `yarn install` vult hem opnieuw. `yarn cache dir` drukt af waar hij staat en `yarn cache list` vermeldt de pakketten erin. Je kunt ook module-namen geven om alleen die te legen.

In Yarn Berry gedraagt het commando zich anders. [`yarn cache clean`](https://yarnpkg.com/cli/cache/clean) verwijdert standaard de cache per project, `--mirror` verwijdert in plaats daarvan de globale mirror, en `--all` verwijdert beide. Met de standaard `enableGlobalCache: true` bewaart Yarn [cachebestanden in zijn globale map](https://yarnpkg.com/configuration/yarnrc) in plaats van in het project, en `globalFolder` stelt in waar die is. Voer `yarn install` uit nadat je hem leegde.

## Waarom is ~/.npm/_npx anders?

Het is niet in dezelfde zin een downloadcache. `npx` installeert een tool daar en voert hem uit vanuit die map. MCP-servers die starten met `npx` zijn één voorbeeld. Als je de map verwijdert terwijl er een draait, verliest die tool zijn modules. npm heeft er eigen commando's voor: `npm cache npx ls` vermeldt de entries, `npm cache npx rm` verwijdert enkele of alle, en `npm cache npx info` toont er één. Stop eerst de tools die hem gebruiken.

## Wat LightMac doet met deze caches

De npm-cache (`~/.npm/_cacache` en `_prebuilds`), de pnpm-store en zijn metadatacache, pnpm `dlx`-installaties en de Yarn classic-cache zijn downloadcaches die Opschonen in de app meeneemt, ook recent gebruikte. Het commando `clm` wacht tot ze 3 dagen ongebruikt zijn. `~/.npm/_npx` en de globale Yarn Berry-cache (`~/.yarn/berry/cache`) zijn gemarkeerd als review, dus ze wachten op jou. Alles wat LightMac verwijdert, gaat naar de prullenbak, en Ongedaan maken zet het terug. De lijst staat op [Wat LightMac opschoont](/nl/safety/).

Gerelateerd: de projectmappen die deze caches voeden, staan op [de node_modules-pagina](/nl/folders/node-modules/), en de andere pakketcaches staan op [de cache van Homebrew](/nl/folders/homebrew-cache/) en [Gradle, Cargo en Maven](/nl/folders/gradle-cargo-maven-caches/). De wachttijd per stuk staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- npm, [npm cache](https://docs.npmjs.com/cli/v11/commands/npm-cache). Locatie, `clean --force`, `verify`, subcommando's voor `npx`, zelfherstellend.
- pnpm, [pnpm store](https://pnpm.io/cli/store) en [store-instellingen](https://pnpm.io/settings/store). `store path`, `store prune`, standaard `storeDir`.
- pnpm, [Symlinked node_modules structure](https://pnpm.io/symlinked-node-modules-structure). Hard links naar de store.
- Yarn classic, [yarn cache](https://classic.yarnpkg.com/en/docs/cli/cache). `dir`, `list`, `clean`.
- Yarn, [yarn cache clean](https://yarnpkg.com/cli/cache/clean) en [.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc). `--mirror`, `--all`, `enableGlobalCache`, `globalFolder`.
- Lokaal gecontroleerd: `npm cache --help`, `du -sh`.
