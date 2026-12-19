#!/usr/bin/env python3
"""metis_telegram.py — il bot Telegram del cliente: uscita, messaggi nell'Inbox, conversazione con Claude, voce.

Comandi:
  invia [testo]         manda un messaggio alla chat del cliente (testo da argomento o da stdin); solo a quella chat
  trova-chat            legge gli ultimi messaggi arrivati al bot e stampa le chat private da cui vengono
  configurato           esce con 0 se token e chat sono salvati, senza rete e senza mostrarli (lo usano i giri automatici)
  ascolta [--una-volta] ascolta il bot e smista ciò che arriva; --una-volta fa un solo giro (per le prove)

Che cosa fa l'ascoltatore con un messaggio della chat del cliente (gli altri si ignorano e si registrano nel log):
  - un file, una foto o un documento → salvato in <Inbox>/files, con una nota che lo descrive in <Inbox>/telegram;
  - un messaggio inoltrato, un messaggio fatto solo di un link, o un testo che comincia con «nota» → nota in <Inbox>/telegram;
  - un vocale → trascritto (modulo voce); se la trascrizione comincia con «nota» → nota in <Inbox>/voicenotes;
    altrimenti il testo trascritto entra nella conversazione;
  - ogni altro testo → conversazione: un giro `claude -p` nel vault, che riprende la conversazione precedente se è
    di meno di sei ore (con «/nuova» se ne comincia una nuova); la risposta torna nella stessa chat.
    Con METIS_CONVERSAZIONE=sessione (server con la sessione principale, scripts/sessione-principale.sh) il testo va
    invece alla sessione sempre accesa, che risponde da sé con «invia»: Telegram e app di Claude vedono la stessa
    conversazione. Se la sessione non c'è, si torna al giro `claude -p`.

Configurazione: ~/.config/metis/config (METIS_VAULT, ruoli, METIS_LOG_DIR) e i segreti in file con permessi 600:
  ~/.config/metis/telegram   TOKEN=… e CHAT_ID=…
  ~/.config/metis/groq       KEY=…   (solo con il modulo voce)
Indirizzi dei servizi sostituibili per le prove: METIS_TELEGRAM_API (default https://api.telegram.org),
METIS_GROQ_API (default https://api.groq.com). Comando di Claude: METIS_CLAUDE (default «claude»).
Solo libreria standard di Python.
"""
import datetime, json, os, re, shutil, subprocess, sys, tempfile, time, urllib.parse, urllib.request, uuid

CFG_DIR = os.path.dirname(os.environ.get("METIS_CONFIG", os.path.expanduser("~/.config/metis/config")))
API = os.environ.get("METIS_TELEGRAM_API", "https://api.telegram.org").rstrip("/")
GROQ = os.environ.get("METIS_GROQ_API", "https://api.groq.com").rstrip("/")
CLAUDE = os.environ.get("METIS_CLAUDE", "")   # vuoto: dalla configurazione (METIS_CLAUDE), altrimenti «claude»
ORE_CONVERSAZIONE = 6
# Frasi che Whisper produce su audio vuoto o rumore: un vocale che si riduce a una di queste non si usa.
FRASI_WHISPER = re.compile(r"^\W*(grazie( a tutti| per (la visione|l'ascolto|aver guardato))?|sottotitoli .*|thank you( for watching)?\.?|you)\W*$", re.I)
MAX_MSG = 3900


# --- configurazione ---------------------------------------------------------------------------------------------
def leggi_kv(percorso):
    d = {}
    if os.path.exists(percorso):
        for riga in open(percorso, encoding="utf-8"):
            riga = riga.strip()
            if riga and not riga.startswith("#") and "=" in riga:
                k, v = riga.split("=", 1)
                d[k.strip()] = v.strip().strip('"').strip("'")
    return d


def config():
    c = leggi_kv(os.environ.get("METIS_CONFIG", os.path.join(CFG_DIR, "config")))
    c = {k: os.path.expanduser(v) for k, v in c.items()}
    vault = c.get("METIS_VAULT", "").rstrip("/")
    ruolo = lambda r, d: os.path.join(vault, c.get("METIS_RUOLO_" + r, d))
    global CLAUDE
    if not CLAUDE:
        CLAUDE = c.get("METIS_CLAUDE") or "claude"
    tf = c.get("METIS_CLAUDE_TOKEN_FILE")   # login con un token di lunga durata (server): lo stesso di config.sh
    completo = os.path.getsize(os.path.expanduser("~/.claude/.credentials.json")) if os.path.exists(os.path.expanduser("~/.claude/.credentials.json")) else 0
    if tf and not completo and not os.environ.get("CLAUDE_CODE_OAUTH_TOKEN") and os.path.exists(tf):   # il login completo prevale
        os.environ["CLAUDE_CODE_OAUTH_TOKEN"] = "".join(open(protetto(tf), encoding="utf-8").read().split())
    return {
        "conversazione": c.get("METIS_CONVERSAZIONE", "giro"),
        "tmux": c.get("METIS_SESSIONE_TMUX", "metis-principale"),
        "vault": vault,
        "inbox": ruolo("INBOX", "0 - Inbox"),
        "log": os.path.join(c.get("METIS_LOG_DIR", os.path.expanduser("~/Library/Logs/metis")), "telegram.log"),
        "settings": os.path.join(CFG_DIR, "permessi-routine.json"),
        "stato": os.path.join(CFG_DIR, "telegram-stato.json"),
    }


def protetto(p):
    if os.path.exists(p) and (os.stat(p).st_mode & 0o077):
        raise SystemExit(f"{p}: permessi troppo larghi, servono 600 (chmod 600 {p})")
    return p


def segreti(nome):
    """Segreti del bot e della voce. Di default in ~/.config/metis/<nome>; la configurazione può indicare file
    esistenti da leggere a ogni uso, senza copiarli: METIS_TELEGRAM_TOKEN_FILE e METIS_TELEGRAM_CHAT_FILE (un valore
    per file), METIS_GROQ_FILE (righe CHIAVE=valore: si usa la prima chiave che contiene «GROQ»; oppure la sola chiave)."""
    c = {k: os.path.expanduser(v) for k, v in leggi_kv(os.environ.get("METIS_CONFIG", os.path.join(CFG_DIR, "config"))).items()}
    if nome == "telegram" and c.get("METIS_TELEGRAM_TOKEN_FILE"):
        leggi = lambda k: open(protetto(c[k]), encoding="utf-8").read().strip() if c.get(k) and os.path.exists(c[k]) else ""
        return {"TOKEN": leggi("METIS_TELEGRAM_TOKEN_FILE"), "CHAT_ID": leggi("METIS_TELEGRAM_CHAT_FILE")}
    if nome == "groq" and c.get("METIS_GROQ_FILE"):
        testo = open(protetto(c["METIS_GROQ_FILE"]), encoding="utf-8").read().strip()
        if "=" not in testo:   # file con la sola chiave (gsk_…), senza CHIAVE=
            return {"KEY": testo}
        kv = leggi_kv(c["METIS_GROQ_FILE"])
        return {"KEY": next((v for k, v in kv.items() if "GROQ" in k.upper() or k.upper() == "KEY"), "")}   # KEY=: il formato di voce.sh chiave
    return leggi_kv(protetto(os.path.join(CFG_DIR, nome)))


def log(cfg, testo):
    os.makedirs(os.path.dirname(cfg["log"]), exist_ok=True)
    with open(cfg["log"], "a", encoding="utf-8") as f:
        f.write(f"{datetime.datetime.now():%Y-%m-%d %H:%M:%S} {testo}\n")


# --- Bot API ----------------------------------------------------------------------------------------------------
def tg(token, metodo, params=None, timeout=35):
    dati = urllib.parse.urlencode(params or {}).encode()
    req = urllib.request.Request(f"{API}/bot{token}/{metodo}", data=dati)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        risposta = json.load(r)
    if not risposta.get("ok"):
        raise RuntimeError(f"{metodo}: {risposta.get('description')}")
    return risposta["result"]


def scarica(token, file_id, destinazione):
    info = tg(token, "getFile", {"file_id": file_id})
    with urllib.request.urlopen(f"{API}/file/bot{token}/{info['file_path']}", timeout=60) as r, open(destinazione, "wb") as f:
        shutil.copyfileobj(r, f)
    return destinazione


# Nomi che Claude Code legge come istruzioni se il file sta in una cartella del vault (revisione di sicurezza del
# 15/11/2026): un file inoltrato al bot con uno di questi nomi, o che comincia con un punto, si salva con «ricevuto - »
# davanti. Il nome viene dal mittente originale del messaggio inoltrato, non dal cliente.
NOMI_ISTRUZIONI = {"claude.md", "claude.local.md", "agents.md", "gemini.md", "kimi.md", ".mcp.json", "settings.json",
                   "settings.local.json"}


def nome_ricevuto(cartella, nome):
    """Il percorso dove salvare un file ricevuto: nome ripulito, mai un nome di istruzioni, mai sopra un file che c'è già."""
    nome = os.path.basename(nome.replace("\\", "/")).strip() or "file"
    if nome.lower() in NOMI_ISTRUZIONI or nome.startswith("."):
        nome = "ricevuto - " + nome.lstrip(".")
    base, est = os.path.splitext(nome)
    dest, n = os.path.join(cartella, nome), 2
    while os.path.exists(dest):
        dest = os.path.join(cartella, f"{base} ({n}){est}"); n += 1
    return dest


def invia(token, chat, testo):
    testo = testo.strip() or "(risposta vuota)"
    for i in range(0, len(testo), MAX_MSG):
        tg(token, "sendMessage", {"chat_id": chat, "text": testo[i:i + MAX_MSG]})


# --- note nell'Inbox --------------------------------------------------------------------------------------------
def nome_file(testo, quando, prefisso):
    parole = re.sub(r"[^\wàèéìòù ]", " ", testo.lower()).split()[:6]
    base = f"{quando:%Y-%m-%d %H%M} {prefisso} " + (" ".join(parole) or "messaggio")
    return base[:90].strip() + ".md"


def scrivi_nota(cartella, testo, quando, prefisso, fonte, extra=""):
    os.makedirs(cartella, exist_ok=True)
    p = os.path.join(cartella, nome_file(testo, quando, prefisso))
    n = 2
    while os.path.exists(p):
        p = p[:-3] + f" ({n}).md"; n += 1
    with open(p, "w", encoding="utf-8") as f:
        f.write(f"---\ncreated_at: {quando:%Y-%m-%d}\ntags:\n- contenuto/{fonte}\nup:\n- '[[{os.path.basename(cartella)}]]'\n"
                f"fonte: {fonte}\nricevuto: '{quando:%Y-%m-%d %H:%M}'\n---\n\n{testo.strip()}\n{extra}")
    return p


# --- voce -------------------------------------------------------------------------------------------------------
def trascrivi(cfg, percorso):
    chiave = segreti("groq").get("KEY")
    if not chiave:
        raise RuntimeError("chiave Groq mancante (~/.config/metis/groq): modulo voce non installato")
    audio = percorso
    ffmpeg = shutil.which("ffmpeg") or next((p for p in ("/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg") if os.path.exists(p)), None)
    if ffmpeg:  # 16 kHz mono: file piccoli e trascrizione più stabile; se la conversione fallisce si manda l'originale
        mp3 = percorso + ".mp3"
        if subprocess.run([ffmpeg, "-i", percorso, "-ar", "16000", "-ac", "1", "-y", mp3], capture_output=True, timeout=120).returncode == 0:
            audio = mp3
    confine = uuid.uuid4().hex
    corpo = b""
    for k, v in (("model", "whisper-large-v3"), ("language", "it"), ("response_format", "text")):
        corpo += f"--{confine}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n".encode()
    corpo += (f"--{confine}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"{os.path.basename(audio)}\"\r\n"
              f"Content-Type: application/octet-stream\r\n\r\n").encode() + open(audio, "rb").read() + f"\r\n--{confine}--\r\n".encode()
    req = urllib.request.Request(f"{GROQ}/openai/v1/audio/transcriptions", data=corpo,
                                 headers={"Authorization": f"Bearer {chiave}", "Content-Type": f"multipart/form-data; boundary={confine}",
                                          # con l'intestazione predefinita di urllib Groq risponde 403 (verificato il 29/9/2026)
                                          "User-Agent": "metis/0.1"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read().decode("utf-8").strip()


# --- conversazione ----------------------------------------------------------------------------------------------
def alla_sessione(cfg, testo, grezzo=False):
    """Consegna il testo alla sessione principale in tmux. Vero se consegnato (la risposta la manda la sessione).
    grezzo=True: il testo va così com'è, senza l'intestazione dei messaggi del bot (lo usa l'ingresso delle riunioni)."""
    t = cfg["tmux"]
    if cfg["conversazione"] != "sessione" or not shutil.which("tmux"):
        return False
    if subprocess.run(["tmux", "has-session", "-t", t], capture_output=True).returncode != 0:
        log(cfg, f"sessione {t} assente: conversazione con un giro claude -p"); return False
    msg = testo if grezzo else ("[Telegram] Messaggio del cliente dal telefono. Rispondigli in italiano, in testo semplice e breve, adatto al telefono, con:\n"
           "python3 " + os.path.abspath(__file__) + " invia <<'FINE'\n<risposta>\nFINE\n\n" + testo)
    buf = "metis-tg-" + uuid.uuid4().hex[:8]
    subprocess.run(["tmux", "load-buffer", "-b", buf, "-"], input=msg, text=True, check=True)
    subprocess.run(["tmux", "paste-buffer", "-d", "-b", buf, "-t", t], check=True)
    time.sleep(1); subprocess.run(["tmux", "send-keys", "-t", t, "Enter"])
    time.sleep(2)   # un testo lungo incollato resta «[Pasted text]» nel campo: serve un secondo Invio
    schermo = subprocess.run(["tmux", "capture-pane", "-p", "-t", t], capture_output=True, text=True).stdout
    if "Pasted text" in "\n".join(schermo.splitlines()[-8:]):
        subprocess.run(["tmux", "send-keys", "-t", t, "Enter"])
    log(cfg, f"conversazione consegnata alla sessione {t}")
    return True


def conversa(cfg, stato, testo):
    if alla_sessione(cfg, testo):
        return None
    ora = time.time()
    nuova = testo.strip().lower().startswith("/nuova") or ora - stato.get("ultimo", 0) > ORE_CONVERSAZIONE * 3600
    if testo.strip().lower().startswith("/nuova"):
        testo = testo.strip()[6:].strip() or "Cominciamo una conversazione nuova."
    # Lingua e comandi come nei giri automatici (0.7.1): alcune risposte arrivavano in inglese, e i comandi composti
    # («cd … && …», variabili) le regole li rifiutano.
    prompt = ("[Messaggio del cliente dal bot Telegram. Scrivi in italiano. Rispondi in testo semplice, breve, adatto al telefono. "
              "Se scrivi o modifichi file del vault, dillo in una riga. Comandi di shell semplici, uno per volta, senza "
              "variabili né catene con «;» o «&&»: quelli composti vengono rifiutati; per leggere e cercare file usa gli "
              "strumenti Read, Grep e Glob.]\n\n" + testo)
    cmd = [CLAUDE, "-p", "--output-format", "json", "--permission-mode", "acceptEdits"]
    if os.path.exists(cfg["settings"]):
        cmd += ["--settings", cfg["settings"]]
    if not nuova and stato.get("sessione"):
        cmd += ["--resume", stato["sessione"]]
    r = subprocess.run(cmd, input=prompt, capture_output=True, text=True, cwd=cfg["vault"], timeout=900)
    try:
        d = json.loads(r.stdout)
        risposta, sessione = d.get("result", ""), d.get("session_id")
    except (json.JSONDecodeError, ValueError):
        risposta, sessione = (r.stdout.strip() or r.stderr.strip() or "Errore: Claude non ha risposto."), None
    if sessione:
        stato["sessione"] = sessione
    stato["ultimo"] = ora
    if isinstance(locals().get("d"), dict):   # misure del giro, per conoscere latenza e costo della conversazione
        log(cfg, f"conversazione: {'nuova' if nuova else 'ripresa'}, {d.get('duration_ms', 0) / 1000:.1f} s, "
                 f"costo dichiarato {d.get('total_cost_usd', 0):.4f} USD, turni {d.get('num_turns', '?')}")
    return risposta


# --- rinnovo del login di Claude da Telegram (server) -----------------------------------------------------------
def accesso(cfg, stato, testo):
    """«/accesso»: avvia il login di Claude e manda il link; il messaggio dopo, se ha la forma di un codice, lo completa.
    None se il messaggio non riguarda il login. Il codice non si registra da nessuna parte."""
    s = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "server", "rinnovo-accesso.sh")
    t = testo.strip()
    if t.lower() in ("/accesso", "/login"):
        r = subprocess.run(["bash", s, "avvia"], capture_output=True, text=True, timeout=120)
        if r.returncode != 0:
            return r.stdout.strip() or "Il login non è partito."
        stato["accesso_atteso"] = time.time()
        log(cfg, "accesso: login avviato, link mandato")
        return ("Per rinnovare il login di Claude:\n1. apri questo link e autorizza con il tuo account Claude;\n"
                "2. la pagina ti mostra un codice: copialo e mandamelo qui, da solo.\n\n" + r.stdout.strip())
    if stato.get("accesso_atteso") and time.time() - stato["accesso_atteso"] < 900 and re.fullmatch(r"\S{20,}", t):
        stato.pop("accesso_atteso", None)
        r = subprocess.run(["bash", s, "codice"], input=t, capture_output=True, text=True, timeout=120)
        log(cfg, f"accesso: codice consegnato, esito {r.returncode}")
        return r.stdout.strip() or "Login non riuscito."
    return None


# --- smistamento ------------------------------------------------------------------------------------------------
def smista(cfg, token, chat, stato, msg):
    quando = datetime.datetime.fromtimestamp(msg.get("date", time.time()))
    testo = msg.get("text") or msg.get("caption") or ""
    inbox_tg = os.path.join(cfg["inbox"], "telegram")
    doc = msg.get("document") or (msg.get("photo") or [None])[-1] or msg.get("video") or msg.get("audio")
    if msg.get("voice"):
        # Un vocale di meno di due secondi è quasi sempre partito per sbaglio, e Whisper sul silenzio inventa frasi
        # («Grazie a tutti.», verificato il 29/9/2026): non si trascrive.
        if msg["voice"].get("duration", 0) < 2:
            return "Il vocale è troppo corto: se volevi dire qualcosa, ripetilo."
        tmp = tempfile.mkdtemp(prefix="metis-vocale-")
        try:
            trascritto = trascrivi(cfg, scarica(token, msg["voice"]["file_id"], os.path.join(tmp, "vocale.oga")))
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
        if not trascritto or FRASI_WHISPER.match(trascritto):
            return "Non ho capito il vocale: ripetilo, o scrivimi."
        if re.match(r"^\W*nota\b", trascritto, re.I):
            p = scrivi_nota(os.path.join(cfg["inbox"], "voicenotes"), trascritto, quando, "Vocale", "vocale")
            return f"Nota vocale salvata nell'Inbox: {os.path.basename(p)}"
        r = conversa(cfg, stato, trascritto)
        return f"Ho capito: «{trascritto}»" + (f"\n\n{r}" if r else "")
    if doc:
        nome = doc.get("file_name") or f"{quando:%Y-%m-%d %H%M%S} foto.jpg"
        os.makedirs(os.path.join(cfg["inbox"], "files"), exist_ok=True)
        dest = nome_ricevuto(os.path.join(cfg["inbox"], "files"), nome)
        scarica(token, doc["file_id"], dest)
        p = scrivi_nota(inbox_tg, testo or nome, quando, "File", "telegram", f"\nFile: `{dest}`\n")
        return f"File salvato nell'Inbox: {os.path.basename(dest)}"
    if not testo:
        return "Messaggio non riconosciuto: mando al vault testi, link, file e vocali."
    r = accesso(cfg, stato, testo)
    if r is not None:
        return r
    solo_link = re.fullmatch(r"\s*https?://\S+\s*", testo) is not None
    inoltrato = any(msg.get(k) for k in ("forward_origin", "forward_date", "forward_from", "forward_from_chat", "forward_sender_name"))
    if inoltrato or solo_link or re.match(r"^\W*nota\b", testo, re.I):
        testo_nota = re.sub(r"^\W*nota\W*", "", testo, flags=re.I) if not solo_link else testo
        p = scrivi_nota(inbox_tg, testo_nota, quando, "Telegram", "telegram")
        return f"Salvato nell'Inbox: {os.path.basename(p)}"
    return conversa(cfg, stato, testo)


def orologi():
    """(tempo da Mac acceso, avvio del Mac): il primo è CLOCK_UPTIME_RAW, che si ferma mentre il Mac dorme; il secondo,
    l'ora in cui il Mac si è acceso (orologio vero meno CLOCK_MONOTONIC, che sul Mac conta anche il sonno), dice se c'è
    stato un riavvio. (None, None) dove questi orologi non ci sono (Linux): lì vale la data del file di stato."""
    try:
        return time.clock_gettime(time.CLOCK_UPTIME_RAW), round(time.time() - time.clock_gettime(time.CLOCK_MONOTONIC))
    except (AttributeError, OSError):
        return None, None


def battito(cfg, stato, errore=False):
    """Scrive lo stato a ogni ciclo dell'ascoltatore, anche quando Telegram non risponde: la data del file è il battito
    che il doctor controlla. Accanto, il tempo da Mac acceso e l'avvio: il doctor conta i minuti di Mac acceso dall'ultimo
    battito, così un Mac rimasto chiuso tutta la notte non sembra un ascoltatore fermo. «errore_da» (orologio da Mac acceso,
    o vero su Linux) segna il primo di una serie di getUpdates falliti: il ciclo gira ma non riceve (rete assente, token
    revocato). Proposta di un utente sul Mac Intel (0.7.2), con l'avvio e l'errore aggiunti qui."""
    sveglio, avvio = orologi()
    if sveglio is None:
        stato.pop("sveglio", None); stato.pop("avvio", None)
    else:
        stato["sveglio"], stato["avvio"] = sveglio, avvio
    if errore:
        stato.setdefault("errore_da", sveglio if sveglio is not None else time.time())
    else:
        stato.pop("errore_da", None)
    with open(cfg["stato"] + ".tmp", "w") as f:
        json.dump(stato, f)
    os.replace(cfg["stato"] + ".tmp", cfg["stato"])


def ascolta(una_volta=False):
    cfg = config()
    s = segreti("telegram")
    token, chat = s.get("TOKEN"), s.get("CHAT_ID")
    if not token or not chat:
        raise SystemExit("token o chat mancanti in ~/.config/metis/telegram")
    stato = json.load(open(cfg["stato"])) if os.path.exists(cfg["stato"]) else {}
    stato.pop("errore_da", None)   # misurato con gli orologi dell'avvio precedente: si ricomincia
    log(cfg, "ascoltatore avviato")
    while True:
        try:
            aggiornamenti = tg(token, "getUpdates", {"offset": stato.get("offset", 0), "timeout": 0 if una_volta else 50}, timeout=65)
        except Exception as e:  # rete assente o Mac appena sveglio: si riprova
            log(cfg, f"getUpdates non riuscito: {e}")
            battito(cfg, stato, errore=True)   # il ciclo gira: il doctor distingue «fermo» da «senza risposta» (0.7.2)
            if una_volta: return 1
            time.sleep(15); continue
        for u in aggiornamenti:
            stato["offset"] = u["update_id"] + 1
            msg = u.get("message") or {}
            da = str((msg.get("chat") or {}).get("id", ""))
            if da != str(chat):
                log(cfg, f"ignorato un messaggio dalla chat {da}: non è la chat del cliente"); continue
            # forma del messaggio (solo i nomi dei campi, mai il contenuto): serve a capire uno smistamento sbagliato
            log(cfg, f"update {u['update_id']}: campi {','.join(sorted(k for k in msg if k not in ('chat', 'from', 'message_id', 'date')))}")
            try:
                tg(token, "sendChatAction", {"chat_id": chat, "action": "typing"})
                risposta = smista(cfg, token, chat, stato, msg)
            except Exception as e:
                risposta = f"Non ci sono riuscito: {e}"
                log(cfg, f"errore su update {u['update_id']}: {e}")
            if risposta:
                invia(token, chat, risposta)
            log(cfg, f"update {u['update_id']} gestito")
        battito(cfg, stato)
        if una_volta:
            return 0


def main(a):
    if not a:
        print(__doc__); return 2
    if a[0] == "invia":
        s = segreti("telegram")
        testo = " ".join(a[1:]) if len(a) > 1 else sys.stdin.read()
        invia(s["TOKEN"], s["CHAT_ID"], testo); return 0
    if a[0] == "configurato":   # token e chat salvati, senza chiamare Telegram: i giri decidono da qui se scrivere (0.7.1)
        try:
            s = segreti("telegram")
        except (SystemExit, OSError) as e:
            print(f"non configurato: {e}"); return 1
        if s.get("TOKEN") and s.get("CHAT_ID"):
            print("configurato: token e chat salvati"); return 0
        print("non configurato: " + ("manca la chat del cliente" if s.get("TOKEN") else "manca il token")); return 1
    if a[0] == "verifica":   # token valido e chat presente, senza mostrare nessuno dei due
        s = segreti("telegram")
        if not s.get("TOKEN"):
            print("token assente"); return 1
        try:
            me = tg(s["TOKEN"], "getMe", timeout=20)
        except Exception as e:
            print(f"token non valido: {e}"); return 1
        print(f"token valido (bot @{me.get('username')})")
        if not s.get("CHAT_ID"):
            print("chat del cliente non salvata"); return 2
        print("chat del cliente salvata"); return 0
    if a[0] == "trova-chat":   # trova-chat [codice]: con il codice, solo le chat che l'hanno mandato (abbinamento)
        s = segreti("telegram")
        codice = a[1].strip() if len(a) > 1 else ""
        viste = {}
        for u in tg(s["TOKEN"], "getUpdates", {"timeout": 0}):
            m = u.get("message") or {}
            c = m.get("chat") or {}
            if codice and codice not in (m.get("text") or ""):
                continue
            if c.get("type") == "private":
                viste[c["id"]] = c.get("first_name", "") + " " + c.get("last_name", "")
        for i, n in viste.items():
            print(f"{i}\t{n.strip()}")
        return 0 if viste else 1
    if a[0] == "prova-trascrizione":   # controllo del modulo voce: un secondo di silenzio generato al momento
        ffmpeg = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
        tmp = tempfile.mkdtemp(prefix="metis-voce-")
        try:
            f = os.path.join(tmp, "silenzio.wav")
            subprocess.run([ffmpeg, "-f", "lavfi", "-i", "anullsrc=r=16000:cl=mono", "-t", "1", "-y", f], capture_output=True, timeout=60, check=True)
            print("trascrizione riuscita: «" + trascrivi(config(), f) + "»")
            return 0
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
    if a[0] == "ascolta":
        return ascolta("--una-volta" in a)
    print(__doc__); return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
