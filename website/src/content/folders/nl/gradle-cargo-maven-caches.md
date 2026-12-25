---
title: "Kan ik ~/.gradle, ~/.cargo en ~/.m2 verwijderen? Wat elk bevat"
description: Meestal ja. De downloadcaches van Gradle, Cargo en Maven worden opnieuw opgebouwd bij de volgende build, maar ~/.cargo/bin bevat tools die je installeerde. Hier staat wat elke map is.
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: De caches erin, ja. Niet ~/.cargo/bin, en geen configuratiebestanden zoals ~/.m2/settings.xml of Gradle-init-scripts.
comesBack: Afhankelijkheden worden opnieuw gedownload bij de volgende build, dus de eerste build daarna is traag en heeft het netwerk nodig.
lightmac: Opschonen in de app neemt de caches van Gradle, Maven en Cargo mee, ook recent gebruikte. Een gedeelde CARGO_TARGET_DIR is altijd jouw keuze.
---

Meestal ja. `~/.gradle`, `~/.cargo` en `~/.m2` bevatten elk een downloadcache die de buildtool bij de volgende build opnieuw vult. Elk bevat ook iets dat geen cache is: de map `bin` van Cargo heeft programma's die je installeerde, en `settings.xml` van Maven en de init-scripts van Gradle zijn configuratie. Verwijder de cachemappen, niet de hele map.

## Wat staat er in ~/.gradle?

Dit is de thuismap van Gradle-gebruiker, en de [Gradle-documentatie](https://docs.gradle.org/current/userguide/directory_layout.html) zegt dat `GRADLE_USER_HOME` hem kan verplaatsen. Hij bevat:

| Map | Wat het is |
| --- | --- |
| `caches` | Gedownloade afhankelijkheden en andere caches |
| `wrapper/dists` | Gradle-versies gedownload door project-wrappers |
| `jdks` | JDK's gedownload voor toolchains |
| `daemon` | Daemon-register en logboeken |
| `init.d` | Je globale init-scripts. Bewaar hem. |
| `gradle.properties` | Je globale instellingen, vaak met inloggegevens. Bewaar hem. |

Gradle schoont al zelf op. Volgens de docs worden ongebruikte uitgebrachte wrapper-versies gedurende 30 dagen bewaard en snapshot-versies gedurende 7, en de afhankelijkhedencache laat artefacten vallen die langer dan 30 dagen ongebruikt zijn. De opschoning draait op de achtergrond als de daemon stopt, hoogstens één keer per 24 uur. Je verandert het bewaren in een init-script onder `init.d`, bijvoorbeeld `cache-settings.init.gradle.kts`, met instellingen zoals `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)`, en `cleanup = Cleanup.DISABLED` zet het uit. Gradle zegt dat cacheopschoning alleen via init-scripts kan worden geconfigureerd. Na een handmatig legen faalt een build uitgevoerd met `--offline` als een module niet in de cache staat.

## Wat staat er in ~/.cargo?

De [thuismap](https://doc.rust-lang.org/cargo/guide/cargo-home.html) van Cargo bevat:

| Map | Wat het is |
| --- | --- |
| `bin` | Programma's geïnstalleerd met `cargo install` of `rustup`. Geen cache. |
| `config.toml`, `credentials.toml` | Je Cargo-instellingen en registry-tokens. Bewaar ze. |
| `registry/index` | Metadata voor de crates in een registry |
| `registry/cache` | Gedownloade `.crate`-archieven |
| `registry/src` | Die archieven, uitgepakt |
| `git/db`, `git/checkouts` | Git-afhankelijkheden |

Het Cargo-boek zegt dat je in theorie elk deel van de cache kunt verwijderen, en Cargo bronnen herstelt door een archief uit te pakken, een repo uit te checken of opnieuw te downloaden. Cargo schoont ook zichzelf op. Het houdt het gebruik van de globale cache bij en verwijdert gedownloade bestanden die gedurende 3 maanden niet zijn gebruikt en bestanden die het zonder netwerk opnieuw kan genereren na 1 maand. Die controle draait standaard hoogstens één keer per dag, en `cache.auto-clean-frequency` (of `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`) verandert dat. Hij draait niet offline. Builduitvoer in de map `target` van een project wordt niet bijgehouden: `cargo clean` verwijdert hem, en `cargo clean -n` toont wat dat zou verwijderen.

## Wat staat er in ~/.m2?

De lokale repository van Maven is standaard `~/.m2/repository`, zoals [`localRepository`](https://maven.apache.org/settings.html) documenteert. Maven zegt dat het downloads op afstand in de cache bewaart en artefacten bevat die je lokaal bouwde en niet uitbracht. De gids ervan zegt dat je hem niet hoeft te beheren, "behalve hem legen als je weinig schijfruimte hebt". De vangst is het tweede deel. Een artefact dat je bouwde met `mvn install` en nooit publiceerde, bestaat alleen daar, dus kijk voordat je de map verwijdert. Ernaast bevatten `~/.m2/settings.xml` en `settings-security.xml` je instellingen en versleutelde wachtwoorden; ze zijn geen deel van de repository en moeten blijven staan.

Voor een smallere legebeurt verwijdert het doel [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) van de afhankelijkhedenplugin de afhankelijkheden van het huidige project uit de lokale repository:

```
mvn dependency:purge-local-repository -DreResolve=false
```

Standaard lost het ze opnieuw op na het verwijderen, en `-DreResolve=false` zet dat uit. Buiten een project noemt `-DmanualInclude=group:artifact` wat moet worden verwijderd.

## Hoe controleer ik eerst de groottes?

Deze lezen alleen:

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

Daarna toont `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` de delen die weg kunnen. Geen van deze mappen bestond op de Mac die we maten, dus we hebben geen grootte om te citeren.

## Wat LightMac doet met deze caches

Opschonen in de app neemt `~/.gradle/caches`, `native`, `wrapper/dists` en `jdks`, de `~/.m2/repository` en `wrapper/dists` van Maven, en de `registry` (cache, src, index) en `git` van Cargo mee, ook als ze recent zijn gebruikt. Het commando `clm` wacht tot ze 3 dagen ongebruikt zijn. De uitzondering is een `~/.m2/repository` met je eigen lokale builds (zie hieronder). Gradle-daemonlogboeken ouder dan 7 dagen tellen als junk. Een `CARGO_TARGET_DIR` gedeeld tussen projecten is altijd jouw keuze. Het raakt `~/.cargo/bin` nooit aan. Alles wat wordt verwijderd, gaat naar de prullenbak, en Ongedaan maken zet het terug. Zie [Wat LightMac opschoont](/nl/safety/).

De niet-uitgebrachte lokale builds van Maven zijn het ene ding in deze mappen dat een download niet kan vervangen. Staat er in `~/.m2/repository` iets dat `mvn install` of `publishToMavenLocal` daar heeft gezet, dan zet LightMac de hele map in review en vinkt die nooit aan. Staan er alleen downloads in, dan gaat die mee zoals de andere caches. Gerelateerd: [caches van npm, pnpm en Yarn](/nl/folders/npm-pnpm-yarn-caches/) en [de cache van Homebrew](/nl/folders/homebrew-cache/). De wachttijd per stuk staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- Gradle, [Gradle User Home-directory](https://docs.gradle.org/current/userguide/directory_layout.html) en [Dependency caching](https://docs.gradle.org/current/userguide/dependency_caching.html). Indeling, standaardbewaarperiode, instellingen van init-scripts, `--offline`.
- Cargo, [Cargo Home](https://doc.rust-lang.org/cargo/guide/cargo-home.html), [Configuratie: cache](https://doc.rust-lang.org/cargo/reference/config.html) en [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html). Mappen, leeftijden voor automatisch opschonen en frequentie.
- Maven, [Introductie tot repositories](https://maven.apache.org/guides/introduction/introduction-to-repositories.html), [Instellingen](https://maven.apache.org/settings.html) en [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html).
