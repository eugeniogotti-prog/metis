---
name: installa
description: Installa Metis sul Mac e nel vault del cliente, un blocco alla volta, con un controllo di riuscita alla fine di ogni blocco. Fondamenta (dotazione, struttura del vault, memoria, hook e permessi), poi il profilo con la skill onboarding, poi i moduli facoltativi (MarkItDown, Word, Google, Microsoft 365, Telegram, voce, routine), ciascuno rilanciabile da solo. Trigger: "installa", "installa Metis", "installa telegram", "installa google", "installa microsoft", "installa markitdown", "installa docx", "installa voce", "installa routine", "rifai il blocco", "controlla l'installazione", "aggiorna Metis", "aggiorna l'installazione", "controlla l'aggiornamento di Metis", "passo all'app".
---

# Installa

Claude conduce l'installazione; il cliente fa solo ciò che richiede la sua persona: login, consensi, permessi di macOS, creazione del bot, scelte.

## I principi

1. **Un blocco alla volta, e ogni blocco si chiude con il suo controllo.** Il controllo si esegue e il suo esito si riporta al cliente. Se non passa, il blocco resta aperto e si dice che cosa manca.
2. **Si può rilanciare.** Ogni blocco e ogni modulo guarda che cosa esiste già e fa solo ciò che manca. «Installa telegram» rifà il solo modulo Telegram.
3. **Le note del cliente non si toccano.** In un vault esistente non si sposta, non si rinomina e non si riscrive nessuna nota; si creano solo le cartelle che mancano. PARA si propone solo per un vault nuovo (decisione del 29/9).
4. **Si installa solo ciò che il cliente ha scelto.** La scelta dei moduli si fa al blocco 0 e si scrive nella configurazione (`METIS_MODULI`).
5. **Niente invii, niente segreti in chiaro.** Chiavi e token vanno in file con permessi 600 fuori dal vault; le prove dei canali in uscita si fanno solo verso il cliente stesso.

## Gli strumenti

Gli script stanno nella cartella del plugin (`scripts/`); la configurazione in `~/.config/metis/config`, righe `CHIAVE=valore`, lette e mai eseguite.
- `configura.sh get|set|aggiungi|mostra` — legge e scrive la configurazione, una chiave alla volta.
- `verifica-dotazione.sh [modulo ...]` — che cosa c'è sul Mac e che cosa manca per ciascun modulo.
- `installa-struttura.sh albero|crea|controlla` — cartelle del vault e mappatura dei ruoli.
- `installa-modelli.sh <modelli> "<Nome>"` — i file della memoria.
- `installa-permessi.sh` — le regole di Claude Code per il vault e per le routine.
- `doctor.sh` — il controllo giornaliero, usato anche come controllo di riuscita.
- `aggiorna.sh controlla|esegui|togli-terminale` — porta un'installazione esistente alla copia del plugin in uso (sotto, «Aggiornare un'installazione»).

## La sequenza

| Blocco | Riferimento | Controllo di riuscita |
|---|---|---|
| 0. Dotazione e scelte | `references/blocco-0-dotazione.md` | `verifica-dotazione.sh fondamenta <moduli scelti>` esce con 0; configurazione scritta |
| 1. Struttura del vault | `references/blocco-1-struttura.md` | `installa-struttura.sh controlla` esce con 0 |
| 2. Memoria | `references/blocco-2-memoria.md` | doctor: sezione «Tetti del contesto» tutta ✅ |
| 3. Hook e permessi | `references/blocco-3-hook-permessi.md` | alla sessione nuova compare l'orientamento; una lettura nella cartella riservata è bloccata |
| 4. Moduli scelti | `references/moduli.md` | il controllo di ciascun modulo |
| 5. Avvio | skill `onboarding`, «L'avvio in dieci minuti» | nessuna sezione AVVIO nel profilo; uno stato di lavoro oltre a `onboarding.md`; doctor verde, o giallo con motivi noti |

Le fondamenta (blocchi 0-3) vengono prima di tutto; i moduli di posta e calendario prima dell'avvio, che ne fa la prova. Il resto dell'onboarding (stile dai documenti, schede di dominio, persone, temi) non è un blocco dell'installazione: si fa nell'uso, quando serve.

## Da dove riprendere

All'avvio si legge la configurazione (`configura.sh mostra`) e si eseguono i controlli dei blocchi in ordine, senza cambiare niente: il primo che non passa è il punto da cui si riprende. Si riporta al cliente in una riga per blocco. «Installa <modulo>» salta questa ricognizione e va al modulo, dopo aver controllato che le fondamenta passino.

## Aggiornare un'installazione

Quando l'installazione c'è già (configurazione presente e `profilo-nucleo.md` nella cartella di Claude) e cambia la copia del plugin in uso: una versione nuova, oppure il passaggio dal plugin installato da terminale a quello caricato nell'app di Claude, nel tab Code. L'orientamento all'avvio lo segnala («Aggiornamento dell'installazione da fare»). I blocchi non si rifanno e l'onboarding nemmeno: profilo, stati, correzioni, schede e note restano come sono.

1. `bash "<cartella del plugin>/scripts/aggiorna.sh" controlla`: dice quale copia è in uso, a quale copia puntano ancora regole e giri automatici, e se c'è ancora una copia installata da terminale. Lo si riporta al cliente in due righe. Se dice che **la guardia della copia vecchia è stata modificata a mano**, lo si dice per primo, con le righe trovate e ciò che lasciavano passare: la versione nuova non porta con sé la modifica. Si propone l'eccezione equivalente stretta che lo script indica (per il cestino: solo quello della posta, `METIS_GUARDIA_CONSENTITI`), e la si scrive con `configura.sh set` solo con il sì del cliente; un'apertura più larga di quella si sconsiglia e non si scrive senza che lui l'abbia chiesta con le sue parole.
2. Con il suo sì, `aggiorna.sh esegui`: copia di sicurezza nella cartella della configurazione (`backup/aggiorna-…`, con le istruzioni per tornare indietro), percorsi riallineati nelle regole e nei LaunchAgent, regole nuove della versione, cartelle dei ruoli che mancano, doctor. Si riporta il semaforo.
3. Le righe **«Da sistemare»** (stesse in `controlla` e in `esegui`) sono errori scritti nel vault dalle versioni precedenti: l'avvio come impegno datato nello stato dell'installazione, la riga sulla posta locale nel `CLAUDE.md` dove la posta è dei connettori, i vincoli di MarkItDown su un Mac Intel. Si mostrano al cliente in un elenco e, con un suo sì, si sistemano: la riga dell'avvio si chiude (o va in «Dove siamo», senza data), la riga della posta si toglie, per MarkItDown si rilancia il comando indicato. Se il cliente le aveva già sistemate a mano, lo script non le segnala.
4. Se resta una copia da terminale: `aggiorna.sh togli-terminale`. Con due copie con lo stesso nome il tab Code usa quella dell'app e il terminale quella installata a mano, e gli hook di una delle due non girano. Lo script non toglie la copia da cui sta girando.
5. I file compilati all'installazione (`CLAUDE.md`, regole di metodo, modello di stato) non si aggiornano da soli: sono del cliente. Le regole nuove arrivano con le skill e gli hook. Se il cliente vuole le novità dei modelli, gliele si mostra una per una e si aggiungono solo quelle che conferma.
6. Una riga in `decisioni.md` e nello stato `installazione.md` (se c'è): da quale copia a quale, con la data, e le eccezioni della guardia scelte.

Il passaggio dal terminale all'app, passo per passo per il cliente: `docs/guida-app.md`.

## Stato dell'installazione

L'installazione è un lavoro del cliente come gli altri: `stati/installazione.md` nella cartella di Claude, dal modello di stato, con un impegno per ogni blocco o modulo non chiuso che chiede al cliente un'azione con una data vera (per esempio «creare il bot con @BotFather», `palla:me`). Si crea al blocco 2, quando la cartella di Claude esiste; per i blocchi 0 e 1 fa fede la configurazione.

**Il blocco 5, l'avvio, non è un impegno** (0.7.1): non si scrive con data e `palla:`, né come casella `- [ ]`. Il suo criterio di chiusura dipende dal primo lavoro, e la skill `onboarding` vieta di riproporlo: scritto come impegno datato risultava scaduto ogni giorno. In `installazione.md` sta in «Dove siamo» («Avvio: da fare, lo segnala l'orientamento finché il profilo ha sezioni AVVIO» e poi «Avvio: fatto · YYYY-MM-DD»); lo segue lo stato `onboarding.md`.

## Chiusura di ogni sessione d'installazione

1. Aggiornare lo stato `installazione.md`: blocchi chiusi con la data e l'esito del controllo; impegni rimasti.
2. Lanciare il doctor e riportare il semaforo, se la cartella di Claude esiste già (dal blocco 2); prima del blocco 2 si dice che il controllo arriva con la memoria.
3. Dire al cliente in due righe che cosa è fatto, che cosa resta e come riprendere («quando vuoi, scrivi: installa»).
