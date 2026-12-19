#!/bin/bash
# session-orient.sh — hook SessionStart di Metis: orienta Claude all'avvio di ogni sessione nel vault.
# Lo stdout viene aggiunto al contesto della sessione.
#
# Inietta il livello «nucleo» della memoria: il profilo (profilo-nucleo.md) e lo stato attuale
# (_Claude.md, da «## Stato attuale» in fondo). CLAUDE.md e l'indice MEMORY.md li carica Claude Code da sé.
# Poi pochi segnali calcolati: sunto del doctor, avvio dell'onboarding da fare, operazioni di inizio mese,
# impegni scaduti, note con frontmatter incompleto, Inbox.
# Il tetto del testo iniettato sta nella tabella «Tetti del contesto» di _Claude.md; il doctor lo misura.
#
# Fuori dal vault configurato l'hook non scrive niente: il plugin può essere attivo anche in altri progetti.

export LC_ALL="${LC_ALL:-en_US.UTF-8}" LANG="${LANG:-en_US.UTF-8}"
METIS_ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export METIS_ROOT
# shellcheck source=../scripts/lib/config.sh
source "$METIS_ROOT/scripts/lib/config.sh"

INPUT=$(cat 2>/dev/null)
metis_carica_config || exit 0

# La sessione è nel vault? cwd dal JSON dell'evento, poi CLAUDE_PROJECT_DIR, poi la cartella corrente.
CWD=$(printf '%s' "$INPUT" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
DOVE="${CWD:-${CLAUDE_PROJECT_DIR:-$PWD}}"
if ! metis_dentro_vault "$DOVE"; then
  # Sessione aperta in una cartella che contiene il vault (per esempio la cartella Documenti, scelta nel tab Code
  # dell'app): una riga sola, per riaprirla nel posto giusto. Altrove l'hook tace: il plugin vale anche per altri progetti.
  case "$METIS_VAULT/" in "${DOVE%/}"/*)
    echo "${METIS_PRODOTTO}: questa sessione è in $DOVE, che contiene il vault di ${METIS_PRODOTTO}. Per lavorare con ${METIS_PRODOTTO} si apre la sessione nella cartella del vault: $METIS_VAULT" ;;
  esac
  exit 0
fi

CL="$METIS_CL"
OGGI=$(date '+%Y-%m-%d')

echo "=== ${METIS_PRODOTTO}: orientamento della sessione ($OGGI) ==="
echo ""

# 0. Dopo una compattazione: la traccia salvata dall'hook pre-compact.
SOURCE=$(printf '%s' "$INPUT" | sed -n 's/.*"source"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
if [ "$SOURCE" = "compact" ] && [ -f "$CL/cache/pre-compact.md" ]; then
  echo "--- RIPRESA DOPO LA COMPATTAZIONE ---"
  cat "$CL/cache/pre-compact.md"
  echo ""
fi

# 1. Salute del sistema: la riga del semaforo e i punti da guardare, dal report del doctor.
if [ -f "$CL/doctor.md" ]; then
  echo "--- SALUTE DEL SISTEMA (doctor) ---"
  grep -m1 -E '^\*\*(🟢|🟡|🔴)' "$CL/doctor.md" | sed 's/\*\*//g'
  sed -n '/^## Da guardare/,/^## Dettaglio/p' "$CL/doctor.md" | grep -E '^- (⚠️|❌)' | head -10
  echo "→ Report completo: $METIS_RUOLO_CLAUDE/doctor.md"
  echo ""
fi

# 2. Profilo: il nucleo, per intero.
if [ -f "$CL/profilo-nucleo.md" ]; then
  echo "--- PROFILO (nucleo) ---"
  metis_senza_frontmatter "$CL/profilo-nucleo.md"
  echo ""
fi

# 3. Stato attuale.
if [ -f "$CL/_Claude.md" ]; then
  echo "--- STATO ATTUALE ---"
  metis_stato_attuale
  echo ""
fi

echo "--- DA FARE ALL'AVVIO ---"
SEGNALI=0

# 4a. Copia del plugin cambiata (aggiornamento, passaggio dal terminale all'app): regole dei giri e LaunchAgent usano
#     ancora una copia sparita o di un'altra versione. Lo stesso controllo, più completo, è aggiorna.sh controlla.
VERS_ORA=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$METIS_ROOT/.claude-plugin/plugin.json" 2>/dev/null | head -1)
ROOT_ORA=$(cd "$METIS_ROOT" 2>/dev/null && pwd -P)
while IFS= read -r ALTRA; do
  [ -n "$ALTRA" ] || continue
  [ "$(cd "$ALTRA" 2>/dev/null && pwd -P)" = "$ROOT_ORA" ] && continue
  VERS_ALTRA=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$ALTRA/.claude-plugin/plugin.json" 2>/dev/null | head -1)
  [ -d "$ALTRA" ] && [ "$VERS_ALTRA" = "$VERS_ORA" ] && continue   # stessa versione in un'altra cartella (app e terminale): va bene
  if [ -d "$ALTRA" ]; then COME="la versione ${VERS_ALTRA:-?} in $ALTRA"; else COME="$ALTRA, che non esiste più (giri automatici fermi)"; fi
  echo "- Aggiornamento dell'installazione da fare: questa copia di ${METIS_PRODOTTO} è la ${VERS_ORA:-?}, ma regole e giri automatici usano $COME. Proporre l'aggiornamento (skill installa, «Aggiornare un'installazione»): bash \"$METIS_ROOT/scripts/aggiorna.sh\" controlla, poi esegui. Non tocca profilo, stati né note."
  SEGNALI=1; break
done < <(grep -ohE '/[^"*()<>]+/scripts/doctor\.sh' "$(dirname "${METIS_CONFIG:-$HOME/.config/metis/config}")/permessi-routine.json" "${METIS_LAUNCHAGENTS:-$HOME/Library/LaunchAgents}/$METIS_LABEL".*.plist "${METIS_SYSTEMD_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user}/$METIS_LABEL".*.service 2>/dev/null | sed 's|/scripts/doctor\.sh$||' | sort -u)

# 4. Avvio dell'onboarding non fatto. Il resto del profilo si completa nell'uso e non si segnala (24/10/2026).
NAVVIO=$(metis_avvio_residui)
if [ "${NAVVIO:-0}" -gt 0 ]; then
  echo "- Avvio da fare: $NAVVIO sezioni AVVIO nel profilo. Proporre l'avvio con la skill onboarding (dieci minuti)."
  SEGNALI=1
fi

# 5. Prima sessione del mese: casi del mese chiuso ancora in correzioni.md, log di sessione da compattare.
MESEPREC=$(metis_mese_prec)
if [ -f "$CL/correzioni.md" ] && grep -q "^## $MESEPREC-" "$CL/correzioni.md" 2>/dev/null; then
  N=$(grep -c "^## $MESEPREC-" "$CL/correzioni.md")
  echo "- Inizio mese: $N casi di $MESEPREC in correzioni.md da distillare in regole-di-metodo.md e archiviare in archivio/correzioni-$MESEPREC.md (CLAUDE.md, «Prima sessione del mese»)."
  SEGNALI=1
fi
# Revisione mensile delle tracce (decisione del 6/10/2026): Claude la propone, il cliente decide. Nei primi 10 giorni,
# finché non c'è revisioni/<mese>/ (la crea la revisione, oppure Claude con RINUNCIA.md se il cliente dice no).
G=$(date +%d); G=${G#0}
if [ "$G" -le 10 ] && [ ! -d "$CL/revisioni/$MESEPREC" ]; then
  echo "- Inizio mese: proporre al cliente, in una riga, la revisione delle tracce di $MESEPREC (skill revisione-mensile): costa quota, le trascrizioni durano circa 30 giorni. Se dice no: creare revisioni/$MESEPREC/RINUNCIA.md con la data."
fi
if ls "$CL/sessioni/$MESEPREC"-*.md >/dev/null 2>&1; then
  echo "- Inizio mese: log di sessione di $MESEPREC da compattare in sessioni/archivio/$MESEPREC.md."
  SEGNALI=1
fi

# 5b. Sessioni chiuse senza «chiudi sessione»: trascrizioni di Claude Code degli ultimi 7 giorni (fuori dal vault,
# in ~/.claude/projects/), giorno per giorno: una sessione lunga più giorni conta per ciascuno dei giorni in cui il cliente
# ha scritto (0.7.2: non quelli in cui ha solo risposto Claude o è arrivato il risultato di uno strumento). Un giorno è
# coperto se il suo log racconta una sessione, non solo i giri automatici, che lo creano ogni giorno, anche dopo che il
# mese è stato compattato in sessioni/archivio/ (metis_log_coperto). Le trascrizioni dei giri, delle conversazioni dal bot
# e delle prove dei moduli («Rispondi solo: ok», 0.7.2) non si contano: riconoscibili dal primo messaggio, non hanno un
# «chiudi sessione». La trascrizione non si copia: la si legge a richiesta.
SESSIONE=$(printf '%s' "$INPUT" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
BASE="${METIS_CLAUDE_PROJECTS:-$HOME/.claude/projects}"
GIORNI_PY='
import datetime, json, os, sys
sessione, oggi = sys.argv[1], sys.argv[2]
limite = (datetime.date.fromisoformat(oggi) - datetime.timedelta(days=7)).isoformat()
AUTOMATICI = ("[Giro automatico", "[Messaggio del cliente dal bot Telegram", "Rispondi solo: ok")
def del_cliente(o):   # testo di un messaggio scritto dal cliente, o "" (risultati degli strumenti, avvisi di sistema)
    if not isinstance(o, dict) or o.get("type") != "user" or o.get("isMeta"):
        return ""
    c = (o.get("message") or {}).get("content", "")
    if isinstance(c, list):
        c = " ".join(b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text")
    c = str(c).strip()
    return "" if c.startswith("<system-reminder>") else c
for p in sys.stdin.read().splitlines():
    if not p or (sessione and os.path.basename(p) == sessione + ".jsonl"):
        continue
    giorni, primo = set(), None
    try:
        for riga in open(p, encoding="utf-8", errors="ignore"):
            # si decodificano solo le righe del cliente: i risultati degli strumenti, lunghi, si saltano senza leggerli
            if "\"user\"" not in riga or "\"tool_result\"" in riga:
                continue
            try: o = json.loads(riga)
            except ValueError: continue
            t = del_cliente(o)
            if not t:
                continue
            if primo is None:
                primo = t
                if primo.startswith(AUTOMATICI): break
            try: giorni.add(datetime.datetime.fromisoformat(str(o.get("timestamp", "")).replace("Z", "+00:00")).astimezone().strftime("%Y-%m-%d"))
            except ValueError: pass
    except OSError:
        continue
    if primo is None or primo.startswith(AUTOMATICI):
        continue
    if not giorni:
        giorni = {datetime.date.fromtimestamp(os.path.getmtime(p)).isoformat()}
    for g in sorted(giorni):
        if limite <= g < oggi:
            print(g + "\t" + p)
'
NONCHIUSE=$(for d in "$DOVE" "$METIS_VAULT"; do
    p=$(cd "$d" 2>/dev/null && pwd -P) || continue
    printf '%s\n' "$BASE/$(printf '%s' "$p" | sed 's/[^A-Za-z0-9]/-/g')"
  done | sort -u | while IFS= read -r dir; do
    find "$dir" -maxdepth 1 -name '*.jsonl' -mtime -8 2>/dev/null
  done | python3 -c "$GIORNI_PY" "$SESSIONE" "$OGGI" 2>/dev/null | while IFS=$'\t' read -r g f; do
    metis_log_coperto "$g" || printf '%s\t%s\n' "$g" "$f"
  done | sort -r | head -3)
if [ -n "$NONCHIUSE" ]; then
  printf '%s\n' "$NONCHIUSE" | while IFS=$'\t' read -r g f; do
    echo "- Sessione del $g chiusa senza «chiudi sessione» (manca sessioni/$g.md). Proporre di ricostruire il log: python3 \"$METIS_ROOT/scripts/trascrizione.py\" \"$f\" --giorno $g"
  done
  SEGNALI=1
fi

# 6. Impegni palla:me scaduti, nelle sole sezioni «## Impegni» (0.7.1).
if [ -d "$CL/stati" ]; then
  SCAD=$(metis_impegni_aperti "$CL/stati/"*.md | grep -E '\| *[0-9]{4}-[0-9]{2}-[0-9]{2} *\| *palla:me' \
    | awk -F'|' -v oggi="$OGGI" '{ d=$2; gsub(/ /,"",d); if (d < oggi) n++ } END { print n+0 }')
  if [ "${SCAD:-0}" -gt 0 ]; then
    echo "- $SCAD impegni palla:me con la scadenza passata negli stati (skill impegni)."
    SEGNALI=1
  fi
fi

# 7. Note toccate negli ultimi 7 giorni con il frontmatter incompleto (fuori da _Claude, template, journal).
ESCLUSI=("$CL" "$(metis_ruolo TEMPLATE)" "$(metis_ruolo JOURNAL)" "$(metis_ruolo RISERVATA)")
INCOMPLETE=""
while IFS= read -r f; do
  salta=0
  for e in "${ESCLUSI[@]}"; do [ -n "$e" ] && case "$f" in "$e"/*) salta=1 ;; esac; done
  [ "$salta" -eq 1 ] && continue
  case "$f" in */.obsidian/*|*/.trash/*|*/.claude/*) continue ;; esac   # .claude: skill e comandi del progetto, non note
  # File di lavoro delle cartelle dei lavori (ricevuti, fonti, consegnati): per il CLAUDE.md non sono note e non hanno
  # frontmatter (0.7.2; il doctor li escludeva già).
  case "$f" in */_IN/*|*/_fonti/*|*/_OUT/*) continue ;; esac
  # File di istruzioni alla radice del vault: non sono note e non hanno frontmatter.
  case "$f" in "$METIS_VAULT"/CLAUDE.md|"$METIS_VAULT"/CLAUDE.local.md) continue ;; esac
  if [ "$(head -1 "$f" 2>/dev/null)" != "---" ]; then INCOMPLETE="$INCOMPLETE; $(basename "$f" .md) (senza frontmatter)"; continue; fi
  FM=$(awk 'NR==1{next} $0=="---"{exit} {print}' "$f" 2>/dev/null)
  MANCA=""
  for k in $METIS_FRONTMATTER_CHIAVI; do printf '%s\n' "$FM" | grep -q "^$k:" || MANCA="$MANCA $k"; done
  [ -n "$MANCA" ] && INCOMPLETE="$INCOMPLETE; $(basename "$f" .md) (manca$MANCA)"
done < <(find "$METIS_VAULT" -maxdepth 5 -name "*.md" -mtime -7 2>/dev/null | head -300)
if [ -n "$INCOMPLETE" ]; then
  echo "- Frontmatter incompleto, da sistemare per primo:${INCOMPLETE#;}" | cut -c1-600
  SEGNALI=1
fi

# 8. Inbox: note in attesa per fonte attiva.
INBOX=$(metis_ruolo INBOX)
if [ -n "$INBOX" ] && [ -d "$INBOX" ]; then
  TOT=$(find "$INBOX" -maxdepth 2 -name "*.md" 2>/dev/null | wc -l | tr -d ' ')
  [ "$TOT" -gt 0 ] && { echo "- Inbox: $TOT note in attesa."; SEGNALI=1; }
fi

[ "$SEGNALI" -eq 0 ] && echo "Niente da segnalare."
echo ""
echo "→ Prima di processare contenuti o di un lavoro sostanziale: $METIS_RUOLO_CLAUDE/regole-di-metodo.md"
echo "→ Prima di proporre alternative a una scelta fatta: $METIS_RUOLO_CLAUDE/decisioni.md"
echo "=== fine orientamento ==="
exit 0
