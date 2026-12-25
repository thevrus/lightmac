---
title: Cosa si avvia con il tuo Mac oltre ad Apple
description: Un primo minuto lento è spesso app che hai chiesto di aprire. Ecco come distinguere un elemento di login da un residuo e cosa LightMac non disattiverà.
date: 2026-12-10
updated: 2026-12-11
---

Un Mac lento per il primo minuto e poi a posto sta spesso ancora aprendo ciò che gli hai detto di aprire. Apple conserva due elenchi: gli elementi che si aprono all'accesso e le app autorizzate a lavorare mentre sono chiuse. Un terzo insieme, launch agent e daemon, non appare mai in nessuno dei due elenchi. Alcuni di quelli sono residui di app che hai già eliminato.

## Come vedo cosa si apre all'accesso su un Mac?

Apri Impostazioni di Sistema, Generali, [Elementi di login ed estensioni](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).

Apri all'accesso sono app, documenti, cartelle e server che si aprono quando accedi. Rimuovine uno selezionandolo. L'attività in background delle app è l'interruttore per il lavoro che un'app svolge mentre non è aperta, come verificare gli aggiornamenti o sincronizzare. Sono lavori diversi. Un'app può essere assente da Apri all'accesso e continuare a girare in background.

Per vedere il Mac senza nessuno di essi, una volta, [tieni premuto Maiusc](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) mentre fai clic su Accedi, oppure tieni premuto Maiusc durante la barra di avanzamento all'avvio se non vedi mai la finestra di accesso. Rilascia Maiusc quando appare il desktop. Quell'accesso salta l'elenco. Non lo cambia. Se quell'accesso è rapido e il successivo è di nuovo lento, l'elenco è la causa. Il resto di un Mac lento, quando il disco non è il problema, è in [Perché il mio Mac è lento?](/it/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Perché un'app eliminata si avvia ancora all'accesso?

Eliminare un'app non elimina sempre l'helper che ha registrato. L'helper è un piccolo plist. I tuoi vivono in `~/Library/LaunchAgents`. Quelli per ogni utente vivono in `/Library/LaunchAgents`. Quelli che si avviano con la macchina, come il sistema, vivono in `/Library/LaunchDaemons`.

Un residuo è il caso in cui il programma a cui punta quel plist non esiste più e l'app in cui si trovava non è installata. Può ancora essere chiamato ad avviarsi. Non può svolgere il lavoro. Quelli sono i primi da disattivare, poi da rimuovere con il resto di quell'app. Come gli altri file dell'app sopravvivono al Cestino è in [Cosa resta dopo aver eliminato un'app per Mac](/it/articles/what-remains-after-you-delete-a-mac-app/).

Alcuni plist si riavviano ogni volta che si fermano (`KeepAlive`), o a un timer, o quando un file cambia. Costano più di un elemento che gira una volta all'accesso ed esce. Il record dice quale. Leggilo prima di decidere che l'elemento è inattivo.

## Cosa elenca LightMac e cosa lascia a Impostazioni di Sistema

Si avvia con il tuo Mac, dentro Il mio Mac, legge le tre cartelle qui sopra e salta qualsiasi cosa di Apple stessa. `/System/Library` non viene mai letto. L'elenco è raggruppato per app, residui per primi. Ogni riga dice cos'è, quando gira e il percorso del record.

Non disattiva nulla e non elimina il plist. L'unico pulsante apre Elementi di login in Impostazioni di Sistema, che è dove macOS ti permette di modificare l'elenco.

L'elenco Elementi di login di macOS stesso richiede una password di amministratore per essere letto. LightMac non chiede mai quella password, quindi quell'elenco viene nominato come non letto e usi Impostazioni di Sistema per esso. I record che i permessi dei file tengono chiusi sono nominati anch'essi e lasciati stare.

## Cosa non disattivare

Gli elementi propri di Apple non sono nell'elenco di LightMac e non sono la cosa con cui sperimentare. Un helper la cui app usi ancora e il cui lavoro riconosci (una sincronizzazione, uno strumento della barra dei menu che apri ogni giorno) resta. Disattiva un elemento che non riconosci, fai logout e di nuovo login e vedi se ti manca. Poi il successivo. Un mucchio di interruttori azionati insieme ti lascia incapace di dire quale serviva al Mac.

Se il programma non esiste già più, disattivare l'elemento non elimina il plist. Rimuovere quel file appartiene al resto dell'app disinstallata e va nel Cestino, non direttamente fuori dal disco.

## Fonti

- Apple, [Elementi di login ed estensioni](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac). Apri all'accesso e Attività in background delle app.
- Apple, [Aprire automaticamente gli elementi all'accesso](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). Il salto con il tasto Maiusc dura un accesso.
