---
title: "Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt"
description: DerivedData, simulators, node_modules en Docker-images komen meestal terug. Archieven, volumes en een ontbrekende lockfile niet. Hier staat de wachttijd per stuk.
date: 2026-12-10
updated: 2026-12-18
---

De meeste grote ontwikkelmappen op een Mac komen terug. De nuttige vraag is hoe lang je wacht, en welke mappen geen cache zijn. DerivedData wordt opnieuw opgebouwd bij de volgende compilatie. Een `node_modules`-boom komt terug uit een lockfile. Een Xcode-archief komt niet terug. Net zomin als een Docker-volume, of een project zonder lockfile.

## Kan ik Xcode DerivedData verwijderen?

Ja. `~/Library/Developer/Xcode/DerivedData` is builduitvoer: gecompileerde producten, de index, logboeken en pakketcheckouts. Je broncode, je git-historie en je archieven staan er niet in.

Xcode 27 voegde een menu-item Verwijder Derived Data toe. In het [WWDC26 Xcode-lab](https://developer.apple.com/videos/play/wwdc2026/8013/) bedankte een kijker het team ervoor, na jaren de map met de hand te hebben verwijderd. Het antwoord van het Xcode-team is het bewaren waard: geen schijfruimte meer hebben is een echte reden om het te doen, en zo ook een vastgelopen build. Ze zeiden ook niet te denken dat je dat zou moeten hoeven. Het verwijderen is vaak een workaround voor een bug, van jou of van hen, en als dezelfde storing terugkomt, moet je ze een rapport sturen in plaats van er een gewoonte van te maken.

Gebruik dat menu voor het project dat je open hebt staan. Als je de map in plaats daarvan in Finder leegt, stop Xcode dan eerst. De volgende build van elk project is een volledige build, en indexeren begint opnieuw. Dat zijn de hele kosten.

Als het project zelf weg is, valt er niets opnieuw op te bouwen. LightMac behandelt die DerivedData-map om die reden als junk. Een map waarvan het project nog op schijf staat, is het geval met de wachttijd.

## Kan ik iOS DeviceSupport en Xcode-archieven verwijderen?

DeviceSupport, ja. Archieven, nee. `~/Library/Developer/Xcode/iOS DeviceSupport` (en de watchOS-map ernaast) bevat debugsymbolen voor apparaten die je hebt aangesloten. Sluit hetzelfde apparaat opnieuw aan en Xcode kopieert ze opnieuw. Dat is een wachttijd, geen verloren bestand.

Archieven zijn de andere map in hetzelfde gebied, en ze zijn geen cache. Een archief is een build die je hebt geëxporteerd of geüpload. De notitie van LightMac over die rij is "Builds die je hebt verzonden; bewaar degene die je misschien nodig hebt om te debuggen." Gooi er een alleen weg als je zeker weet dat je de symbolen van die build nooit meer nodig hebt. Niets maakt hem opnieuw.

## Kan ik iOS-simulators verwijderen?

Alleen degene die niet meer kunnen opstarten, tenzij je weet wat er op de andere staat. Een simulatorapparaat, onder `~/Library/Developer/CoreSimulator/Devices`, bevat de apps en gegevens die je erop zette. Dat staat dichter bij een telefoon dan bij een cache. LightMac laat een simulator die nog kan opstarten voor jou om te kiezen. Een die simctl als niet-beschikbaar meldt, waarvan de runtime niet is geïnstalleerd, kan nooit opstarten. Die is veilig om als koud te behandelen.

De runtimes zelf zijn groot. Verwijder er een waaruit je niet meer opstart vanuit Xcode, of met `simctl`, één runtime tegelijk. Sleep de CoreSimulator-map niet naar de prullenbak. Vermelden wat er is geïnstalleerd leest alleen:

```
xcrun simctl runtime list
```

## Kan ik node_modules verwijderen?

Ja, als het project een lockfile heeft. Een `node_modules`-map zijn de geïnstalleerde afhankelijkheden van één project. [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/) vereist een `package-lock.json` (of `npm-shrinkwrap.json`), verwijdert de bestaande inhoud van `node_modules`, en installeert precies wat het lockfile zegt. Het schrijft geen nieuw lockfile. Yarn, pnpm en Bun hebben hun eigen lockfiles en doen dezelfde taak. De wachttijd is de installatie, en die heeft het netwerk nodig de eerste keer dat de pakketten niet al in de cache staan.

Geen lockfile naast het project betekent dat niets die boom kan terugzetten zoals hij was. LightMac biedt die map niet aan. Een project waarvan het lockfile niet-gecommitte wijzigingen heeft, wordt ook voor jou gelaten. De afhankelijkhedenlijst is zijn eigen scherm, met zijn eigen knop. Opschonen met één klik neemt de mappen van een project alleen mee als geen bestand in het project gedurende 90 dagen veranderde en niets het open heeft. De details staan op [Kan ik node_modules in oude projecten verwijderen?](/nl/folders/node-modules/).

De downloadcache van de pakketmanager is een andere map: de cache van npm, die van Yarn, de store van pnpm. De volgende installatie vult hem opnieuw. De cache verwijderen verwijdert de `node_modules` van het project niet, en `node_modules` verwijderen leegt de cache niet. Tien kopieën van één boom kunnen ook schijfblokken delen, dus een kop die hun groottes optelt, is niet de ruimte die je terugkrijgt.

## Hoe maak ik Docker-ruimte vrij zonder gegevens te verliezen?

Images en buildcache komen terug de volgende keer dat je pullt of bouwt. Volumes niet. Ze bevatten databases en andere gegevens die je in Docker maakte. `docker system df` toont wat terug te winnen is. `docker system prune` verwijdert gestopte containers, ongebruikte netwerken, dangling images en buildcache, en vraagt eerst. Laat volumes buiten dat commando.

Het schijfimagebestand, `Docker.raw`, is geen van deze. Finder kan de maximale grootte ervan tonen in plaats van de bytes die het gebruikt, en het verwijderen gooit elke image en container weg. Dat onderscheid staat in [Waarom Mac-opslag vol blijft nadat je bestanden verwijdert](/nl/articles/why-mac-storage-numbers-disagree/). Docker stoppen als je klaar bent, is de snelheidsvraag, in [Waarom is mijn Mac traag?](/nl/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Waar bewaart Ollama modellen, en kan ik ze verwijderen?

[Ollama bewaart modellen in `~/.ollama/models`](https://docs.ollama.com/faq) op een Mac, tenzij `OLLAMA_MODELS` ergens anders heen wijst. `ollama ls` vermeldt ze. `ollama rm` verwijdert een model. Gebruik dat in plaats van bestanden in de map met de hand te verwijderen. De modellen komen terug met `ollama pull`. Ze zijn groot, en ze zijn geen logboeken. LightMac zet ze niet in de opschoning met één klik.

Hugging Face bewaart de hubcache standaard in `~/.cache/huggingface/hub`. De map erboven, `~/.cache/huggingface`, is `HF_HOME`, en [Hugging Face zegt dat die map je token en de cache bevat.](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) Het tokenbestand is `~/.cache/huggingface/token`. Verwijder een model uit de hubcache, of met `hf cache rm`. Laat het tokenbestand staan waar het is.

## De wachttijd, in één tabel

| Wat | Komt terug? | De wachttijd |
| --- | --- | --- |
| DerivedData, project nog op schijf | Ja, volgende build | Een volledige build en een nieuwe index |
| DerivedData, project weg | Niets opnieuw op te bouwen | Geen |
| Device support-symbolen | Ja, de volgende keer dat je dat apparaat aansluit | De kopie die Xcode maakt |
| Archieven | Nee | Bewaar elke build die je misschien nog moet debuggen |
| Simulator die nog kan opstarten | De gegevens erop zijn van jou | Jouw beslissing |
| Simulator waarvan de runtime weg is | Alleen als je die runtime opnieuw installeert | Een download van meerdere GB |
| `node_modules` met een lockfile | Ja | `npm ci`, of het equivalent voor Yarn, pnpm of Bun |
| `node_modules` zonder lockfile | Nee | Laat hem staan |
| Cache van npm, Yarn of pnpm | Ja, volgende installatie | Een download |
| Docker-images en buildcache | Ja, volgende pull of build | De download of de build |
| Docker-volumes | Nee | Laat ze staan |
| Modellen van Ollama of Hugging Face | Ja, een download | Vaak een lange. Het Hugging Face-token blijft |

Elke map heeft zijn eigen pagina, met het exacte pad, de commando's en wat LightMac ermee doet, onder [Mappen](/nl/folders/).

Als een rij zegt dat de map niet terugkomt, hoort hij niet in een opschoning met één klik. De bestanden die een opschoner moet weigeren, ook als ze naast een cache staan, staan in [Wat een Mac-opschoner nooit mag verwijderen](/nl/articles/what-a-mac-cleaner-must-never-delete/).

## Bronnen

- Apple, [Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/), WWDC26-sessie 8013. Het menu Verwijder Derived Data, en waarom het Xcode-team liever heeft dat je het niet nodig hebt.
- npm, [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/). Vereist een lockfile, verwijdert bestaande inhoud van `node_modules`, herschrijft het lockfile niet.
- Ollama, [FAQ: waar modellen worden bewaard](https://docs.ollama.com/faq). Op macOS, `~/.ollama/models`.
- Hugging Face, [Omgevingsvariabelen](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME` bevat het token en de cache. Standaard `~/.cache/huggingface`.
- Docker Docs, [Veelgestelde vragen voor Docker Desktop voor Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Wat `docker system prune` verwijdert, en wat het verwijderen van de schijfimage vernietigt.
