#!/usr/bin/env python3
"""trascrizione.py — rende leggibile la trascrizione di una sessione di Claude Code, per ricostruire il log di una
sessione chiusa senza «chiudi sessione». Stampa sullo schermo e non salva niente: la trascrizione resta dov'è,
in ~/.claude/projects/, fuori dal vault.

Uso: trascrizione.py <file .jsonl> [--giorno YYYY-MM-DD]
Stampa i messaggi dell'utente, i testi di Claude e i nomi degli strumenti usati, in ordine; con --giorno solo quelli
di quel giorno (ora locale). Gli avvisi di sistema si saltano. Token e chiavi escono oscurati (scripts/segreti.py).
Si leggono solo le righe dei messaggi (tipo «user» e «assistant»): le altre righe della trascrizione sono di servizio
(nome dell'agente, titolo, richieste all'API…) e prima di 0.7.2 alcune uscivano come testi di Claude. Con --giorno, una
riga senza data o con una data illeggibile si salta: non si sa di che giorno sia.
"""
import json, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from segreti import oscura   # token e chiavi non arrivano mai nel testo stampato (6/10/2026)
from datetime import datetime


def main(a):
    if not a:
        print(__doc__); return 2
    giorno = a[a.index("--giorno") + 1] if "--giorno" in a else None
    for riga in open(a[0], encoding="utf-8", errors="ignore"):
        try:
            o = json.loads(riga)
        except ValueError:
            continue
        if not isinstance(o, dict):
            continue
        tipo = o.get("type")
        if tipo not in ("user", "assistant"):
            continue
        if giorno:
            try:
                if datetime.fromisoformat(str(o.get("timestamp") or "").replace("Z", "+00:00")).astimezone().strftime("%Y-%m-%d") != giorno:
                    continue
            except ValueError:
                continue
        contenuto = (o.get("message") or {}).get("content", "")
        blocchi = contenuto if isinstance(contenuto, list) else [{"type": "text", "text": contenuto}]
        for b in blocchi:
            if not isinstance(b, dict):
                continue
            if b.get("type") == "text" and (b.get("text") or "").strip():
                t = b["text"].strip()
                if t.startswith("<system-reminder>"):
                    continue
                print(("Utente: " if tipo == "user" else "Claude: ") + oscura(t) + "\n")
            elif b.get("type") == "tool_use" and tipo == "assistant":
                print(f"  [strumento: {b.get('name')}]")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
