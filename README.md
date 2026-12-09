# Metis

**Il metodo di lavoro con Claude, nel tuo vault.**

Metis fa lavorare Claude Code dentro le tue cartelle, con una memoria organizzata che cresce con le tue correzioni. Claude impara chi sei, come scrivi, su che cosa stai lavorando e che cosa gli hai già corretto, e lo ricorda da una sessione all'altra. Dopo qualche settimana lavora come un collaboratore che ti conosce.

Funziona su Mac, con Claude Code e il tuo abbonamento Claude. Obsidian è consigliato per leggere e scrivere le note.

## Che cosa ottieni

- **Un profilo**: le regole su come scrivi e come vuoi lavorare. Parte da un profilo di partenza, nato da mesi di correzioni, che vale da subito: quando una regola non ti somiglia la correggi lavorando, e dopo il primo mese decidi in un solo elenco quali tenere.
- **I tuoi lavori in ordine**: per ogni lavoro un file con l'obiettivo e il perché, a che punto siamo, gli impegni (chi deve muoversi ed entro quando) e i lavori simili già chiusi.
- **Un diario** delle sessioni, con le decisioni e il loro perché.
- **Ciò che Claude sa del tuo campo**, con la fonte e il grado di verifica di ogni affermazione.
- **Una mappa** dei lavori in corso e di quelli chiusi, che a ogni controllo del sistema segnala le cartelle spostate o rinominate.
- **Protezioni**: Claude lavora senza chiederti il permesso a ogni passo, ma mail e messaggi verso altri restano bozze finché non dici di inviarli, e lo stesso vale per gli inviti a un evento e per la condivisione di un file; prima di cancellare cartelle o di operazioni delicate chiede; una cartella riservata, se la indichi, le cartelle con le credenziali del Mac e i file in cui Metis tiene token e chiavi non vengono mai lette; nei giri automatici Claude apre solo i link che hai mandato tu.
- **Moduli facoltativi**: posta e calendario (Google o Microsoft 365), lettura di PDF e documenti Office, consegna delle note come documenti Word, Telegram e note vocali, giri automatici (briefing del mattino, sistemazione degli arrivi, sintesi della sera, riepilogo della settimana).

## Che cosa ti serve

- un Mac con macOS recente e i permessi di amministratore;
- un abbonamento Claude (Pro o Max; con un abbonamento Team o Enterprise dell'organizzazione, i connettori di posta e calendario li abilita l'amministratore);
- **Claude Code** installato (claude.com/claude-code) e collegato al tuo abbonamento;
- una connessione a internet: Metis si scarica da GitHub, dove è pubblico, quindi non servono un account GitHub né un invito;
- se vuoi posta e calendario aziendali Microsoft 365: il consenso, una volta, di un amministratore dell'IT;
- **dieci minuti** per l'avvio: chi sei, quanta autonomia dai a Claude, dove stanno i tuoi file, un lavoro da cui partire.

## Installazione

### 1. Installare il plugin

Nel Terminale:
```bash
claude plugin marketplace add eugeniogotti-prog/metis
claude plugin install metis@metis
claude plugin list
```
L'ultimo comando deve mostrare `metis@metis` con «enabled».

### 2. Lasciar condurre Claude

Entra nella cartella del tuo vault (o creane una vuota, per esempio `~/Documents/Vault`) e apri Claude Code:
```bash
cd ~/Documents/Vault
claude
```
Scrivi **«installa Metis»**. Claude conduce l'installazione un passo alla volta, ti fa le domande e controlla che ogni passo sia riuscito:
1. **il tuo Mac**: che cosa c'è e che cosa manca; se manca un programma, Claude ti dà il comando da lanciare;
2. **le cartelle**: se hai già un vault, Claude propone il ruolo di ogni cartella (lavori, aree, risorse, persone, archivio, arrivi, diario) e **non sposta nessuna nota**; se parti da zero, propone una struttura. Note e documenti di lavoro stanno insieme, una cartella per lavoro con le note e le sottocartelle `_IN/` (ricevuto), `_fonti/` e `_OUT/` (consegnato); le fonti che servono a più lavori stanno nelle risorse, per tema. Se usi Obsidian e preferisci un vault di sole note, i documenti possono restare in una cartella del disco fuori dal vault (`METIS_DOCUMENTI=separati`);
3. **la memoria**: profilo, regole, modelli delle note. Tieni **Obsidian chiuso** in questo passo;
4. **le protezioni**: alla fine Claude ti chiederà di chiudere Claude Code, riaprirlo nella cartella del vault e **accettare la finestra che chiede se ti fidi della cartella** (ed eventualmente l'avviso sulla modalità senza richieste di permesso). Senza quel sì le protezioni non valgono;
5. **i moduli** che scegli, uno alla volta, anche in giorni diversi: «installa google», «installa microsoft», «installa markitdown», «installa docx», «installa telegram», «installa voce», «installa routine»;
6. **l'avvio**, dieci minuti: Claude ti chiede chi sei, quanta autonomia vuoi dargli e dove stanno i tuoi file, prova posta e calendario e apre il primo lavoro. Il resto (lo stile dai tuoi documenti, le schede di merito, le persone) si fa lavorando, quando serve.

## Come si lavora: quattro gesti

Pensa a Claude come a un collaboratore junior appena arrivato: capace e veloce, ma all'inizio non conosce te né il tuo lavoro. Lo formi lavorando insieme e lui cresce; a differenza di un junior in carne e ossa, non dimentica niente di ciò che gli insegni, perché lo scrive.

1. **Aprire**: Claude Code nella cartella del vault. Prima che tu dica una parola, Claude ha già letto il tuo profilo, lo stato dei lavori, gli impegni in scadenza e l'esito dell'ultimo controllo del sistema.
2. **Correggere**: quando un risultato non va, spiega il perché e lascia che il lavoro lo rifaccia lui: **«questo non va perché…, d'ora in poi…»**. Se lo sistemi a mano, non impara. Le regole di stile che confermi entrano subito nel profilo; ogni mese le correzioni diventano regole stabili.
3. **Chiudere**: prima di uscire scrivi **«chiudi sessione»**, poi `/exit`. Claude scrive il diario, aggiorna i lavori, le persone e ciò che ha imparato. Se esci senza chiudere, il giorno dopo te lo segnala e propone di ricostruire il diario.
4. **Decidere**: Claude prepara, tu approvi. Quanto deve chiederti e quanto può fare da solo è una regola del profilo, che cambi quando vuoi.

La guida breve per tutti i giorni è in [docs/guida-cliente.md](docs/guida-cliente.md).

## Abbonamento, quota e login

- Claude Code usa il tuo abbonamento: la quota è una sola per claude.ai e Claude Code, e la consumano anche i giri automatici. `/usage` in Claude Code mostra quanto ne resta.
- Posta e calendario passano dai connettori che attivi su claude.ai (Impostazioni → Connettori). Nei giri automatici Claude li legge e non invia niente.
- Se il login scade, i giri automatici non leggono più posta e calendario e il controllo del mattino lo segnala: apri Claude Code e scrivi `/login`.
- I giri automatici partono solo con il Mac acceso agli orari scelti. Su un server Linux sempre acceso, invece, girano sempre: vedi «Metis su un server Linux» in `docs/procedura-installazione.md`.

## Aggiornare

Quando esce una versione nuova:
```bash
claude plugin marketplace update metis
claude plugin update metis@metis
```
Poi, in Claude Code nel vault: «aggiorna Metis». Le regole e i giri automatici contengono il percorso del plugin, che cambia a ogni versione: Claude fa una copia di sicurezza e li riallinea, senza toccare profilo, lavori e note. Se te ne dimentichi, l'orientamento all'avvio lo segnala. Se avevi modificato a mano un file del plugin, per esempio la guardia, Claude te lo dice e ti propone come ottenere la stessa eccezione dalla configurazione, che gli aggiornamenti non toccano.

Per usare Metis dall'app di Claude (tab Code) invece che dal Terminale: `docs/guida-app.md`.

## Se qualcosa non va

| Che cosa vedi | Che cosa fare |
|---|---|
| `marketplace add` non trova il catalogo | controlla la connessione e di aver scritto `eugeniogotti-prog/metis` esattamente così |
| All'apertura non compare l'orientamento di Metis | riapri Claude Code dentro la cartella del vault; controlla con `claude plugin list` che il plugin sia attivo |
| Le protezioni sembrano non valere | manca il sì alla finestra di fiducia: riapri Claude Code nella cartella del vault e accettala |
| Il controllo del mattino è giallo o rosso | chiedi a Claude «che cosa dice il doctor?»: legge il report e ti propone il rimedio |
| Claude non vede più posta o calendario | `/login` in Claude Code; poi controlla su claude.ai che i connettori siano attivi |
| L'installazione si è interrotta a metà | scrivi di nuovo «installa Metis» (o «installa <modulo>»): riprende dal primo passo non riuscito |

---

*Per chi installa e mantiene Metis: [docs/procedura-installazione.md](docs/procedura-installazione.md).*
