---
title: Wat er met je Mac start naast Apple
description: Een trage eerste minuut zijn vaak apps die je vroeg te openen. Hier staat hoe je een inlogobject van een rest onderscheidt, en wat LightMac niet uitschakelt.
date: 2026-12-10
updated: 2026-12-11
---

Een Mac die de eerste minuut traag is en daarna prima loopt, is vaak nog bezig met openen wat je hem vroeg te openen. Apple bewaart twee lijsten: objecten die openen bij het inloggen, en apps die mogen werken terwijl ze gesloten zijn. Een derde set, launch agents en daemons, verschijnt op geen van beide lijsten. Sommige daarvan zijn resten van apps die je al verwijderde.

## Hoe zie ik wat er bij het inloggen opent op een Mac?

Open Systeeminstellingen, Algemeen, [Inlogobjecten en extensies](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).

Open bij inloggen zijn apps, documenten, mappen en servers die openen als je inlogt. Verwijder er een door hem te selecteren. App-achtergrondactiviteit is de schakelaar voor werk dat een app doet terwijl hij niet open staat, zoals controleren op updates of synchroniseren. Dat zijn verschillende taken. Een app kan afwezig zijn bij Open bij inloggen en toch op de achtergrond draaien.

Om de Mac eenmalig zonder enig van deze te zien, [houd je Shift ingedrukt](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) terwijl je op Inloggen klikt, of houd Shift ingedrukt tijdens de opstartvoortgangsbalk als je het inlogvenster nooit ziet. Laat Shift los als het bureaublad verschijnt. Die keer inloggen slaat de lijst over. Het verandert hem niet. Als die keer inloggen snel is en de volgende weer traag, is de lijst de oorzaak. De rest van een trage Mac, als de schijf niet het probleem is, staat in [Waarom is mijn Mac traag?](/nl/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Waarom start een verwijderde app nog steeds bij het inloggen?

Een app verwijderen verwijdert niet altijd de helper die hij registreerde. De helper is een kleine plist. Die van jou wonen in `~/Library/LaunchAgents`. Die voor elke gebruiker wonen in `/Library/LaunchAgents`. Die met de machine starten, als het systeem, wonen in `/Library/LaunchDaemons`.

Een rest is het geval waarin het programma waar die plist naar wijst weg is, en de app waarin hij zat niet is geïnstalleerd. Hij kan nog gevraagd worden te starten. Hij kan de taak niet doen. Dat zijn de eerste om uit te schakelen, daarna om te verwijderen met de rest van die app. Hoe de andere bestanden van de app de prullenbak overleven, staat in [Wat er achterblijft nadat je een Mac-app verwijdert](/nl/articles/what-remains-after-you-delete-a-mac-app/).

Sommige plists starten opnieuw telkens als ze stoppen (`KeepAlive`), of op een timer, of als een bestand verandert. Die kosten meer dan een object dat één keer bij het inloggen draait en afsluit. Het record zegt welke. Lees het voordat je beslist dat het object inactief is.

## Wat LightMac vermeldt, en wat het aan Systeeminstellingen overlaat

Start met je Mac, in Mijn Mac, leest de drie mappen hierboven en slaat alles van Apple zelf over. `/System/Library` wordt nooit gelezen. De lijst is gegroepeerd per app, resten eerst. Elke rij zegt wat het is, wanneer het draait, en het pad van het record.

Het schakelt niets uit, en het verwijdert de plist niet. De ene knop opent Inlogobjecten in Systeeminstellingen, wat de plek is waar macOS je de lijst laat veranderen.

De eigen Inlogobjecten-lijst van macOS vraagt een beheerderswachtwoord om te lezen. LightMac vraagt dat wachtwoord nooit, dus die lijst wordt als niet-gelezen benoemd, en je gebruikt Systeeminstellingen ervoor. Records die de bestandsrechten gesloten houden, worden ook benoemd, en met rust gelaten.

## Wat je niet moet uitschakelen

De eigen objecten van Apple staan niet op de lijst van LightMac, en ze zijn niet het ding om mee te experimenteren. Een helper waarvan je de app nog gebruikt, en waarvan je de taak herkent (een synchronisatie, een menubalktool die je elke dag opent), blijft staan. Schakel één object uit dat je niet herkent, log uit en weer in, en kijk of je het mist. Dan de volgende. Een hoop schakelaars tegelijk omzetten laat je niet kunnen zeggen welke de Mac nodig had.

Als het programma al weg is, verwijdert het uitschakelen van het object de plist niet. Dat bestand verwijderen hoort bij de rest van de verwijderde app, en het gaat naar de prullenbak, niet direct van de schijf af.

## Bronnen

- Apple, [Inlogobjecten en extensies](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac). Open bij inloggen, en App-achtergrondactiviteit.
- Apple, [Objecten automatisch openen bij het inloggen](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). Het overslaan met de Shift-toets duurt één keer inloggen.
