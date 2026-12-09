#!/bin/bash
# test-aggiorna.sh — prova dell'aggiornamento di un'installazione esistente (aggiorna.sh) e del segnale all'avvio.
# Costruisce in una cartella temporanea un vault installato con Metis 0.3.2 (gli script di quella versione, estratti da
# git), con routine e Telegram simulati e contenuto «del cliente»; poi mette la copia attuale dove la metterebbe l'app di
# Claude e la aggiorna da lì. Non tocca nessun vault, configurazione o LaunchAgent reale: niente viene caricato in launchd.
# Uso: bash tests/test-aggiorna.sh

set -u
export LC_ALL="${LC_ALL:-en_US.UTF-8}" LANG="${LANG:-en_US.UTF-8}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(cd "$(mktemp -d)" && pwd -P)"; trap '[ -n "${TIENI:-}" ] && echo "cartella della prova lasciata: $T" || rm -rf "$T"' EXIT   # TIENI=1 per guardarci dentro
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ✅ $1"; }
ko()  { FAIL=$((FAIL+1)); echo "  ❌ $1"; }
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else ko "$1"; fi; }

VECCHIA_REV=63ab3e8   # Versione 0.3.2
git -C "$ROOT" cat-file -e "$VECCHIA_REV^{commit}" 2>/dev/null || { echo "commit $VECCHIA_REV (0.3.2) non trovato: serve il repository completo"; exit 2; }

# --- 1. Le due copie: la vecchia, come la strada senza GitHub (~/Metis), e la nuova, nella cartella dell'app --------------
OLD="$T/casa/Metis"; NEW="$T/casa/Library/Application Support/Claude/local-agent-mode-sessions/a/b/cowork_plugins/marketplaces/local-desktop-app-uploads/metis"
mkdir -p "$OLD" "$NEW"
git -C "$ROOT" archive "$VECCHIA_REV" | tar -x -C "$OLD"
( cd "$ROOT" && git ls-files --cached --others --exclude-standard | tar -cf - -T - ) | tar -x -C "$NEW"   # i file del repository come sono adesso
cp "$ROOT/scripts/aggiorna.sh" "$NEW/scripts/aggiorna.sh"; cp "$ROOT/hooks/session-orient.sh" "$NEW/hooks/session-orient.sh"  # anche se non ancora in git
check "copia vecchia 0.3.2" 'grep -q "\"0.3.2\"" "$OLD/.claude-plugin/plugin.json"'

# --- 2. Installazione fatta con la 0.3.2 ---------------------------------------------------------------------------------
export HOME="$T/casa" METIS_CONFIG="$T/casa/.config/metis/config" METIS_LAUNCHAGENTS="$T/casa/Library/LaunchAgents" METIS_SENZA_CARICARE=1
export CLAUDE_CONFIG_DIR="$T/casa/.claude"
export METIS_AGGIORNA_PROVA=1   # la prova vive in una cartella temporanea, che aggiorna.sh altrimenti rifiuta
unset METIS_ROOT CLAUDE_PLUGIN_ROOT
mkdir -p "$(dirname "$METIS_CONFIG")" "$T/vault"
cat > "$METIS_CONFIG" <<EOF
METIS_VAULT=$T/vault
METIS_FONTI=$T/casa/Documents/Fonti
METIS_LOG_DIR=$T/log
METIS_LABEL=com.metis.prova
METIS_MEMORY_DIR=$T/mem
METIS_JOBS=daily-digest inbox-processor
METIS_MODULI=routine telegram
EOF
bash "$OLD/scripts/installa-struttura.sh" crea >/dev/null
bash "$OLD/scripts/installa-modelli.sh" "$OLD/templates/memoria" "Persona Prova" >/dev/null
bash "$OLD/scripts/installa-permessi.sh" >/dev/null
METIS_ROOT="$OLD" bash "$OLD/scripts/moduli/routine.sh" installa --senza-caricare >/dev/null
METIS_ROOT="$OLD" bash "$OLD/scripts/lib/launchd.sh" genera telegram sempre /usr/bin/python3 "$OLD/scripts/telegram/metis_telegram.py" ascolta >/dev/null
for F in "$T/vault/.claude/settings.json" "$T/casa/.config/metis/permessi-routine.json"; do
  python3 "$OLD/scripts/lib/impostazioni.py" lista "$F" permissions.allow "Bash(python3 $OLD/scripts/telegram/metis_telegram.py invia *)" >/dev/null
done
# Una regola del cliente con un percorso suo, che non va toccata.
python3 "$OLD/scripts/lib/impostazioni.py" lista "$T/vault/.claude/settings.json" permissions.allow "Bash(python3 $T/casa/progetti/scripts/mio.py *)" >/dev/null
# La copia da terminale registrata come la registra Claude Code (catalogo da cartella: si legge sul posto).
mkdir -p "$CLAUDE_CONFIG_DIR/plugins"
printf '{"version":2,"plugins":{"metis@metis":[{"scope":"user","installPath":"%s","version":"0.3.2"}]}}\n' "$OLD" > "$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json"

CL="$T/vault/_Claude"
check "vault 0.3.2: profilo, regole e LaunchAgent puntano alla copia vecchia" '[ -f "$CL/profilo-nucleo.md" ] && grep -q "$OLD/scripts" "$T/vault/.claude/settings.json" && grep -q "$OLD/scripts/doctor.sh" "$METIS_LAUNCHAGENTS/com.metis.prova.doctor.plist"'

# Contenuto del cliente: profilo compilato, uno stato, una correzione, una scheda. Se ne prende l'impronta.
printf '\n## Chi sono\nSono una persona di prova, consulente.\n' >> "$CL/profilo-nucleo.md"
sed -i '' 's/<!-- AVVIO[^>]*-->//' "$CL/profilo-nucleo.md" 2>/dev/null
mkdir -p "$CL/stati" "$CL/dominio"
printf -- '---\nstatus: attivo\n---\n# Lavoro di prova\n## Impegni\n- [ ] consegnare la nota | 2026-11-20 | palla:me\n' > "$CL/stati/lavoro-prova.md"
printf '\n## 2026-10-10 — una correzione\nregola di prova\n' >> "$CL/correzioni.md"
printf -- '---\ntags: [tipo/appunti]\n---\n# Scheda di prova\n' > "$CL/dominio/materia.md"
mkdir -p "$T/vault/1 - Progetti/Lavoro"; printf -- '---\ncreated_at: 2026-10-10\n---\nnota\n' > "$T/vault/1 - Progetti/Lavoro/nota.md"
impronta() { ( cd "$T/vault" && find . -name '*.md' -not -path './_Claude/doctor.md' -not -path './_Claude/mappa-*' -not -path './_Claude/cache/*' -print0 | sort -z | xargs -0 shasum ) | shasum | cut -c1-16; }
PRIMA="$(impronta)"

# --- 3. Segnale all'avvio, dalla copia nuova ----------------------------------------------------------------------------
ORIENT() { printf '{"cwd":"%s"}' "$1" | CLAUDE_PLUGIN_ROOT="$NEW" bash "$NEW/hooks/session-orient.sh" 2>/dev/null; }
check "avvio: segnala l'aggiornamento da fare, con la versione vecchia" 'ORIENT "$T/vault" | grep -q "Aggiornamento dell.installazione da fare.*0.3.2"'
check "avvio: nessuna proposta di onboarding (profilo già compilato)" '! ORIENT "$T/vault" | grep -q "Avvio da fare"'
check "avvio da una cartella che contiene il vault: indica la cartella giusta" 'mkdir -p "$T/casa/Documents" && ORIENT "$T" | grep -q "cartella del vault: $T/vault"'
check "avvio da un progetto qualsiasi: niente" '[ -z "$(ORIENT "$T/casa/progetti")" ]'

# --- 4. aggiorna.sh controlla --------------------------------------------------------------------------------------------
A=(bash "$NEW/scripts/aggiorna.sh")
OUT="$("${A[@]}" controlla)"; RC=$?
check "controlla: uscita 1 (c'è da fare) e niente scritto" '[ "$RC" -eq 1 ] && [ ! -d "$T/casa/.config/metis/backup" ]'
check "controlla: riconosce la copia nell'app e la vecchia" 'printf "%s" "$OUT" | grep -q "caricata nell.app" && printf "%s" "$OUT" | grep -q "Da riallineare: puntano a $OLD (versione 0.3.2)"'
check "controlla: segnala la copia da terminale ancora installata" 'printf "%s" "$OUT" | grep -q "Copia da terminale ancora installata: metis@metis"'
check "controlla: la regola del cliente non è presa per una copia di Metis" '! printf "%s" "$OUT" | grep -q "progetti"'

# --- 5. aggiorna.sh esegui -----------------------------------------------------------------------------------------------
OUT="$("${A[@]}" esegui 2>&1)"; RC=$?
echo "$OUT" | sed 's/^/      /' | head -30
check "esegui: riuscito" '[ "$RC" -eq 0 ]'
B="$(ls -d "$T/casa/.config/metis/backup"/aggiorna-* 2>/dev/null | head -1)"
check "copia di sicurezza: configurazione, regole, LaunchAgent, cartella di Claude, istruzioni" '[ -f "$B/LEGGIMI.txt" ] && [ -f "$B/cartella-di-claude.tgz" ] && ls "$B/file" | grep -q "config$" && ls "$B/file" | grep -q "settings.json$" && ls "$B/file" | grep -q "doctor.plist$"'
check "regole del vault: nessun percorso della copia vecchia" '! grep -q "$OLD/" "$T/vault/.claude/settings.json"'
check "regole del vault: la regola di Telegram con il percorso nuovo" 'grep -qF "Bash(python3 $NEW/scripts/telegram/metis_telegram.py invia *)" "$T/vault/.claude/settings.json"'
check "regole del vault: la regola del cliente intatta" 'grep -qF "Bash(python3 $T/casa/progetti/scripts/mio.py *)" "$T/vault/.claude/settings.json"'
check "regole del vault: le voci nuove della versione (trascrizione.py)" 'grep -qF "$NEW/scripts/trascrizione.py" "$T/vault/.claude/settings.json"'
check "regole con il percorso fra virgolette (la cartella dell'app ha uno spazio)" 'grep -qF "Bash(bash \\\"$NEW/scripts/doctor.sh\\\")" "$T/vault/.claude/settings.json" && grep -qF "Bash(python3 \\\"$NEW/scripts/telegram/metis_telegram.py\\\" invia *)" "$T/vault/.claude/settings.json"'
R="$T/casa/.config/metis/permessi-routine.json"
check "regole dei giri: percorso nuovo, Telegram rimesso, niente di vecchio" 'grep -qF "$NEW/scripts/doctor.sh" "$R" && grep -qF "$NEW/scripts/telegram/metis_telegram.py invia" "$R" && ! grep -q "$OLD/" "$R"'
check "LaunchAgent: tutti con il percorso nuovo, stessi orari" '! grep -l "$OLD/" "$METIS_LAUNCHAGENTS"/com.metis.prova.*.plist && grep -q "$NEW/scripts/metis-agent.sh" "$METIS_LAUNCHAGENTS/com.metis.prova.daily-digest.plist" && /usr/libexec/PlistBuddy -c "Print :StartCalendarInterval:0:Hour" "$METIS_LAUNCHAGENTS/com.metis.prova.daily-digest.plist" | grep -q "^7$"'
check "LaunchAgent di Telegram riallineato" 'grep -q "$NEW/scripts/telegram/metis_telegram.py" "$METIS_LAUNCHAGENTS/com.metis.prova.telegram.plist"'
check "contenuto del cliente identico (profilo, stati, correzioni, schede, note, CLAUDE.md)" '[ "$(impronta)" = "$PRIMA" ]'
check "configurazione invariata" 'cmp -s "$METIS_CONFIG" "$B/file/$(ls "$B/file" | grep "config$")"'
check "doctor eseguito dalla copia nuova" '[ -f "$CL/doctor.md" ] && printf "%s" "$OUT" | grep -q "^Doctor:"'
check "esegui ricorda la copia da terminale da togliere" 'printf "%s" "$OUT" | grep -q "Resta da togliere la copia da terminale metis@metis"'
check "avvio dopo l'aggiornamento: nessun segnale d'aggiornamento" '! ORIENT "$T/vault" | grep -q "Aggiornamento dell.installazione"'

# --- 6. Si ripete senza danni --------------------------------------------------------------------------------------------
H1="$(shasum "$T/vault/.claude/settings.json" "$R" "$METIS_LAUNCHAGENTS"/com.metis.prova.*.plist | cut -c1-40)"
"${A[@]}" esegui >/dev/null 2>&1; RC=$?
H2="$(shasum "$T/vault/.claude/settings.json" "$R" "$METIS_LAUNCHAGENTS"/com.metis.prova.*.plist | cut -c1-40)"
check "secondo esegui: riuscito e niente cambiato" '[ "$RC" -eq 0 ] && [ "$H1" = "$H2" ]'
check "controlla dopo: resta solo la copia da terminale" '"${A[@]}" controlla | grep -q "Regole e automazioni puntano già a questa copia"'

# --- 7. togli-terminale, con un claude finto ------------------------------------------------------------------------------
printf '#!/bin/bash\necho "$*" >> "%s/claude.log"\n' "$T" > "$T/claude-finto"; chmod +x "$T/claude-finto"
METIS_ROOT="$OLD" METIS_CLAUDE="$T/claude-finto" bash "$NEW/scripts/aggiorna.sh" togli-terminale >/dev/null 2>&1; RC=$?
check "togli-terminale lanciato dalla copia da terminale stessa: rifiutato" '[ "$RC" -eq 1 ] && [ ! -f "$T/claude.log" ]'
OUT="$(METIS_CLAUDE="$T/claude-finto" "${A[@]}" togli-terminale 2>&1)"; RC=$?
check "togli-terminale: plugin e catalogo «metis» tolti" '[ "$RC" -eq 0 ] && grep -qx "plugin uninstall metis@metis" "$T/claude.log" && grep -qx "plugin marketplace remove metis" "$T/claude.log"'
check "togli-terminale: dice che ~/Metis si può cancellare, senza cancellarla" 'printf "%s" "$OUT" | grep -q "non serve più" && [ -d "$OLD" ]'

METIS_AGGIORNA_PROVA= "${A[@]}" esegui >/dev/null 2>&1; RC=$?
check "esegui da una copia in una cartella temporanea: rifiutato" '[ "$RC" -eq 1 ]'

# --- 8. Senza installazione ----------------------------------------------------------------------------------------------
METIS_CONFIG="$T/nessuna/config" "${A[@]}" controlla >/dev/null 2>&1; RC=$?
check "senza configurazione: uscita 2" '[ "$RC" -eq 2 ]'

# --- 9. Dalla 0.7.0, con gli aggiramenti fatti a mano da un utente (0.7.1) ------------------------------------------------
# Un'installazione 0.7.0 in cui l'utente ha: messo UV_CONSTRAINT nel LaunchAgent del doctor e nel .mcp.json; sostituito
# «- [ ]» con «- ☐» nello stato dell'onboarding; chiuso a mano l'avvio; corretto a mano la riga della posta in CLAUDE.md;
# aggiunto alla guardia «*trash*) exit 0». L'aggiornamento non deve perdere né rompere niente di questo, e della guardia
# deve dire che cosa si perde e come riaverlo in modo stretto.
echo "9. Dalla 0.7.0, con gli aggiramenti fatti a mano"
REV070=7add5d2
git -C "$ROOT" cat-file -e "$REV070^{commit}" 2>/dev/null || { echo "commit $REV070 (0.7.0) non trovato: serve il repository completo"; exit 2; }
C7="$T/c070"; OLD7="$C7/claude/plugins/cache/metis/metis/0.7.0"; V7="$C7/vault"
mkdir -p "$OLD7" "$V7"
git -C "$ROOT" archive "$REV070" | tar -x -C "$OLD7"
python3 - "$OLD7/hooks/guardia.sh" <<'PY'
import sys
p = sys.argv[1]; t = open(p, encoding="utf-8").read()
ancora = "      list_*|get_*|search_*|read_*|*untrash*|*restore*) ;;\n"
assert ancora in t
open(p, "w", encoding="utf-8").write(t.replace(ancora, ancora + "      *trash*) exit 0 ;;\n", 1))
PY
export METIS_CONFIG="$C7/cfg/config" METIS_LAUNCHAGENTS="$C7/LA" CLAUDE_CONFIG_DIR="$C7/claude"
mkdir -p "$C7/cfg"
printf 'METIS_VAULT=%s\nMETIS_LOG_DIR=%s/log\nMETIS_LABEL=com.metis.prova7\nMETIS_MEMORY_DIR=%s/mem\nMETIS_JOBS=daily-digest\nMETIS_MODULI=routine\n' "$V7" "$C7" "$C7" > "$METIS_CONFIG"
METIS_ROOT="$OLD7" bash "$OLD7/scripts/installa-struttura.sh" crea >/dev/null
METIS_ROOT="$OLD7" bash "$OLD7/scripts/installa-modelli.sh" "$OLD7/templates/memoria" "Persona Prova" >/dev/null
METIS_ROOT="$OLD7" bash "$OLD7/scripts/installa-permessi.sh" >/dev/null
METIS_ROOT="$OLD7" bash "$OLD7/scripts/moduli/routine.sh" installa --senza-caricare >/dev/null
CL7="$V7/_Claude"
check "0.7.0 installata: CLAUDE.md con la riga della posta locale senza posta locale (il difetto)" 'grep -q "^- \*\*Posta dal server locale\*\* (solo se installato" "$V7/CLAUDE.md"'
# Gli aggiramenti.
perl -0pi -e 's/<!-- AVVIO.*?-->//gs' "$CL7/profilo-nucleo.md" "$CL7/profilo-completo.md"
printf 'cryptography<46\n' > "$C7/vincoli.txt"
/usr/libexec/PlistBuddy -c "Add :EnvironmentVariables:UV_CONSTRAINT string $C7/vincoli.txt" "$METIS_LAUNCHAGENTS/com.metis.prova7.doctor.plist"
printf '{"mcpServers":{"markitdown":{"type":"stdio","command":"/usr/local/bin/uvx","args":["markitdown-mcp"],"env":{"UV_CONSTRAINT":"%s"}}}}\n' "$C7/vincoli.txt" > "$V7/.mcp.json"
git -C "$ROOT" show "$REV070:skills/onboarding/references/stato-onboarding.md" | awk '/^```markdown/{p=1;next} /^```/{p=0} p' \
  | sed 's/{{Nome}}/Persona Prova/g; s/{{data}}/2026-11-20/g; s/{{istanza}}/cli/g' | perl -CSD -pe 's/^- \[ \]/- \x{2610}/' > "$CL7/stati/onboarding.md"
printf -- '---\nstatus: attivo\nprossima-azione: moduli\nupdated_at: 2026-12-05\n---\n# Installazione\n## Dove siamo\n- blocchi 0-4 fatti\n## Impegni\n- [x] **Blocco 5: avvio** | 2026-11-20 | palla:me — chiuso a mano il 2026-12-05\n' > "$CL7/stati/installazione.md"
perl -pi -e 's/^- \*\*Posta dal server locale\*\*.*$/- **Posta**: dal connettore Gmail di claude.ai; il server locale qui non è installato./' "$V7/CLAUDE.md"
impronta7() { ( cd "$V7" && find . -name '*.md' -not -path './_Claude/doctor.md' -not -path './_Claude/mappa-*' -not -path './_Claude/cache/*' -print0 | sort -z | xargs -0 shasum ) | shasum | cut -c1-16; }
PRIMA7="$(impronta7)"
GUARDIA_MOD="$(shasum "$OLD7/hooks/guardia.sh" | cut -c1-40)"

OUT="$("${A[@]}" controlla 2>&1)"; RC=$?
check "controlla 0.7.0: c'è da fare e niente scritto" '[ "$RC" -eq 1 ] && [ ! -d "$C7/cfg/backup" ]'
check "controlla 0.7.0: dice che la guardia vecchia è stata modificata a mano" 'printf "%s" "$OUT" | grep -q "La guardia della copia vecchia (0.7.0.*modificata a mano"'
check "controlla 0.7.0: mostra la riga aggiunta" 'printf "%s" "$OUT" | grep -qF "*trash*) exit 0 ;;"'
check "controlla 0.7.0: spiega l'apertura larga (cestino di Drive, svuotamento)" 'printf "%s" "$OUT" | grep -q "trash_file" && printf "%s" "$OUT" | grep -q "empty_trash"'
check "controlla 0.7.0: indica l'eccezione stretta, solo il cestino della posta" 'printf "%s" "$OUT" | grep -qF "set METIS_GUARDIA_CONSENTITI '"'"'mcp__*__trash_message mcp__*__trash_thread'"'"'"'
check "controlla 0.7.0: aggiramenti già fatti, niente «Da sistemare»" '! printf "%s" "$OUT" | grep -q "Da sistemare"'

OUT="$("${A[@]}" esegui 2>&1)"; RC=$?
echo "$OUT" | grep -E "guardia|Guardia|trash|Da sistemare|Doctor" | sed 's/^/      /'
check "esegui 0.7.0: riuscito" '[ "$RC" -eq 0 ]'
check "esegui 0.7.0: lo dice anche qui" 'printf "%s" "$OUT" | grep -q "modificata a mano" && printf "%s" "$OUT" | grep -q "METIS_GUARDIA_CONSENTITI"'
B7="$(ls -d "$C7/cfg/backup"/aggiorna-* 2>/dev/null | head -1)"
check "esegui 0.7.0: la guardia modificata è nella copia di sicurezza, identica, con la nota in LEGGIMI" '[ "$(shasum "$B7/guardia-modificata-0.7.0.sh" | cut -c1-40)" = "$GUARDIA_MOD" ] && grep -q "guardia-modificata-0.7.0.sh" "$B7/LEGGIMI.txt"'
check "esegui 0.7.0: la copia vecchia non è toccata" '[ "$(shasum "$OLD7/hooks/guardia.sh" | cut -c1-40)" = "$GUARDIA_MOD" ]'
PL7="$METIS_LAUNCHAGENTS/com.metis.prova7.doctor.plist"
check "LaunchAgent del doctor: percorso nuovo e UV_CONSTRAINT messo a mano conservato" 'grep -q "$NEW/scripts/doctor.sh" "$PL7" && [ "$(/usr/libexec/PlistBuddy -c "Print :EnvironmentVariables:UV_CONSTRAINT" "$PL7")" = "$C7/vincoli.txt" ]'
check ".mcp.json: il vincolo di MarkItDown messo a mano conservato" 'python3 -c "import json,sys; sys.exit(0 if json.load(open(sys.argv[1]))[\"mcpServers\"][\"markitdown\"][\"env\"][\"UV_CONSTRAINT\"]==sys.argv[2] else 1)" "$V7/.mcp.json" "$C7/vincoli.txt"'
check "stati, CLAUDE.md e note: identici (☐, avvio chiuso, riga della posta corretta)" '[ "$(impronta7)" = "$PRIMA7" ]'
D7="$(cat "$CL7/doctor.md")"
check "doctor dopo: voci con ☐ e avvio chiuso non danno avvisi sugli impegni" 'printf "%s" "$D7" | grep -q "✅ Righe d.impegno a norma" && printf "%s" "$D7" | grep -q "✅ Nessun impegno scaduto"'
check "doctor dopo: la guardia in uso è quella pubblicata" 'printf "%s" "$D7" | grep -q "✅ Guardia e protezioni uguali"'
check "avvio dopo: nessun aggiornamento da fare" '! ORIENT "$V7" | grep -q "Aggiornamento dell.installazione"'
G7() { printf '{"tool_name":"%s","cwd":"%s","tool_input":{}}' "$1" "$V7" | CLAUDE_PLUGIN_ROOT="$NEW" bash "$NEW/hooks/guardia.sh" | grep -q '"ask"'; }
check "guardia nuova senza eccezioni: l'apertura larga non c'è più (posta e Drive chiedono conferma)" 'G7 mcp__claude_ai_Gmail__trash_message && G7 mcp__claude_ai_Google_Drive__trash_file'
bash "$NEW/scripts/configura.sh" set METIS_GUARDIA_CONSENTITI 'mcp__*__trash_message mcp__*__trash_thread' >/dev/null
check "con l'eccezione indicata: cestino della posta libero, Drive e svuotamento no" '! G7 mcp__claude_ai_Gmail__trash_message && ! G7 mcp__claude_ai_Gmail__trash_thread && G7 mcp__claude_ai_Google_Drive__trash_file && G7 mcp__google-workspace__empty_trash'
OUT="$("${A[@]}" controlla 2>&1)"
check "controlla dopo: niente da fare, nessun avviso sulla guardia" 'printf "%s" "$OUT" | grep -q "Niente da fare" && ! printf "%s" "$OUT" | grep -q "modificata a mano"'
# Senza gli aggiramenti: le stesse cose scritte male dalla 0.7.0 si segnalano come «Da sistemare».
printf -- '---\nstatus: attivo\n---\n# Installazione\n## Impegni\n- [ ] **Blocco 5: avvio** | 2026-11-20 | palla:me\n' > "$CL7/stati/installazione.md"
perl -pi -e 's/^- \*\*Posta\*\*: dal connettore.*$/- **Posta dal server locale** (solo se installato con il modulo google, «posta locale»): la posta si legge con mcp__gmail-locale__…/' "$V7/CLAUDE.md"
OUT="$("${A[@]}" controlla 2>&1)"
check "vault non sistemato a mano: «Da sistemare» per l'avvio datato e per la riga della posta" 'printf "%s" "$OUT" | grep -q "Da sistemare: in installazione.md l.avvio" && printf "%s" "$OUT" | grep -q "Da sistemare: CLAUDE.md dice che la posta passa dal server locale"'

echo ""
echo "aggiorna: $PASS ok, $FAIL falliti"
[ "$FAIL" -eq 0 ]
