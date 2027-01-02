#!/usr/bin/env python3
"""Signing in to `tly web`: a key for each browser, and passkeys on top of the password.
Usage: scripts/websmoke-auth.py <path to tly>   (openssl plays the phone that holds the passkey)"""
import base64, hashlib, json, os, shutil, socket, struct, subprocess, sys, tempfile, time

tly = os.path.abspath(sys.argv[1])
state = tempfile.mkdtemp()
env = dict(os.environ, TERMINALY_STATE_DIR=state)
env.pop("TERMINALY_SESSION_ID", None)
s0 = socket.socket(); s0.bind(("127.0.0.1", 0)); port = s0.getsockname()[1]; s0.close()
fails = 0
HOST = "mac.example.test"

def check(name, ok):
    global fails
    print(("ok   " if ok else "FAIL ") + name)
    fails += 0 if ok else 1

class WS:
    def __init__(self, host=HOST, scheme="https"):
        self.origin = f"{scheme}://{host}"
        self.c = socket.create_connection(("127.0.0.1", port), timeout=10)
        key = base64.b64encode(os.urandom(16)).decode()
        self.c.sendall("\r\n".join(["GET /ws HTTP/1.1", f"Host: {host}", "Upgrade: websocket", "Connection: Upgrade",
            "Sec-WebSocket-Version: 13", f"Sec-WebSocket-Key: {key}", f"Origin: {self.origin}", "", ""]).encode())
        self.buf = b""
        while b"\r\n\r\n" not in self.buf: self.buf += self.c.recv(4096)
        self.buf = self.buf.split(b"\r\n\r\n", 1)[1]
    def need(self, n):
        while len(self.buf) < n:
            d = self.c.recv(65536)
            if not d: raise EOFError
            self.buf += d
        out, self.buf = self.buf[:n], self.buf[n:]
        return out
    def send(self, obj):
        p = json.dumps(obj).encode(); m = os.urandom(4)
        size = bytes([0x80 | len(p)]) if len(p) < 126 else bytes([0xFE]) + struct.pack(">H", len(p))
        self.c.sendall(b"\x81" + size + m + bytes(b ^ m[i % 4] for i, b in enumerate(p)))
    def next(self):
        """The next text message, or ("closed", code, reason)."""
        while True:
            try: a, b = self.need(2)
            except (EOFError, ConnectionError): return ("closed", 0, "")
            n = b & 127
            if n == 126: n = struct.unpack(">H", self.need(2))[0]
            elif n == 127: n = struct.unpack(">Q", self.need(8))[0]
            p = self.need(n)
            if a & 15 == 8: return ("closed", struct.unpack(">H", p[:2])[0], p[2:].decode())
            if a & 15 == 1: return json.loads(p)
    def ask(self, obj): self.send(obj); return self.next()

def b64(b): return base64.urlsafe_b64encode(b).decode().rstrip("=")
def sha(b): return hashlib.sha256(b).digest()
def ssl(*args, data=None): return subprocess.run(["openssl", *args], input=data, capture_output=True, check=True).stdout

class Phone:
    """An authenticator with one P-256 key."""
    def __init__(self, n):
        self.pem, self.id, self.count = f"{state}/key{n}.pem", os.urandom(16), 0
        ssl("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", self.pem)
        self.point = ssl("ec", "-in", self.pem, "-pubout", "-outform", "DER")[-64:]
    def make(self, options, origin, host=HOST):
        cose = bytes.fromhex("a5010203262001215820") + self.point[:32] + bytes.fromhex("225820") + self.point[32:]
        data = sha(host.encode()) + b"\x45" + bytes(4) + bytes(16) + struct.pack(">H", 16) + self.id + cose
        client = json.dumps({"type": "webauthn.create", "challenge": options["challenge"], "origin": origin}).encode()
        return {"type": "passkeyAdd", "name": "Test phone", "clientData": b64(client), "authData": b64(data)}
    def sign(self, challenge, origin, host=HOST, flags=5):
        self.count += 1
        data = sha(host.encode()) + bytes([flags]) + struct.pack(">I", self.count)
        client = json.dumps({"type": "webauthn.get", "challenge": challenge, "origin": origin}).encode()
        sig = ssl("dgst", "-sha256", "-sign", self.pem, data=data + sha(client))
        return {"type": "assert", "id": b64(self.id), "clientData": b64(client), "authData": b64(data), "signature": b64(sig)}

password = {"type": "auth", "token": "smoke-token", "wantDevice": True, "name": "Smoke"}
def saved(): return json.load(open(f"{state}/web-auth.json"))
def enters(key, **at): return (lambda r: isinstance(r, dict) and r.get("type") == "ready")(WS(**at).ask({"type": "auth", "device": key}))
def refused(r, code=4001): return isinstance(r, tuple) and r[1] == code
def start():
    web = subprocess.Popen([tly, "web"], env=env, stderr=open(f"{state}/web.err", "a"))
    for _ in range(50):
        try: socket.create_connection(("127.0.0.1", port), timeout=1).close(); break
        except OSError: time.sleep(0.1)
    return web

json.dump({"enabled": True, "port": port, "token": "smoke-token"}, open(f"{state}/web.json", "w"))
web = start()
try:
    # The password alone
    a = WS(); ready = a.ask(password); first = ready.get("device", "")
    check("the password signs in and gives this browser a key of its own", ready["type"] == "ready" and "." in first)
    check("the key enters by itself", enters(first))
    check("only its hash is saved, in a private file", first.split(".")[1] not in open(f"{state}/web-auth.json").read()
          and os.stat(f"{state}/web-auth.json").st_mode & 0o777 == 0o600)
    check("a page of an older version still enters, without a key", "device" not in WS().ask({"type": "auth", "token": "smoke-token"}))
    check("a wrong key and a wrong password are refused",
          refused(WS().ask({"type": "auth", "device": first[:-1] + "x"})) and refused(WS().ask({**password, "token": "no"})))
    b = WS(); second = b.ask(password)["device"]; b.send({"type": "signOut"}); b.next()
    check("signing out makes the key useless", not enters(second))

    # The first passkey
    b = WS(); second = b.ask(password)["device"]
    phone, other = Phone(1), Phone(2)
    bad = a.ask({"type": "passkeyStart"})
    check("a passkey made for another page is not added", a.ask(phone.make(bad, "https://evil.test")).get("error") == "invalid")
    options = a.ask({"type": "passkeyStart"})
    added = a.ask(phone.make(options, a.origin))
    check("the passkey is added to the host of the page", [p["host"] for p in added.get("passkeys", [])] == [HOST] and "error" not in added)
    check("it signs out the other browsers, now and later", refused(b.next()) and not enters(second))
    check("the browser that added it stays in", enters(first) and a.ask({"type": "security"})["type"] == "security")
    check("the same answer cannot be sent twice", a.ask(phone.make(options, a.origin)).get("error") == "invalid")

    # Password and passkey
    asked = (w := WS()).ask(password)
    check("the password is no longer enough: it asks for the passkey", asked["type"] == "passkey" and asked["ids"] == [b64(phone.id)] and asked["rpID"] == HOST)
    w.send({"type": "catalog"})
    check("nothing else is answered meanwhile", refused(w.next()))
    asked = (w := WS()).ask(password); r = w.ask(phone.sign(asked["challenge"], w.origin)); third = r.get("device", "") if isinstance(r, dict) else ""
    check("with both it enters, and gets its key", "." in third and enters(third))
    def attempt(make):
        w = WS(); asked = w.ask(password); return refused(w.ask(make(asked["challenge"], w.origin)))
    old = phone.sign(asked["challenge"], w.origin)
    check("refused: an old signature", attempt(lambda c, o: old))
    check("refused: signed for another page", attempt(lambda c, o: phone.sign(c, "https://evil.test")))
    check("refused: made for another host", attempt(lambda c, o: phone.sign(c, o, host="evil.test")))
    check("refused: the person was not recognised", attempt(lambda c, o: phone.sign(c, o, flags=1)))
    check("refused: another key under the same id", attempt(lambda c, o: {**other.sign(c, o), "id": b64(phone.id)}))
    check("refused: a passkey nobody added", attempt(lambda c, o: other.sign(c, o)))
    check("refused: a passkey without the password", refused(WS().ask(phone.sign("x", w.origin))))
    check("refused: a page of an older version", refused(WS().ask({"type": "auth", "token": "smoke-token"})))
    r = WS(host="plain.example.test:7878", scheme="http").ask(password)
    check("an address without passkeys is closed, and it says which has one", refused(r, 4003) and r[2] == HOST)

    # What the Mac can do: let one in, remove the passkey
    auth = saved(); auth["openUntil"] = time.time() - 978307200 + 60; json.dump(auth, open(f"{state}/web-auth.json", "w"))
    check("opened on the Mac, one enters with the password", WS(host="other.example.test").ask(password)["type"] == "ready")
    check("and only one", refused(WS(host="other.example.test").ask(password), 4003))
    auth = saved(); auth["openUntil"] = time.time() - 978307200 - 1; json.dump(auth, open(f"{state}/web-auth.json", "w"))
    check("too late, nobody", refused(WS(host="other.example.test").ask(password), 4003))
    web.terminate(); web.wait(timeout=5); web = start()
    check("keys outlive a restart", enters(third))
    open(f"{state}/web-auth.json", "w").write("{")
    check("with the file damaged nobody enters", refused(WS().ask(password), 4003) and not enters(third))
    log = open(f"{state}/web.err").read()
    check("no password or key in the log", "smoke-token" not in log and third.split(".")[1] not in log)
except Exception as e:
    check(f"no exception ({type(e).__name__}: {e}, line {sys.exc_info()[2].tb_lineno})", False)
finally:
    web.terminate(); web.wait(timeout=5)
    subprocess.run([tly, "shutdown"], env=env, capture_output=True)
    shutil.rmtree(state, ignore_errors=True)
print("WEB AUTH SMOKE PASS" if not fails else f"WEB AUTH SMOKE FAIL ({fails})")
sys.exit(fails)
