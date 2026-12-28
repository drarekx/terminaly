#!/usr/bin/env python3
"""Which pages may open the WebSocket of `tly web`: its own, and those of the machines allowed in web.json.
Usage: scripts/websmoke-machines.py <path to tly>"""
import base64, json, os, shutil, socket, subprocess, sys, tempfile, time

tly = os.path.abspath(sys.argv[1])
state = tempfile.mkdtemp()
env = dict(os.environ, TERMINALY_STATE_DIR=state)
env.pop("TERMINALY_SESSION_ID", None)
s0 = socket.socket(); s0.bind(("127.0.0.1", 0)); port = s0.getsockname()[1]; s0.close()
fails = 0

def check(name, ok):
    global fails
    print(("ok   " if ok else "FAIL ") + name)
    fails += 0 if ok else 1

def configure(**extra):
    json.dump({"enabled": True, "port": port, "token": "smoke-token", **extra}, open(f"{state}/web.json", "w"))

def get(path, *headers):
    with socket.create_connection(("127.0.0.1", port), timeout=10) as c:
        c.sendall("\r\n".join([f"GET {path} HTTP/1.1", f"Host: 127.0.0.1:{port}", *headers, "", ""]).encode())
        head = b""
        while b"\r\n\r\n" not in head:
            chunk = c.recv(4096)
            if not chunk: break
            head += chunk
        return head.decode(errors="replace")

def handshake(origin):
    return int(get("/ws", "Upgrade: websocket", "Connection: Upgrade", "Sec-WebSocket-Version: 13",
                   "Sec-WebSocket-Key: " + base64.b64encode(os.urandom(16)).decode(), f"Origin: {origin}").split()[1])

configure()
web = subprocess.Popen([tly, "web"], env=env, stderr=open(f"{state}/web.err", "w"))
try:
    for _ in range(50):
        try: socket.create_connection(("127.0.0.1", port), timeout=1).close(); break
        except OSError: time.sleep(0.1)
    other = "http://other-mac:7878"
    check("its own page connects", handshake(f"http://127.0.0.1:{port}") == 101)
    check("the page of another machine is refused", handshake(other) == 403)
    configure(allowedOrigins=[other])
    check("once allowed it connects, without a restart", handshake(other) == 101)
    check("another port, scheme or name is still refused",
          [handshake(o) for o in ("http://other-mac:7879", "https://other-mac:7878", "http://other-mac:7878.evil.test", "null")] == [403] * 4)
    configure()
    check("no longer allowed, it is refused again", handshake(other) == 403)
    check("the page may connect to other machines", "connect-src 'self' ws: wss:;" in get("/"))
except Exception as e:
    check(f"no exception ({type(e).__name__}: {e})", False)
finally:
    web.terminate(); web.wait(timeout=5)
    subprocess.run([tly, "shutdown"], env=env, capture_output=True)
    shutil.rmtree(state, ignore_errors=True)
print("WEB MACHINES SMOKE PASS" if not fails else f"WEB MACHINES SMOKE FAIL ({fails})")
sys.exit(fails)
