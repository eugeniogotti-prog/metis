#!/bin/bash
# markitdown.sh — modulo MarkItDown: Claude legge PDF, Word, Excel e PowerPoint delle cartelle dei lavori (o della cartella fonti) convertendoli in testo.
# Uso: markitdown.sh installa | controlla
#   installa   dichiara il server MCP «markitdown» nel .mcp.json del vault, lo abilita e ne consente lo strumento
#              nelle impostazioni del vault; aggiunge il modulo alla configurazione. Rilanciabile.
#   controlla  converte un documento Word di prova creato al momento e cerca il testo atteso.
# Requisito: uv (brew install uv). Al primo uso uvx scarica il pacchetto: serve la rete.
# Mac Intel (0.7.1): su un Mac Intel cryptography dalla 46 si compila dai sorgenti e la compilazione fallisce (segnalato
# da un utente il 5/12/2026, non riprodotto qui: niente Mac Intel per le prove), quindi il server parte con UV_CONSTRAINT, un file di vincoli (di default <cartella della configurazione>/uv-vincoli.txt, o
# METIS_UV_VINCOLI). «installa» lo scrive e lo dichiara su un Mac Intel; «controlla» usa lo stesso ambiente del server
# dichiarato nel .mcp.json del vault (prima di 0.7.1 non lo usava, e il doctor segnalava un guasto con il server sano).

set -uo pipefail
METIS_ROOT="${METIS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export METIS_ROOT
source "$METIS_ROOT/scripts/lib/config.sh"
metis_carica_config || { echo "markitdown: ${METIS_ERRORE}" >&2; exit 2; }
IMP="$METIS_ROOT/scripts/lib/impostazioni.py"
UVX=$(command -v uvx || ls /opt/homebrew/bin/uvx /usr/local/bin/uvx 2>/dev/null | head -1)
CFG_DIR="$(dirname "${METIS_CONFIG:-$HOME/.config/metis/config}")"
VINCOLI="${METIS_UV_VINCOLI:-$CFG_DIR/uv-vincoli.txt}"
mac_intel() { [ "$(metis_sistema)" = Darwin ] && [ "${METIS_ARCH:-$(uname -m)}" = x86_64 ]; }   # METIS_ARCH: per le prove
# Ambiente del server markitdown dichiarato nel .mcp.json del vault: righe CHIAVE=valore (con ~ e $HOME risolti).
ambiente_server() {
  python3 - "$METIS_VAULT/.mcp.json" <<'PY' 2>/dev/null
import json, os, sys
try: env = json.load(open(sys.argv[1]))["mcpServers"]["markitdown"].get("env") or {}
except Exception: env = {}
for k, v in env.items():
    if isinstance(v, str) and "\n" not in v: print(f"{k}={os.path.expanduser(os.path.expandvars(v))}")
PY
}

case "${1:-}" in
  installa)
    [ -n "$UVX" ] || { echo "markitdown: manca uv (brew install uv)"; exit 1; }
    # Percorso assoluto di uvx: i giri automatici lanciati da launchd non hanno Homebrew nel PATH.
    # Su un Mac Intel il file dei vincoli, se manca; l'ambiente già dichiarato (anche a mano) resta e si completa.
    if mac_intel && [ ! -f "$VINCOLI" ]; then
      mkdir -p "$(dirname "$VINCOLI")"
      printf '# Vincoli di uv per i server di %s su Mac Intel (markitdown.sh): su Intel cryptography dalla 46 non si installa.\ncryptography<46\n' "$METIS_PRODOTTO" > "$VINCOLI"
    fi
    ENVJ=$(python3 - "$METIS_VAULT/.mcp.json" "$VINCOLI" "$(mac_intel && echo 1)" <<'PY'
import json, os, sys
try: env = json.load(open(sys.argv[1]))["mcpServers"]["markitdown"].get("env") or {}
except Exception: env = {}
if sys.argv[3] == "1" and os.path.isfile(sys.argv[2]): env.setdefault("UV_CONSTRAINT", sys.argv[2])
print(json.dumps(env, ensure_ascii=False))
PY
)
    [ -n "$ENVJ" ] || ENVJ='{}'
    python3 "$IMP" mcp "$METIS_VAULT/.mcp.json" markitdown "{\"type\":\"stdio\",\"command\":\"$UVX\",\"args\":[\"markitdown-mcp\"],\"env\":$ENVJ}"
    python3 "$IMP" lista "$METIS_VAULT/.claude/settings.json" enabledMcpjsonServers markitdown
    python3 "$IMP" lista "$METIS_VAULT/.claude/settings.json" permissions.allow "mcp__markitdown__convert_to_markdown"
    bash "$METIS_ROOT/scripts/configura.sh" aggiungi METIS_MODULI markitdown
    echo "markitdown: installato; il server parte alla prossima sessione di Claude Code nel vault" ;;
  controlla)
    [ -n "$UVX" ] || { echo "❌ markitdown: manca uv"; exit 1; }
    T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
    # Documento Word minimo (un archivio zip con tre file XML), scritto qui: textutil c'è solo sul Mac.
    python3 - "$T/p.docx" <<'PY'
import sys, zipfile
W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
par = lambda s: f'<w:p><w:r><w:t xml:space="preserve">{s}</w:t></w:r></w:p>'
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>')
    z.writestr("_rels/.rels", '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>')
    z.writestr("word/document.xml", f'<?xml version="1.0" encoding="UTF-8"?><w:document xmlns:w="{W}"><w:body>{par("Documento di prova di Metis")}{par("Conversione con accenti: perché così.")}</w:body></w:document>')
PY
    # Lo stesso ambiente del server; se il .mcp.json non ha vincoli ma il file c'è, si usa il file.
    AMB=(); while IFS= read -r r; do [ -n "$r" ] && AMB+=("$r"); done < <(ambiente_server)
    printf '%s\n' ${AMB[@]+"${AMB[@]}"} | grep -q '^UV_CONSTRAINT=' || { [ -f "$VINCOLI" ] && AMB+=("UV_CONSTRAINT=$VINCOLI"); }
    COME=""; for r in ${AMB[@]+"${AMB[@]}"}; do case "$r" in UV_CONSTRAINT=*) COME=" (con i vincoli di ${r#UV_CONSTRAINT=})" ;; esac; done
    OUT=$(env ${AMB[@]+"${AMB[@]}"} "$UVX" --from 'markitdown[all]' markitdown "$T/p.docx" 2>"$T/err")
    if printf '%s' "$OUT" | grep -q "perché così"; then echo "✅ markitdown: conversione di un documento Word riuscita$COME"
    else
      echo "❌ markitdown: conversione non riuscita$COME: $(grep -v '^[[:space:]]*$' "$T/err" | tail -1 | cut -c1-160)"
      if mac_intel && [ -z "$COME" ]; then echo "   Mac Intel senza vincoli per uv: rilanciare «markitdown.sh installa», che li scrive"; fi
      exit 1
    fi
    grep -q '"markitdown"' "$METIS_VAULT/.mcp.json" 2>/dev/null && echo "✅ markitdown: server dichiarato nel vault" \
      || { echo "❌ markitdown: server non dichiarato in $METIS_VAULT/.mcp.json"; exit 1; } ;;
  *) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
