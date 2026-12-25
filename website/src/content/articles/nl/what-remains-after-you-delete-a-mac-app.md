---
title: Wat er achterblijft nadat je een Mac-app verwijdert
description: Een Mac-app naar de prullenbak slepen verwijdert de app. Voorkeuren, ondersteuningsbestanden, inlogobjecten en een Homebrew-record kunnen achterblijven. Hier staat wat je eerst moet controleren.
date: 2026-12-10
updated: 2026-12-24
---

Een Mac-app naar de prullenbak slepen verwijdert de app. [Apple zegt](https://support.apple.com/en-us/102610) dat een verwijderprogramma dat bij de app hoorde beter is, omdat het ook inlogobjecten en elders bewaarde bestanden kan verwijderen. Zonder zo een blijven voorkeuren, ondersteuningsbestanden en soms een pakketmanager-record achter. Een map die alleen de naam van de app deelt, kan bij een andere app horen.

## Verwijdert het slepen van een app naar de prullenbak hem?

Stop eerst de app. Als hij een verwijderprogramma meeleverde, of een verwijdercommando in de app, [zegt de pagina van Apple](https://support.apple.com/en-us/102610) (bijgewerkt op 8 juni 2026) dat te gebruiken. Dat is het pad dat weet van inlogobjecten, extensies en buiten de app bewaarde gegevens.

Als er geen verwijderprogramma is, sleep de app dan naar de prullenbak, of kies Archief > Verplaats naar prullenbak. Dat verwijdert de app. Het verwijdert geen documenten die je ermee maakte, en het zegt geen abonnement op dat je erin kocht. De schijfruimte komt terug als je de prullenbak leegt, wat een aparte stap is. Tot die tijd kun je de app nog terugzetten.

Apps die macOS nodig heeft, inclusief Mail, Muziek en de andere die Apple vermeldt, kunnen niet op deze manier worden verwijderd. Net zomin als alles in de Systeemmap.

## Waar laten Mac-apps bestanden achter?

macOS verwacht dat een app zijn werkbestanden buiten de app zelf bewaart, onder `~/Library`. Nadat de app weg is, staan die mappen er nog steeds:

| Map | Wat er meestal in staat | Voordat je het verwijdert |
| --- | --- | --- |
| `Caches` | Bestanden die de app opnieuw kan opbouwen | Redelijk zodra je zeker weet dat je morgen niet opnieuw gaat installeren |
| `Preferences` | Een `.plist` genaamd met de bundel-id van de app | Jouw instellingen. Weg betekent dat de volgende installatie schoon begint |
| `Application Support` | Databases, downloads en soms de enige kopie van je werk | Open hem. Verwijder de map niet omdat de naam goed lijkt |
| `Containers` | Privébestanden van een gesandboxte app | Match op de bundel-id, niet op een korte naam |
| `Group Containers` | Bestanden gedeeld door meerdere apps van één ontwikkelaar | Laat hem staan als je nog een van die apps gebruikt |
| `LaunchAgents` | Een helper die nog kan starten bij het inloggen | De app is weg. De helper misschien niet |
| `Logs`, Saved Application State | Kleine diagnostische bestanden en vensterposities | Lage inzet. Benoem het bestand nog steeds voordat het verplaatst wordt |

De bundel-id is de betrouwbare naam. Die van Spotify is `com.spotify.client`, niet "Spotify." Een zoekopdracht naar de korte naam vindt ook mappen die alleen die letters bevatten.

## Een korte naam neemt de verkeerde app

macOS bewaart geen lijst van welke bestanden bij welke app horen. Matchers vergelijken namen en bundel-id's, en die vergelijking faalt op gewone manieren.

In een [thread van 18 december 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/) over welk verwijderprogramma het meest verwijdert, schreef iemand dat het verwijderen van Zed, de editor, ook bestanden voor Zen, de browser, had opgepikt. De namen verschillen één letter. Meer overeenkomsten betekent meer kansen om een buur te nemen.

LightMac bewaart een betrouwbaarheid bij elke rest en houdt een bestand achter als een andere geïnstalleerde app het nog gebruikt. Een gedeeld bestand wordt getoond. Het is niet aangevinkt. Een groepscontainer die een tweede app van dezelfde ontwikkelaar nog nodig heeft, is dat soort bestand.

## Waarom vermeldt Homebrew nog een app die ik verwijderde?

Als je de app installeerde met Homebrew, laat het slepen naar de prullenbak het eigen record van Homebrew achter, meestal onder `Caskroom`. Zolang die map blijft bestaan, toont `brew list --cask` de app nog steeds, en kan een link in de bin-map wijzen naar een bestand dat er niet meer is.

Dat record hoort alleen met de app in de prullenbak als het alleen van deze app is. Als de cask ook een app installeerde die je nog gebruikt, blijft het record staan. LightMac volgt die splitsing. Het biedt de Caskroom-map aan als het recept, de links en het app-pad allemaal deze app noemen en niets anders, en het houdt de map achter als een zusterapp nog geïnstalleerd is. Het voert geen `brew uninstall --zap` uit. Dat commando verwijdert voorgoed, voorbij de prullenbak, en voorbij bestanden die achtergehouden werden omdat een andere app ze nog nodig had.

`brew list --cask` leest alleen. Het is de controle, niet de opschoning.

## Wat je bij één rij moet controleren

Vier vragen, in volgorde.

Het pad noemt de bundel-id van deze app, of een map die duidelijk alleen van hem is. Een korte naam, of `Contents`, is niet genoeg.

Geen andere geïnstalleerde app gebruikt de map. Groepscontainers en een tweede app van dezelfde installer falen hierop.

Het bestand is niet jouw werk met de naam van de app. Een database in Application Support kan de enige kopie van een bibliotheek zijn. Dat geval wordt behandeld in [Wat een Mac-opschoner nooit mag verwijderen](/nl/articles/what-a-mac-cleaner-must-never-delete/).

Het gaat naar de prullenbak, niet direct van de schijf af. Je leegt de prullenbak later, nadat de andere apps zijn gestart.

Achtergebleven inlogobjecten zijn dezelfde resten in een andere lijst. Hoe je ziet wat er nog met de Mac start, staat in [Wat er met je Mac start naast Apple](/nl/articles/what-starts-with-your-mac-besides-apple/).

## Bronnen

- Apple, [Apps verwijderen of de-installeren op de Mac](https://support.apple.com/en-us/102610). Bijgewerkt op 8 juni 2026. Gebruik het eigen verwijderprogramma van de app als hij er een heeft. Slepen naar de prullenbak verwijdert geen documenten die je maakte, en zegt geen abonnement op.
- r/macapps, [welk verwijderprogramma de meeste bestanden verwijdert, 18 december 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/). Het verwijderen van Zed pikte ook Zen op.
