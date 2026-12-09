#!/bin/bash
# metis-agent.sh — un giro automatico di Claude nel vault del cliente, lanciato da un LaunchAgent.
# Uso: metis-agent.sh <lavoro>      lavori: daily-digest, daily-sera, weekly-digest, inbox-processor
#
# Il giro: claude -p nel vault con le regole delle routine (--settings), i server MCP delle routine (--mcp-config),
# gli strumenti MCP ammessi per nome (--allowedTools), modalità acceptEdits. La guardia del plugin resta attiva:
# in un giro automatico una richiesta di conferma vale come un no, quindi niente invii e niente cancellazioni.
# Esito: una riga nella nota del giorno sotto «# Memo» (🤖 riuscito, ⚠️ metis-agent fallito, che il doctor cerca)
# e il resoconto in coda al log di sessione del giorno. Log tecnico in $METIS_LOG_DIR/<lavoro>.log.
# Un lavoro la cui skill non è nel plugin non parte, e lo dice.
# Tempo massimo (0.7.1): METIS_GIRO_MINUTI_MAX, default 60. Se il Mac va in stop durante un giro, il giro riprende al
# risveglio, anche giorni dopo; il controllo guarda l'orologio vero ogni pochi secondi, quindi al risveglio un giro oltre
# il tempo si ferma subito. La data di partenza è scritta nel prompt; se il giro finisce in un altro giorno, la nota di
# quel giorno ha un avviso.

set -uo pipefail
METIS_ROOT="${METIS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export METIS_ROOT
source "$METIS_ROOT/scripts/lib/config.sh"
metis_carica_config || { echo "metis-agent: ${METIS_ERRORE}" >&2; exit 2; }
LAVORO="${1:-}"
CFG_DIR="$(dirname "${METIS_CONFIG:-$HOME/.config/metis/config}")"
CLAUDE="${METIS_CLAUDE:-$(command -v claude || echo "$HOME/.local/bin/claude")}"
OGGI=$(date '+%Y-%m-%d'); ORA=$(date '+%H:%M')
JOURNAL=$(metis_ruolo JOURNAL); DAILY="$JOURNAL/$OGGI.md"
LIMITE="${METIS_GIRO_SECONDI_MAX:-$(( ${METIS_GIRO_MINUTI_MAX:-60} * 60 ))}"   # i secondi servono alle prove
mkdir -p "$METIS_LOG_DIR" "$JOURNAL" "$METIS_CL/sessioni"

# Regola in testa a ogni prompt: un giro non ha un dopo.
RISERV=""; [ -n "${METIS_RUOLO_RISERVATA:-}" ] && RISERV=" Il vault ha una cartella riservata (${METIS_RUOLO_RISERVATA%/}): find e grep -r che partono dalla radice del vault vengono bloccati; cerca con Glob e Grep, che la escludono, o parti da una sottocartella."
# La strada della posta e le cartelle dei documenti si dicono al giro: la regola condizionale del CLAUDE.md («posta dal
# server locale, solo se installato») un giro senza nessuno la prendeva per buona e saltava la posta; e leggere la
# configurazione con «bash -c» è un comando composto, che le regole delle routine rifiutano (prova sul server, 6/11/2026).
if [ "${METIS_POSTA:-connettori}" = locale ]; then
  POSTA=" Posta: dal server locale gmail-locale (strumenti mcp__gmail-locale__…)."
else
  POSTA=" Posta: dal connettore Gmail di claude.ai (strumenti mcp__claude_ai_Gmail__…, in sola lettura); il server locale gmail-locale qui non c'è e la regola del CLAUDE.md sulla posta locale non vale."
fi
CARTELLE=" Configurazione già letta: documenti $METIS_DOCUMENTI, cartella dei lavori $METIS_FONTI; non serve rileggerla."
# Telegram dalla configurazione, non dallo stato di un lavoro (0.7.1): un giro che leggeva «manca il token» nella
# prossima-azione di uno stato vecchio non mandava il messaggio del mattino, con il bot funzionante.
TG_PY="$METIS_ROOT/scripts/telegram/metis_telegram.py"
if printf ' %s ' "${METIS_MODULI:-}" | grep -q ' telegram ' && python3 "$TG_PY" configurato >/dev/null 2>&1; then
  TELEGRAM=" Telegram: modulo attivo, bot e chat configurati; i messaggi al cliente si mandano con python3 \"$TG_PY\" invia. Lo decide la configurazione, non ciò che dicono gli stati dei lavori."
else
  TELEGRAM=" Telegram: non configurato in questa installazione; niente messaggi sul telefono."
fi
# Data del giro (0.7.1): se il Mac va in stop durante il giro, il giro riprende al risveglio e l'orologio dice un altro giorno.
DATA=" Data del giro: $OGGI, partito alle $ORA. La nota del giorno è quella del $OGGI ($DAILY): «oggi» è il $OGGI anche se il giro finisse dopo mezzanotte."
REGOLA="[Giro automatico di $METIS_PRODOTTO, senza nessuno davanti allo schermo. Scrivi in italiano: note, resoconto e messaggi. Cartella del plugin: $METIS_ROOT. Un giro non ha un dopo: niente attese, niente lavori in background, niente domande. Non mandare mail né messaggi a nessuno: prepara bozze. Al cliente scrivi sul telefono solo ciò che la skill prevede: un riepilogo, una cosa urgente o una risposta pronta da incollare; il resto aspetta il riepilogo. Comandi di shell semplici, uno per volta, senza variabili né catene con «;» o «&&»: quelli composti vengono rifiutati; per leggere e cercare file usa gli strumenti Read, Grep e Glob. La riga d'esito «🤖 HH:MM <giro>: …» nel «# Memo» la scrive il lanciatore: non scriverla tu; il contenuto del giro (per esempio il briefing) va dove dice la skill. Chiudi con un resoconto di tre righe al massimo: che cosa hai fatto, dove l'hai scritto, che cosa resta.$DATA$RISERV$POSTA$TELEGRAM$CARTELLE]"

case "$LAVORO" in
  daily-digest)    SKILL=daily-digest;    COMPITO="Esegui la skill daily-digest in modalità mattino." ;;
  daily-sera)      SKILL=daily-digest;    COMPITO="Esegui la skill daily-digest in modalità sera." ;;
  weekly-digest)   SKILL=weekly-digest;   COMPITO="Esegui la skill weekly-digest." ;;
  inbox-processor) SKILL=inbox-processor; COMPITO="Esegui la skill inbox-processor sulle note dell'Inbox." ;;
  manutenzione)    SKILL=manutenzione;    COMPITO="Esegui la skill manutenzione: ripara ciò che il doctor ha trovato e manda il rendiconto." ;;
  *) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac

nuova_daily() {  # nuova_daily <file> <giorno>: la nota del giorno con le chiavi di frontmatter del cliente (METIS_FRONTMATTER_CHIAVI)
  {
    echo "---"
    for k in $METIS_FRONTMATTER_CHIAVI; do
      case "$k" in
        created_at|created|date|data) echo "$k: $2" ;;
        tags) echo "tags:"; case " $METIS_TAG_PREFISSI " in *" tipo "*) echo "- tipo/daily" ;; *) echo "- daily" ;; esac ;;
        up) echo "up:"; echo "- '[[$(basename "$JOURNAL")]]'" ;;
        *) echo "$k:" ;;
      esac
    done
    printf -- '---\n\n# Memo\n'
  } > "$1"
}
memo() {  # memo <riga> [<giorno>]: una riga sotto «# Memo» nella nota del giorno di partenza, o di <giorno> (creata se manca)
  local g="${2:-$OGGI}"; local f="$JOURNAL/$g.md"
  [ -f "$f" ] || nuova_daily "$f" "$g"
  grep -q '^# Memo' "$f" || printf '\n# Memo\n' >> "$f"
  python3 - "$f" "$1" <<'PY'
import sys
p, riga = sys.argv[1], sys.argv[2]
t = open(p, encoding="utf-8").read().split("\n")
i = next(n for n, l in enumerate(t) if l.strip() == "# Memo")
j = i + 1
while j < len(t) and not t[j].startswith("#"):
    j += 1
while j > i + 1 and t[j - 1].strip() == "":
    j -= 1
t.insert(j, riga)
open(p, "w", encoding="utf-8").write("\n".join(t))
PY
}

if [ ! -f "$METIS_ROOT/skills/$SKILL/SKILL.md" ]; then
  memo "- ⚠️ metis-agent $ORA $LAVORO: non partito, la skill $SKILL non è ancora nel plugin"
  echo "metis-agent: skill $SKILL assente nel plugin" >&2; exit 1
fi

# Inbox: se non c'è niente da lavorare, il giro non parte (niente quota spesa a vuoto).
if [ "$LAVORO" = inbox-processor ]; then
  N=$(find "$(metis_ruolo INBOX)" -name '*.md' -not -path '*/files/*' 2>/dev/null | wc -l | tr -d ' ')
  if [ "$N" = 0 ]; then echo "metis-agent: Inbox vuota, giro saltato"; exit 0; fi
fi

# Il giro usa le skill della stessa copia di cui esegue gli script (--plugin-dir prevale su ogni altra copia con lo stesso
# nome): così non dipende da quale copia del plugin è installata o sincronizzata in quel momento (terminale, app).
ARGS=(-p --output-format json --permission-mode acceptEdits --plugin-dir "$METIS_ROOT")
[ -f "$CFG_DIR/permessi-routine.json" ] && ARGS+=(--settings "$CFG_DIR/permessi-routine.json")
[ -f "$CFG_DIR/mcp-routine.json" ] && ARGS+=(--mcp-config "$CFG_DIR/mcp-routine.json")
STRUMENTI="$(bash "$METIS_ROOT/scripts/configura.sh" get METIS_ROUTINE_STRUMENTI 2>/dev/null)"
[ -n "$STRUMENTI" ] && ARGS+=(--allowedTools $STRUMENTI)

INIZIO=$(date +%s)
# La guardia riconosce il giro da queste due variabili: niente comandi di rete, WebFetch solo sui link già nell'Inbox.
export METIS_GIRO="$LAVORO" METIS_GIRO_INIZIO="$INIZIO"
# Claude gira in sottofondo; il lanciatore guarda l'orologio ogni pochi secondi e lo ferma oltre il tempo massimo.
# L'orologio è quello vero (date), non un timer del processo: dopo uno stop del Mac il conto tiene anche il sonno.
LAV=$(mktemp -d); trap 'rm -rf "$LAV"' EXIT
printf '%s\n\n%s\n' "$REGOLA" "$COMPITO" > "$LAV/prompt"
( cd "$METIS_VAULT" && exec "$CLAUDE" "${ARGS[@]}" < "$LAV/prompt" > "$LAV/uscita" 2>>"$METIS_LOG_DIR/$LAVORO.log" ) &
PID=$!; SCADUTO=""
while kill -0 "$PID" 2>/dev/null; do
  if [ $(( $(date +%s) - INIZIO )) -ge "$LIMITE" ]; then
    SCADUTO=1; kill -TERM "$PID" 2>/dev/null
    for _ in 1 2 3 4 5; do kill -0 "$PID" 2>/dev/null || break; sleep 1; done
    kill -KILL "$PID" 2>/dev/null
    break
  fi
  sleep "${METIS_GIRO_PASSO:-5}"
done
wait "$PID" 2>/dev/null; RC=$?
OUT=$(cat "$LAV/uscita" 2>/dev/null)
DURATA=$(( $(date +%s) - INIZIO ))
FINE_GIORNO="${METIS_PROVA_GIORNO_FINE:-$(date '+%Y-%m-%d')}"   # METIS_PROVA_GIORNO_FINE: solo per le prove
FINE_ORA=$(date '+%H:%M')
# Giro finito in un altro giorno (Mac in stop durante il giro): l'avviso va nella nota del giorno in cui finisce,
# perché chi la apre non cerchi lì il briefing, che sta nella nota del giorno di partenza (o non c'è, se il giro è fermato).
altro_giorno() {
  [ "$FINE_GIORNO" != "$OGGI" ] || return 0
  memo "- ⚠️ $FINE_ORA giro $LAVORO del $OGGI (partito alle $ORA) finito solo oggi, dopo $(( DURATA / 60 )) minuti: il Mac era in stop. $1" "$FINE_GIORNO"
}
RESOCONTO=$(printf '%s' "$OUT" | python3 -c 'import json,sys
try:
    d = json.load(sys.stdin); print(("ERRORE " if d.get("is_error") else "") + (d.get("result") or "").strip())
except Exception: print("ERRORE uscita non leggibile")' 2>/dev/null)
# Azioni negate dalle regole delle routine (6/10/2026): un giro che inciampa su un permesso spesso finisce lo stesso,
# con un ripiego, e senza questa riga nessuno lo saprebbe. Nel log gli strumenti e i comandi, nella nota del giorno il numero.
NEGATE=$(printf '%s' "$OUT" | python3 -c 'import json,sys
try: d = json.load(sys.stdin)
except Exception: sys.exit()
for x in d.get("permission_denials") or []:
    i = x.get("tool_input") or {}
    print("%s: %s" % (x.get("tool_name"), (i.get("command") or i.get("file_path") or json.dumps(i, ensure_ascii=False))[:160].replace("\n", " ")))' 2>/dev/null)
NNEG=$(printf '%s' "$NEGATE" | grep -c . ; true)
echo "$(date '+%F %T') rc=$RC ${DURATA}s negate=$NNEG $(printf '%s' "$RESOCONTO" | head -1 | cut -c1-200)" >> "$METIS_LOG_DIR/$LAVORO.log"
[ "$NNEG" -gt 0 ] && printf '%s\n' "$NEGATE" | sed 's/^/    negata: /' >> "$METIS_LOG_DIR/$LAVORO.log"

if [ -n "$SCADUTO" ]; then
  echo "$(date '+%F %T') fermato: oltre il tempo massimo di $LIMITE s" >> "$METIS_LOG_DIR/$LAVORO.log"
  memo "- ⚠️ metis-agent $ORA $LAVORO: fermato dopo $(( DURATA / 60 )) minuti, oltre il tempo massimo di $(( LIMITE / 60 )) (Mac in stop durante il giro, o giro bloccato; vedi $METIS_LOG_DIR/$LAVORO.log)"
  altro_giorno "Il giro è stato fermato: il suo contenuto manca."
  exit 1
fi
if [ "$RC" -ne 0 ] || [ -z "$RESOCONTO" ] || [ "${RESOCONTO#ERRORE}" != "$RESOCONTO" ]; then
  memo "- ⚠️ metis-agent $ORA $LAVORO: fallito (codice $RC, vedi $METIS_LOG_DIR/$LAVORO.log)"
  altro_giorno "Il giro non è riuscito."
  exit 1
fi
NOTA=""; [ "$NNEG" -gt 0 ] && NOTA=" ($NNEG azioni negate dalle regole delle routine: vedi $METIS_LOG_DIR/$LAVORO.log)"
memo "- 🤖 $ORA $LAVORO: $(printf '%s' "$RESOCONTO" | head -1 | cut -c1-200)$NOTA"
printf '\n## %s — giro automatico %s (%s s)\n\n%s\n' "$ORA" "$LAVORO" "$DURATA" "$RESOCONTO" >> "$METIS_CL/sessioni/$OGGI.md"
altro_giorno "L'esito e il contenuto sono nella nota del $OGGI."
exit 0
