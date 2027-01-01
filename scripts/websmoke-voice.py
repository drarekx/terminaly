#!/usr/bin/env python3
"""Voice dictation through `tly web`, against a throwaway state dir and stand-ins for OpenRouter, for the
server of the TinyASR model and for the `tly-asr` helper.
Usage: scripts/websmoke-voice.py <path to tly>"""
import base64, gzip, hashlib, http.server, json, os, shutil, socket, struct, subprocess, sys, tempfile, threading, time

tly = os.path.abspath(sys.argv[1])
state = tempfile.mkdtemp()
seen = []
parts = {"en-es-it-pt.tzf": b"the model" * 50000, "silero_vad.onnx": b"the detector"}
packed = {"/models/" + name + ".gz": gzip.compress(data) for name, data in parts.items()}
damaged, hold = True, threading.Event()

class OpenRouter(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def answer(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        if self.path in packed:
            if not damaged: hold.wait(10)
            body = packed[self.path][:-1] if damaged else packed[self.path]
            self.send_response(200); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
            return
        self.answer(200, {"data": [{"id": "b/two", "name": "Two"}, {"id": "a/one", "name": "One"}, {"id": "a/one:batch", "name": "One (batch)"}]}
                    if self.path == "/audio/transcriptions/models" else {})
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        seen.append((self.path, dict(self.headers), body))
        if self.headers["Authorization"] != "Bearer sk-or-good":
            return self.answer(401, {"error": {"message": "Invalid API key", "code": 401}})
        self.answer(200, {"text": " Run the\ntests\x1b[31m \r\n now. ", "usage": {"seconds": 2.5, "cost": 0.0004}})

fake = http.server.ThreadingHTTPServer(("127.0.0.1", 0), OpenRouter)
threading.Thread(target=fake.serve_forever, daemon=True).start()
env = dict(os.environ, TERMINALY_STATE_DIR=state, TERMINALY_OPENROUTER_URL=f"http://127.0.0.1:{fake.server_port}")
env.pop("TERMINALY_SESSION_ID", None)
# Says how much audio it got and with what; Italian fails and Portuguese never ends.
helper = f"{state}/fake-asr"
open(helper, "w").write("""#!/bin/sh
[ "$6" = it ] && { echo "no such model" >&2; exit 1; }
[ "$6" = pt ] && exec sleep 30
[ -s "$2" ] && [ -s "$4" ] || exit 1
printf '{"text":"heard %s\\\\n in %s","seconds":1.5}' "$(wc -c | tr -d ' ')" "$6"
""")
os.chmod(helper, 0o755)
env.update(TERMINALY_ASR=helper, TERMINALY_ASR_TIMEOUT="1.5", TERMINALY_TINYASR_URL=f"http://127.0.0.1:{fake.server_port}/models",
           TERMINALY_TINYASR_SHA256=",".join(hashlib.sha256(p).hexdigest() for p in packed.values()))
s0 = socket.socket(); s0.bind(("127.0.0.1", 0)); port = s0.getsockname()[1]; s0.close()
json.dump({"enabled": True, "port": port, "token": "smoke-token"}, open(f"{state}/web.json", "w"))
web = subprocess.Popen([tly, "web"], env=env, stderr=open(f"{state}/web.err", "w"))
fails = 0

def check(name, ok):
    global fails
    print(("ok   " if ok else "FAIL ") + name)
    fails += 0 if ok else 1

class WS:
    def __init__(self):
        self.c = socket.create_connection(("127.0.0.1", port), timeout=20)
        key = base64.b64encode(os.urandom(16)).decode()
        self.c.sendall(f"GET /ws HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n".encode())
        head = b""
        while b"\r\n\r\n" not in head: head += self.c.recv(1)
    def send(self, obj):
        payload = json.dumps(obj).encode(); n = len(payload)
        head = bytes([0x81]) + (bytes([0x80 | n]) if n < 126 else bytes([0x80 | 126]) + struct.pack(">H", n) if n < 65536 else bytes([0x80 | 127]) + struct.pack(">Q", n))
        self.c.sendall(head + bytes(4) + payload)  # a zero mask leaves the payload as it is
    def exact(self, n):
        out = b""
        while len(out) < n:
            chunk = self.c.recv(n - len(out))
            if not chunk: raise EOFError
            out += chunk
        return out
    def text(self, kind):
        """The next message of that type, and its raw text."""
        while True:
            b0, b1 = self.exact(2); n = b1 & 0x7f
            if n == 126: n = struct.unpack(">H", self.exact(2))[0]
            elif n == 127: n = struct.unpack(">Q", self.exact(8))[0]
            payload = self.exact(n)
            if b0 & 0x0f == 8: raise EOFError("closed by the bridge")
            if b0 & 0x0f == 1 and json.loads(payload).get("type") == kind: return json.loads(payload)

try:
    for _ in range(50):
        try: socket.create_connection(("127.0.0.1", port), timeout=1).close(); break
        except OSError: time.sleep(0.1)
    ws = WS()
    ws.send({"type": "auth", "token": "smoke-token"})
    first = ws.text("ready")["catalog"].get("voice", {})
    check("the catalog says there is no key yet", first.get("hasKey") is False and bool(first.get("model")))
    ws.send({"type": "voice"}); got = ws.text("voice")
    check("the models are listed by name, without the batch ones", [m["id"] for m in got.get("models", [])] == ["a/one", "b/two"])
    check("TinyASR is the engine until another is chosen", first.get("engine") == "local")
    ws.send({"type": "transcribe", "request": 1, "wav": "AAAA"}); got = ws.text("transcript")
    check("and it does not fall back to OpenRouter", got.get("noModel") is True and not seen)
    ws.send({"type": "transcribe", "request": 1, "engine": "openrouter", "wav": "AAAA"}); got = ws.text("transcript")
    check("without a key nothing is sent", got.get("noKey") is True and got.get("request") == 1 and not seen)

    ws.send({"type": "voiceSet", "key": " sk-or-good\n", "model": "b/two", "language": "es"}); got = ws.text("voice")
    path = f"{state}/voice.json"
    check("the settings are saved, readable only by their owner",
          got.get("saved") is True and os.stat(path).st_mode & 0o777 == 0o600
          and json.load(open(path)) == {"key": "sk-or-good", "model": "b/two", "language": "es"})
    check("a key saved without choosing an engine keeps using OpenRouter", got.get("engine") == "openrouter")
    ws.send({"type": "voiceSet", "model": "a/one", "language": "es"}); again = ws.text("voice")
    ws.send({"type": "catalog"}); cat = ws.text("catalog")
    check("the key stays when only the model changes, and never goes back to the page",
          again.get("hasKey") is True and json.load(open(path))["key"] == "sk-or-good"
          and "sk-or-good" not in json.dumps([got, again, cat]))

    big = base64.b64encode(b"RIFF" + bytes(180 * 32000)).decode()
    ws.send({"type": "transcribe", "request": 2, "wav": big}); got = ws.text("transcript")
    where, headers, body = seen[-1]
    check("three minutes of audio reach OpenRouter with the model and the language",
          where == "/audio/transcriptions" and body == {"model": "a/one", "language": "es", "input_audio": {"data": big, "format": "wav"}})
    check("the text comes back on one line, without control characters, with its cost",
          got.get("request") == 2 and got.get("text") == "Run the tests [31m now." and got.get("cost") == 0.0004 and got.get("seconds") == 2.5)

    ws.send({"type": "voiceSet", "key": "sk-or-bad"}); ws.text("voice")
    ws.send({"type": "transcribe", "request": 3, "wav": "AAAA"}); got = ws.text("transcript")
    check("a refused key says so", got.get("error") == "Invalid API key" and got.get("noKey") is True)
    ws.send({"type": "voiceSet", "key": ""})
    check("the key can be removed", ws.text("voice").get("hasKey") is False)

    # TinyASR, on this Mac.
    def until(*states):
        """Settings messages up to one where the model is in one of those states."""
        while True:
            m = ws.text("voice")
            if m.get("onMac", {}).get("state") in states: return m
    def local(request, wav="AAAA", **more):
        ws.send(dict({"type": "transcribe", "request": request, "engine": "local", "language": "es", "wav": wav}, **more))
        return ws.text("transcript")
    calls = len(seen)
    ws.send({"type": "voiceSet", "engine": "local", "localLanguage": "es"}); got = ws.text("voice")
    check("the engine is remembered", got.get("engine") == "local" and got.get("localLanguage") == "es" and json.load(open(path))["engine"] == "local")
    ws.send({"type": "voiceSet", "engine": "other", "localLanguage": "ca"}); got = ws.text("voice")
    check("an unknown engine or language changes nothing", got.get("engine") == "local" and got.get("localLanguage") == "es")
    got = local(4)
    check("without the model it says so", got.get("noModel") is True and got.get("request") == 4)
    models = lambda: [f for _, _, files in os.walk(f"{state}/models") for f in files]
    ws.send({"type": "voiceDownload"}); got = until("failed")
    check("a damaged model is refused and leaves nothing behind", "damaged" in got["onMac"].get("error", "") and models() == [])
    damaged = False
    ws.send({"type": "voiceDownload"}); until("downloading")
    ws.send({"type": "transcribe", "request": 5, "engine": "local", "language": "es", "wav": big})
    time.sleep(0.3); hold.set()
    until("ready"); got = ws.text("transcript")
    check("what was said during the download waits for it, and arrives whole, on one line",
          got.get("request") == 5 and got.get("text") == f"heard {4 + 180 * 32000} in es" and got.get("seconds") == 1.5 and "cost" not in got)
    check("only the two unpacked files stay", sorted(models()) == sorted(parts))
    check("a failure of the helper is told", local(6, language="it").get("error") == "no such model")
    started = time.time(); got = local(7, language="pt")
    check("a helper that hangs is stopped", "too long" in got.get("error", "") and time.time() - started < 6)
    check("a language it does not know is refused", bool(local(8, language="ca").get("error")))
    check("none of it reached OpenRouter", len(seen) == calls)
    ws.send({"type": "transcribe", "request": 9, "engine": "openrouter", "wav": "AAAA"}); got = ws.text("transcript")
    check("OpenRouter without a key does not fall back to the Mac", got.get("noKey") is True and "text" not in got)
    log = open(f"{state}/web.err").read()
    check("neither the key nor the words are in the log", "sk-or" not in log and "Run the" not in log and "heard" not in log and "transcribed with TinyASR" in log and "transcribed with a/one" in log)
    late = WS()
    try:
        late.send({"type": "auth", "token": "x" * (5 * 1024 * 1024)}); late.text("ready"); refused = False
    except (EOFError, OSError): refused = True
    check("a page that has not logged in cannot send that much", refused)
except Exception as e:
    check(f"no exception ({type(e).__name__}: {e})", False)
finally:
    web.terminate(); web.wait(timeout=5)
    subprocess.run([tly, "shutdown"], env=env, capture_output=True)
    if fails: print(open(f"{state}/web.err").read()[-2000:])
    shutil.rmtree(state, ignore_errors=True)
print("WEB VOICE SMOKE PASS" if not fails else f"WEB VOICE SMOKE FAIL ({fails})")
sys.exit(fails)
