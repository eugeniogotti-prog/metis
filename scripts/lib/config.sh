#!/bin/bash
# config.sh — libreria comune di Metis: legge la configurazione, risolve i ruoli delle cartelle,
# misura i tetti del contesto, fa la guardia su Obsidian.
#
# Uso: source "$METIS_ROOT/scripts/lib/config.sh"; metis_carica_config || exit 0
#
# La configurazione è un file di righe CHIAVE=valore (vedi config/config.example).
# Il file si legge riga per riga e non si esegue: sono accettate solo chiavi METIS_[A-Z0-9_]+.
# Percorso: $METIS_CONFIG se definita, altrimenti ~/.config/metis/config.

# Ruoli delle cartelle e valori di default (struttura PARA alla radice del vault).
# La mappatura ruolo → cartella si cambia nella configurazione, mai qui.
METIS_RUOLI="INBOX PROGETTI AREE RISORSE ARCHIVIO PERSONE JOURNAL TEMPLATE CLAUDE RISERVATA"
_metis_default_ruolo() {
  case "$1" in
    INBOX) echo "0 - Inbox" ;;
    PROGETTI) echo "1 - Progetti" ;;
    AREE) echo "2 - Aree" ;;
    RISORSE) echo "3 - Risorse" ;;
    ARCHIVIO) echo "4 - Archivio" ;;
    PERSONE) echo "3 - Risorse/Persone" ;;
    JOURNAL) echo "Journal" ;;
    TEMPLATE) echo "_Extras/_Templates" ;;
    CLAUDE) echo "_Claude" ;;
    RISERVATA) echo "" ;;
  esac
}

# Legge la configurazione ed esporta le variabili. Ritorna 1 se manca il file o il vault.
metis_carica_config() {
  local cfg="${METIS_CONFIG:-$HOME/.config/metis/config}"
  [ -f "$cfg" ] || { METIS_ERRORE="configurazione non trovata: $cfg"; return 1; }
  local riga chiave valore
  while IFS= read -r riga || [ -n "$riga" ]; do
    riga="${riga%%$'\r'}"
    case "$riga" in ''|'#'*) continue ;; esac
    chiave="${riga%%=*}"; valore="${riga#*=}"
    [[ "$chiave" =~ ^METIS_[A-Z0-9_]+$ ]] || continue
    [ "$chiave" = "$riga" ] && continue
    valore="${valore%%[[:space:]]#*}"                       # commento in coda, se staccato da spazio
    valore="${valore#"${valore%%[![:space:]]*}"}"; valore="${valore%"${valore##*[![:space:]]}"}"
    case "$valore" in \"*\") valore="${valore:1:${#valore}-2}" ;; \'*\') valore="${valore:1:${#valore}-2}" ;; esac
    valore="${valore/#\~/$HOME}"
    printf -v "$chiave" '%s' "$valore"; export "$chiave"
  done < "$cfg"

  [ -n "${METIS_VAULT:-}" ] || { METIS_ERRORE="METIS_VAULT non definito in $cfg"; return 1; }
  METIS_VAULT="${METIS_VAULT%/}"
  [ -d "$METIS_VAULT" ] || { METIS_ERRORE="vault non trovato: $METIS_VAULT"; return 1; }

  local r v
  for r in $METIS_RUOLI; do
    v="METIS_RUOLO_$r"
    [ -n "${!v+x}" ] || printf -v "$v" '%s' "$(_metis_default_ruolo "$r")"
    export "$v"
  done
  export METIS_PRODOTTO="${METIS_PRODOTTO:-Metis}"
  export METIS_CL="$METIS_VAULT/$METIS_RUOLO_CLAUDE"
  # Memoria di Claude Code del vault: ~/.claude/projects/<percorso con ogni carattere non alfanumerico sostituito da «-»>/memory.
  # Il percorso è la radice del repository git che contiene il vault, se c'è; altrimenti il vault stesso
  # (verificato con Claude Code 2.1.284 il 29/9/2026: con il vault dentro un repository la memoria segue la radice del repository).
  # Regola ricavata dal comportamento osservato, da riverificare a ogni versione; se non torna, si fissa METIS_MEMORY_DIR.
  if [ -z "${METIS_MEMORY_DIR:-}" ]; then
    local base; base=$(git -C "$METIS_VAULT" rev-parse --show-toplevel 2>/dev/null) || base="$METIS_VAULT"
    METIS_MEMORY_DIR="$HOME/.claude/projects/$(printf '%s' "$base" | sed 's/[^A-Za-z0-9]/-/g')/memory"
  fi
  export METIS_MEMORY_DIR
  # Documenti accanto alle note per default (decisione del 23/10/2026): la cartella fonti è la cartella dei progetti del
  # vault. Con METIS_DOCUMENTI=separati (chi usa Obsidian e vuole un vault di sole note) il default resta fuori dal vault.
  # Installazioni precedenti: senza METIS_DOCUMENTI ma con una cartella fonti fuori dal vault, valeva «separati» e resta così.
  if [ -z "${METIS_DOCUMENTI:-}" ] && [ -n "${METIS_FONTI:-}" ]; then
    # Il valore è un dato: si sostituisce solo $HOME, mai con eval (una $( ) nel file verrebbe eseguita a ogni
    # caricamento, contro la regola in testa a questo file; revisione di sicurezza del 15/11/2026).
    local f_="${METIS_FONTI//\$\{HOME\}/$HOME}"; f_="${f_//\$HOME/$HOME}"
    case "$f_/" in "$METIS_VAULT"/*) METIS_DOCUMENTI=accanto ;; *) METIS_DOCUMENTI=separati ;; esac
  fi
  export METIS_DOCUMENTI="${METIS_DOCUMENTI:-accanto}"
  if [ "$METIS_DOCUMENTI" = separati ]; then export METIS_FONTI="${METIS_FONTI:-$HOME/Documents/Fonti}"
  else export METIS_FONTI="${METIS_FONTI:-$METIS_VAULT/$METIS_RUOLO_PROGETTI}"; fi
  export METIS_INBOX_FONTI="${METIS_INBOX_FONTI-Clippings files voicenotes}"   # vuoto = Inbox senza sottocartelle
  export METIS_FRONTMATTER_CHIAVI="${METIS_FRONTMATTER_CHIAVI:-created_at tags up}"
  export METIS_TAG_PREFISSI="${METIS_TAG_PREFISSI-tipo argomento contenuto status}"
  export METIS_LABEL="${METIS_LABEL:-com.metis.$(id -un)}"
  export METIS_JOBS="${METIS_JOBS-daily-digest inbox-processor}"
  export METIS_LOG_DIR="${METIS_LOG_DIR:-$HOME/Library/Logs/metis}"
  # Login di Claude con un token di lunga durata (claude setup-token, server senza schermo): il file indicato da
  # METIS_CLAUDE_TOKEN_FILE (600) diventa CLAUDE_CODE_OAUTH_TOKEN per i giri, il doctor e i moduli. Solo se manca il login
  # completo (claude auth login, ~/.claude/.credentials.json): il token scavalcherebbe quel login, che dà anche Remote
  # Control e i connettori di claude.ai (il token no, verificato il 10/11/2026).
  if [ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ] && [ -n "${METIS_CLAUDE_TOKEN_FILE:-}" ] && [ -r "$METIS_CLAUDE_TOKEN_FILE" ] \
     && [ ! -s "$HOME/.claude/.credentials.json" ]; then
    CLAUDE_CODE_OAUTH_TOKEN="$(tr -d '[:space:]' < "$METIS_CLAUDE_TOKEN_FILE")"; export CLAUDE_CODE_OAUTH_TOKEN
  fi
  return 0
}

# Percorso assoluto di un ruolo: metis_ruolo INBOX → /…/vault/0 - Inbox. Vuoto se il ruolo non è assegnato.
metis_ruolo() {
  local v="METIS_RUOLO_$1"
  [ -n "${!v:-}" ] && printf '%s/%s\n' "$METIS_VAULT" "${!v}"
}

# Vero se il percorso dato sta dentro il vault configurato.
metis_dentro_vault() {
  local p="${1%/}"
  [ -n "$p" ] || return 1
  p="$(cd "$p" 2>/dev/null && pwd -P)" || return 1
  local v; v="$(cd "$METIS_VAULT" 2>/dev/null && pwd -P)" || return 1
  case "$p/" in "$v"/*) return 0 ;; esac
  return 1
}

# Corpo di un file markdown senza il frontmatter.
metis_senza_frontmatter() {
  awk 'NR==1 && $0=="---"{fm=1; next} fm && $0=="---"{fm=0; next} !fm' "$1"
}

# Sezione di _Claude.md iniettata all'avvio: da «## Stato attuale» alla fine del file.
metis_stato_attuale() {
  awk '/^## Stato attuale/{p=1} p' "$METIS_CL/_Claude.md" 2>/dev/null
}

# Tetti dalla tabella «Tetti del contesto» di _Claude.md: una riga «etichetta<TAB>tetto» per voce.
# Si legge solo quella sezione, perché la tabella precedente del file ha etichette simili.
metis_tetti() {
  awk -F'|' '
    /^## /{ s = ($0 ~ /^## Tetti del contesto/) }
    s && NF >= 4 {
      e=$2; t=$3; gsub(/^[ \t]+|[ \t]+$/, "", e); gsub(/[ \t.]/, "", t)
      if (t ~ /^[0-9]+$/) print e "\t" t
    }' "$METIS_CL/_Claude.md" 2>/dev/null
}

# Caratteri misurati per un'etichetta della tabella dei tetti. Vuoto se l'etichetta non è riconosciuta.
metis_misura() {
  local e="$1" f=""
  case "$e" in
    *"Stato attuale"*) metis_stato_attuale | wc -m | tr -d ' '; return ;;
    *hook*) echo '{}' | CLAUDE_PROJECT_DIR="$METIS_VAULT" bash "$METIS_ROOT/hooks/session-orient.sh" 2>/dev/null | wc -m | tr -d ' '; return ;;
    *profilo-nucleo.md*) f="$METIS_CL/profilo-nucleo.md" ;;
    *regole-di-metodo-strumenti.md*) f="$METIS_CL/regole-di-metodo-strumenti.md" ;;
    *regole-di-metodo.md*) f="$METIS_CL/regole-di-metodo.md" ;;
    *MEMORY.md*) f="$METIS_MEMORY_DIR/MEMORY.md" ;;
    *CLAUDE.md*)   # tutto ciò che Claude Code carica: CLAUDE.md più CLAUDE.local.md, se c'è
      cat "$METIS_VAULT/CLAUDE.md" "$METIS_VAULT/CLAUDE.local.md" 2>/dev/null | wc -m | tr -d ' '; return ;;
  esac
  [ -n "$f" ] && [ -f "$f" ] && wc -m < "$f" | tr -d ' '
}

# Sezioni del profilo che l'avvio dell'onboarding deve compilare: i commenti «<!-- AVVIO» rimasti (decisione del 24/10/2026).
# Le altre sezioni vuote («<!-- COMPILARE», «{{COMPILARE») si compilano nell'uso e non accendono avvisi.
metis_avvio_residui() {
  cat "$METIS_CL/profilo-nucleo.md" "$METIS_CL/profilo-completo.md" 2>/dev/null | grep -oE '<!-- AVVIO' | wc -l | tr -d ' '
}
# Regole del profilo di partenza ancora marcate «[di partenza]»: attive, da rivedere in un solo elenco al primo mese.
metis_regole_di_partenza() {
  cat "$METIS_CL/profilo-nucleo.md" "$METIS_CL/profilo-completo.md" 2>/dev/null | grep -oE '\[di partenza\]' | wc -l | tr -d ' '
}

# Guardia su Obsidian: il binario `obsidian` è l'app, e ad app chiusa la invocazione la avvia e non ritorna.
# Si chiama prima di ogni comando `obsidian`; se torna 1 si scrive sui file e si dichiara che i wikilink non sono aggiornati.
metis_obsidian_aperto() {
  pgrep -f "Obsidian.app/Contents/MacOS/[Oo]bsidian" >/dev/null 2>&1
}

# Date: macOS (date -v) con ripiego GNU.
metis_data_rel() {  # metis_data_rel -1d  → YYYY-MM-DD
  date -v"$1" '+%Y-%m-%d' 2>/dev/null || date -d "${1/d/ day}" '+%Y-%m-%d'
}
metis_mese_prec() { date -v-1m '+%Y-%m' 2>/dev/null || date -d '1 month ago' '+%Y-%m'; }
metis_epoch() { date -j -f "%Y-%m-%d" "$1" +%s 2>/dev/null || date -d "$1" +%s 2>/dev/null || echo 0; }

# Sistema: Darwin (Mac) o Linux. METIS_SISTEMA lo forza, per le prove.
metis_sistema() { printf '%s' "${METIS_SISTEMA:-$(uname -s)}"; }
# Data di modifica (secondi), permessi (es. 600) e dimensione di un file, con la sintassi giusta per ogni sistema:
# su Linux «stat -f» legge il file system, non il file, e stampa altro senza errore.
metis_mtime() { if [ "$(uname -s)" = Darwin ]; then stat -f %m "$1" 2>/dev/null; else stat -c %Y "$1" 2>/dev/null; fi; }
metis_permessi() { if [ "$(uname -s)" = Darwin ]; then stat -f %Lp "$1" 2>/dev/null; else stat -c %a "$1" 2>/dev/null; fi; }
metis_dimensione() { if [ "$(uname -s)" = Darwin ]; then stat -f %z "$1" 2>/dev/null; else stat -c %s "$1" 2>/dev/null; fi; }
metis_giorno_file() {  # metis_giorno_file <file> → YYYY-MM-DD della modifica
  local s; s=$(metis_mtime "$1") || return 1; [ -n "$s" ] || return 1
  date -r "$s" '+%Y-%m-%d' 2>/dev/null || date -d "@$s" '+%Y-%m-%d'
}

# Righe d'impegno aperte: le caselle «- [ ]» delle sole sezioni «## Impegni» degli stati dati (0.7.1). Prima si contava
# ogni casella del file, e le voci rimandate dell'onboarding («Da completare nell'uso») risultavano impegni senza palla.
# La sezione finisce al titolo successivo di primo o secondo livello; i sottotitoli («### …») ne fanno parte.
metis_impegni_aperti() {
  awk 'FNR == 1 { s = 0 } /^# |^## /{ s = ($0 ~ /^## Impegni/) } s && /^- \[ \]/' "$@" 2>/dev/null
}

# Vero se il log di sessione del giorno racconta almeno una sessione: qualcosa di scritto fuori dai resoconti dei giri
# automatici («## HH:MM — giro automatico …», che metis-agent.sh aggiunge ogni giorno). Prima di 0.7.1 bastava che il
# file esistesse, e i giri lo creavano tutti i giorni: una sessione chiusa senza «chiudi sessione» non si vedeva più.
# Mese già compattato (0.7.2): il log del giorno non c'è più, ma c'è sessioni/archivio/YYYY-MM.md. Lì il giorno è coperto
# se un titolo che porta la data ha sotto qualcosa che non è un giro automatico; il formato dell'archivio non è fisso,
# quindi vale un titolo di qualunque livello, fino al titolo successivo dello stesso livello o di uno più alto.
metis_log_coperto() {  # metis_log_coperto YYYY-MM-DD
  local f="$METIS_CL/sessioni/$1.md" a="$METIS_CL/sessioni/archivio/${1:0:7}.md"
  if [ -f "$f" ]; then
    awk 'NR == 1 && $0 == "---" { fm = 1; next }
         fm { if ($0 == "---") fm = 0; next }
         /^#/ { giro = ($0 ~ /^## .*giro automatico/); next }
         !giro && $0 ~ /[^[:space:]]/ && $0 !~ /^<!--.*-->$/ { n++ }
         END { exit (n > 0 ? 0 : 1) }' "$f"
    return
  fi
  [ -f "$a" ] || return 1
  awk -v g="$1" '/^#+ / { l = length($1)
                          if (dentro && l <= liv) dentro = 0
                          if (!dentro && index($0, g)) { dentro = 1; liv = l; giro = ($0 ~ /giro automatico/); next }
                          if (dentro) giro = ($0 ~ /giro automatico/)
                          next }
                 dentro && !giro && $0 ~ /[^[:space:]]/ && $0 !~ /^<!--.*-->$/ { n++ }
                 END { exit (n > 0 ? 0 : 1) }' "$a"
}
