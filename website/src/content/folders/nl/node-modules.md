---
title: "Kan ik node_modules in oude projecten verwijderen? Eerst de lockfile controleren"
description: Ja, als het project een lockfile heeft. npm ci of je pakketmanager installeert dezelfde boom opnieuw. Zonder lockfile kan niets hem exact herstellen.
date: 2026-12-18
path: <project>/node_modules
safe: Ja als er een lockfile naast staat. Zonder lockfile kunnen dezelfde versies niet worden hersteld, dus laat hem staan.
comesBack: Bij de volgende installatie, uit het lockfile. Het heeft het netwerk nodig, tenzij de cache van de pakketmanager de pakketten heeft.
lightmac: Vermeld op zijn eigen scherm. Opschonen met één klik neemt hem alleen mee als geen bestand in het project gedurende 90 dagen veranderde, niets het project open heeft, en een lockfile hem kan opnieuw maken.
---

Ja, je kunt `node_modules` verwijderen in een project dat je een tijdje niet aanraakte, zolang er een lockfile naast staat. De map bevat de geïnstalleerde afhankelijkheden van één project. Het lockfile registreert exact welke versies dat waren. Met zowel `package.json` als het lockfile bouwt een installatie dezelfde boom opnieuw op. Zonder het lockfile kan dat niet.

## Is het veilig om node_modules te verwijderen?

Het is veilig als het project `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml` of `yarn.lock` heeft. Je broncode staat niet in `node_modules`. Controleer eerst drie dingen:

1. Het lockfile bestaat en staat in de projectmap, niet alleen in een bovenliggende map.
2. Je bewerkte geen bestanden in `node_modules`. Een daar met de hand aangebrachte patch gaat verloren.
3. Het lockfile heeft geen niet-gecommitte wijzigingen. Als het die wel heeft, komt de volgende installatie misschien niet overeen met de boom die je verwijdert.

## Hoe krijg ik node_modules terug?

Met npm voer je `npm ci` uit. De [documentatie](https://docs.npmjs.com/cli/v11/commands/npm-ci) zegt dat het een bestaand `package-lock.json` of `npm-shrinkwrap.json` nodig heeft, een `node_modules` die er al staat verwijdert, en met een fout afsluit als het lockfile en `package.json` het oneens zijn, in plaats van het lockfile te herschrijven. pnpm en Yarn lezen hun eigen lockfiles en installeren er op dezelfde manier uit.

Pakketten komen uit de downloadcache van de manager als ze erin staan, en uit het netwerk als ze er niet in staan. Als je die cache ook leegdete, is de eerste installatie een volledige download. Beide mappen staan op [de pagina met caches van npm, pnpm en Yarn](/nl/folders/npm-pnpm-yarn-caches/).

## Hoe vind ik node_modules-mappen op mijn Mac?

Dit commando leest alleen. Het vermeldt elke `node_modules`-map onder een map zonder erin te gaan:

```
find ~/Developer -name node_modules -type d -prune
```

Vervang `~/Developer` door waar je projecten wonen. Om groottes te zien, stuur je de lijst door `du`:

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

Je hele thuismap zo scannen is traag. Begin met de map waarin je code bewaart.

## Waarom tellen veel node_modules-mappen op tot minder dan hun groottes?

Met pnpm zijn bestanden in `node_modules` hard links naar één kopie in de store. De [documentatie](https://pnpm.io/symlinked-node-modules-structure) van pnpm zegt dat elk bestand van elk pakket in `node_modules` een hard link is naar de content-addressable store, en dat de symbolische links alleen de afhankelijkhedengraaf bouwen. Twee projecten met hetzelfde pakket delen de schijfblokken. Dus het verwijderen van de `node_modules` van één pnpm-project maakt weinig vrij, en de getallen in een vermelding kunnen optellen tot meer dan je terugkrijgt.

npm en Yarn classic kopiëren bestanden, dus elke projectmap neemt zijn eigen ruimte in. Daarom zijn oude npm-projecten de grote.

| Geval | Verwijder hem? | Wat terugkomt |
| --- | --- | --- |
| Lockfile, geen lokale bewerkingen | Ja | Dezelfde versies, bij de volgende installatie |
| Geen lockfile | Laat hem staan | Een nieuwe installatie kan nieuwere versies kiezen |
| Lockfile met niet-gecommitte wijzigingen | Kijk eerst | Wat het bewerkte lockfile zegt |
| pnpm-project | Maakt weinig vrij | Links naar de store, binnen seconden terug |

## Wat LightMac doet met node_modules

LightMac vermeldt afhankelijkhedenmappen op hun eigen scherm, met hun eigen knop. Opschonen met één klik neemt de mappen van een project alleen mee als aan al deze is voldaan: geen bestand in het project veranderde gedurende 90 dagen, niets heeft het project open (een editor, een terminal, een draaiende `node`), een lockfile kan ze opnieuw maken, en niets van jou staat erin. Een project zonder lockfile wordt nooit aangeboden, en een waarvan het lockfile niet-gecommitte wijzigingen heeft, wordt voor jou gelaten. Afhankelijkheden verwijderen raakt je broncode nooit aan. Wat LightMac verwijdert, gaat naar de prullenbak, en Ongedaan maken zet het terug. Zie [Wat LightMac opschoont](/nl/safety/).

De eigen caches van de pakketmanagers zijn apart, en worden apart geleegd: [caches van npm, pnpm en Yarn](/nl/folders/npm-pnpm-yarn-caches/). Een andere cache die vult terwijl je werkt, is [die van Homebrew](/nl/folders/homebrew-cache/). De wachttijd per stuk staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- npm, [npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci). Vereist een lockfile, verwijdert bestaande `node_modules`, geeft een fout bij een mismatch.
- pnpm, [Symlinked node_modules structure](https://pnpm.io/symlinked-node-modules-structure). Bestanden zijn hard links naar de store.
