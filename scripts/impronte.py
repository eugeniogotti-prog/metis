#!/usr/bin/env python3
"""impronte.py — impronte dei file di protezione del plugin (guardia, cartella riservata, registro degli hook), per
accorgersi di una modifica fatta a mano (0.7.1). Un utente aveva aggiunto alla guardia una riga che lasciava passare ogni
strumento con «trash» nel nome, compresi il cestino di Drive e lo svuotamento del cestino: niente lo segnalava, e
l'aggiornamento l'avrebbe tolta in silenzio.

Le impronte stanno in hooks/impronte.txt, una riga «versione impronta-sha256 percorso» per ogni contenuto pubblicato di
ogni versione (anche più righe per la stessa versione, se il file è cambiato prima di alzare il numero).

Uso:
  impronte.py controlla [<radice>]   i file della copia <radice> (default: questa) contro le impronte della sua versione;
                                     stampa «modificato<TAB>percorso» per ognuno diverso.
                                     Uscita: 0 tutti uguali, 1 almeno uno modificato, 2 versione senza impronte o radice illeggibile
  impronte.py aggiunte <radice> <percorso>
                                     righe del file della copia <radice> che non ci sono nello stesso file di questa copia
                                     (righe vuote e commenti esclusi): per una copia vecchia, le righe aggiunte a mano
  impronte.py scrivi                 (chi pubblica) aggiunge le impronte dei file di questa copia per la sua versione
"""
import hashlib, json, os, sys

QUI = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TABELLA = os.path.join(QUI, "hooks", "impronte.txt")
FILE = ("hooks/guardia.sh", "hooks/riservata.py", "hooks/hooks.json")


def versione(radice):
    try:
        return json.load(open(os.path.join(radice, ".claude-plugin", "plugin.json"), encoding="utf-8")).get("version", "")
    except (OSError, ValueError):
        return ""


def impronta(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for blocco in iter(lambda: f.read(65536), b""):
            h.update(blocco)
    return h.hexdigest()


def tabella():
    t = {}
    if os.path.exists(TABELLA):
        for riga in open(TABELLA, encoding="utf-8"):
            parti = riga.split()
            if len(parti) == 3 and not riga.startswith("#"):
                t.setdefault((parti[0], parti[2]), set()).add(parti[1])
    return t


def controlla(radice):
    v, t = versione(radice), tabella()
    if not v or not any(k[0] == v for k in t):
        print(f"nessuna impronta per la versione {v or '?'}"); return 2
    diversi = 0
    for rel in FILE:
        note = t.get((v, rel))
        if not note:
            continue
        p = os.path.join(radice, rel)
        if not os.path.exists(p) or impronta(p) not in note:
            print(f"modificato\t{rel}"); diversi += 1
    return 1 if diversi else 0


def aggiunte(radice, rel):
    try:
        nostre = {r.strip() for r in open(os.path.join(QUI, rel), encoding="utf-8", errors="ignore")}
        loro = open(os.path.join(radice, rel), encoding="utf-8", errors="ignore").read().splitlines()
    except OSError:
        return 2
    for r in loro:
        s = r.strip()
        if s and not s.startswith("#") and s not in nostre:
            print(s)
    return 0


def scrivi():
    v = versione(QUI)
    righe = [r for r in open(TABELLA, encoding="utf-8")] if os.path.exists(TABELLA) else []
    nuove = [f"{v} {impronta(os.path.join(QUI, rel))} {rel}\n" for rel in FILE]
    for n in nuove:
        if n not in righe:
            righe.append(n)
    open(TABELLA, "w", encoding="utf-8").writelines(righe)
    print(f"impronte della versione {v} in {TABELLA}"); return 0


def main(a):
    if a[:1] == ["controlla"]:
        return controlla(os.path.abspath(a[1]) if len(a) > 1 else QUI)
    if a[:1] == ["aggiunte"] and len(a) == 3:
        return aggiunte(os.path.abspath(a[1]), a[2])
    if a[:1] == ["scrivi"]:
        return scrivi()
    print(__doc__); return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
