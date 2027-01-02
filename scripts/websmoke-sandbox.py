#!/usr/bin/env python3
"""Docker sandbox sessions through `tly web`, against a throwaway state dir and the fake sbx.
On a Mac the app owns state.json: the bridge never writes it, the daemon keeps each session's sandbox.
Usage: scripts/websmoke-sandbox.py <path to tly>"""
import base64, hashlib, json, os, shutil, socket, struct, subprocess, sys, tempfile, time, uuid

tly = os.path.abspath(sys.argv[1])
state = tempfile.mkdtemp()
folder = os.path.realpath(tempfile.mkdtemp())
env = dict(os.environ, TERMINALY_STATE_DIR=state)
env.pop("TERMINALY_SESSION_ID", None)
# Never the real Claude Code config.
claude = tempfile.mkdtemp()
env["CLAUDE_CONFIG_DIR"] = claude
# sbx is not installed here: sandboxes are files in FAKE_SBX_DIR. The daemon (started by `tly web`)
# inherits both, so the sessions' shells run the fake too.
env["TERMINALY_SBX"] = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fake-sbx")
sbx_dir = f"{state}/sbx"
env["FAKE_SBX_DIR"] = sbx_dir
os.makedirs(sbx_dir)
# A stand-in for `claude`, first in the PATH of the sessions' shells (their zsh reads this ZDOTDIR): it
# reports a conversation id the way the hooks do, notes its arguments and stays.
fake_bin = f"{state}/bin"; zdot = f"{state}/zdot"
os.makedirs(fake_bin); os.makedirs(zdot)
open(f"{fake_bin}/claude", "w").write(f"""#!/bin/sh
echo "$@" >> "{state}/claude-args"
echo '{{"session_id":"conv-123"}}' | curl -s -m 2 -X POST -H "X-Terminaly-Token: $TERMINALY_HOOK_TOKEN" --data-binary @- "http://127.0.0.1:$TERMINALY_HOOK_PORT/hook/$TERMINALY_SESSION_ID/SessionStart" >/dev/null 2>&1
exec sleep 300
""")
os.chmod(f"{fake_bin}/claude", 0o755)
open(f"{zdot}/.zshrc", "w").write(f'export PATH="{fake_bin}:$PATH"\n')
env["ZDOTDIR"] = zdot; env["SHELL"] = "/bin/zsh"
s0 = socket.socket(); s0.bind(("127.0.0.1", 0)); port = s0.getsockname()[1]; s0.close()
token = "smoke-token"
project, saved, orphan = (str(uuid.uuid4()).upper() for _ in range(3))
json.dump({"enabled": True, "port": port, "token": token}, open(f"{state}/web.json", "w"))
json.dump({"projects": [{"id": project, "name": "Tmp", "path": folder}],
           "sessions": [
               {"id": saved, "projectID": project, "title": "Saved", "command": "sbx run savedbox", "sandbox": "savedbox"},
               {"id": orphan, "projectID": project, "title": "Orphan", "command": "sbx run gonebox", "sandbox": "gonebox"},
           ]}, open(f"{state}/state.json", "w"))
open(f"{sbx_dir}/savedbox", "w").write(f"claude stopped {folder}\n")
before = open(f"{state}/state.json").read()
web = subprocess.Popen([tly, "web"], env=env, stderr=open(f"{state}/web.err", "w"))
fails = 0

def check(name, ok):
    global fails
    print(("ok   " if ok else "FAIL ") + name)
    fails += 0 if ok else 1

class WS:
    def __init__(self):
        self.c = socket.create_connection(("127.0.0.1", port), timeout=8)
        key = base64.b64encode(os.urandom(16)).decode()
        self.c.sendall(f"GET /ws HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nOrigin: http://127.0.0.1:{port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n".encode())
        head = b""
        while b"\r\n\r\n" not in head: head += self.c.recv(1)
        self.status = head.split(b"\r\n")[0].decode()
    def send(self, payload, opcode=1):
        if isinstance(payload, str): payload = payload.encode()
        mask = os.urandom(4); n = len(payload)
        head = bytes([0x80 | opcode]) + (bytes([0x80 | n]) if n < 126 else bytes([0x80 | 126]) + struct.pack(">H", n) if n < 65536 else bytes([0x80 | 127]) + struct.pack(">Q", n))
        self.c.sendall(head + mask + bytes(b ^ mask[i & 3] for i, b in enumerate(payload)))
    def exact(self, n):
        out = b""
        while len(out) < n:
            chunk = self.c.recv(n - len(out))
            if not chunk: raise EOFError
            out += chunk
        return out
    def recv(self):
        b0, b1 = self.exact(2); n = b1 & 0x7f
        if n == 126: n = struct.unpack(">H", self.exact(2))[0]
        elif n == 127: n = struct.unpack(">Q", self.exact(8))[0]
        return b0 & 0x0f, self.exact(n)
    def frame(self, kind, payload):
        self.send(struct.pack(">IB", len(payload) + 1, kind) + payload, opcode=2)

def fake():
    return {b["name"]: b for b in json.loads(subprocess.run([env["TERMINALY_SBX"], "ls"], env=env, capture_output=True, text=True).stdout)}

try:
    for _ in range(50):
        try: socket.create_connection(("127.0.0.1", port), timeout=1).close(); break
        except OSError: time.sleep(0.1)
    ws = WS()
    check("handshake", ws.status.startswith("HTTP/1.1 101"))
    ws.send(json.dumps({"type": "auth", "token": token}))
    op, payload = ws.recv(); ready = json.loads(payload)
    cat = ready.get("catalog", {})
    check("the catalog offers sandboxes and names each session's",
          cat.get("sbx") is True and {x["id"]: x["sandbox"] for x in cat["sessions"]} == {saved: "savedbox", orphan: "gonebox"})

    def text(kind, tries=200):
        for _ in range(tries):
            op, payload = ws.recv()
            if op == 1 and json.loads(payload).get("type") == kind: return json.loads(payload)
        return {}
    req = [100]
    def daemon_list():
        req[0] += 1
        ws.frame(1, json.dumps({"type": "list", "reqID": req[0]}).encode())
        for _ in range(200):
            op, payload = ws.recv()
            if op == 2 and payload[4] == 1:
                msg = json.loads(payload[5:])
                if msg.get("reqID") == req[0]: return {s["id"]: s for s in msg.get("sessions", [])}
        return {}
    def wait_running(name):
        for _ in range(50):
            if fake().get(name, {}).get("status") == "running": return True
            time.sleep(0.1)
        return False

    ws.send(json.dumps({"type": "new", "projectID": project, "sandbox": "claude", "cols": 100, "rows": 30})); box = text("started")
    sid = box.get("id")
    info = daemon_list().get(sid, {})
    name = info.get("sandbox") or ""
    check("new in a sandbox starts a session whose daemon info carries its sandbox",
          not box.get("error") and name.endswith(sid[:8].lower()) and info.get("cwd") == folder
          and "run --name " + name in info.get("command", ""))
    check("the sandbox is created in the project's folder", wait_running(name) and fake()[name]["workspaces"] == [folder])
    ws.send(json.dumps({"type": "new", "projectID": project, "sandbox": "rm -rf"}))
    check("only known agents go into a sandbox", bool(text("started").get("error")) and len(fake()) == 2)

    open(f"{sbx_dir}/byhand", "w").write(f"codex stopped {folder}\n")
    open(f"{sbx_dir}/stranger", "w").write("claude running /somewhere/else\n")
    ws.send(json.dumps({"type": "sandboxes", "projectID": project})); boxes = text("sandboxes")
    check("the project's sandboxes are listed with their session (saved, or only in the daemon), not a stranger's",
          sorted((b["name"], b["status"], b["sessionID"]) for b in boxes.get("list", [])) ==
          sorted([(name, "running", sid), ("byhand", "stopped", ""), ("savedbox", "stopped", saved)]))
    ws.send(json.dumps({"type": "sandboxRemove", "projectID": project, "name": "stranger"}))
    check("a sandbox outside the project is refused", bool(text("sandboxes").get("error")) and "stranger" in fake())
    ws.send(json.dumps({"type": "sandboxes", "projectID": str(uuid.uuid4())}))
    check("an unknown project is refused", bool(text("sandboxes").get("error")))

    ws.send(json.dumps({"type": "sandboxStop", "projectID": project, "name": name})); boxes = text("sandboxes")
    check("stop a sandbox", {b["name"]: b["status"] for b in boxes.get("list", [])}.get(name) == "stopped")

    ws.send(json.dumps({"type": "sandboxOpen", "projectID": project, "name": "byhand"})); opened = text("started")
    info = daemon_list().get(opened.get("id"), {})
    check("opening a sandbox made by hand makes a session that goes back into it",
          not opened.get("error") and info.get("sandbox") == "byhand" and wait_running("byhand") and len(fake()) == 4
          and "--name" not in info.get("command", ""))
    ws.send(json.dumps({"type": "sandboxOpen", "projectID": project, "name": "savedbox"}))
    check("a sandbox that has a session is not opened twice", bool(text("started").get("error")))

    ws.send(json.dumps({"type": "start", "id": saved, "resume": True})); again = text("started")
    info = daemon_list().get(saved, {})
    check("starting a saved session reopens its sandbox, no new one",
          not again.get("error") and info.get("sandbox") == "savedbox" and wait_running("savedbox") and len(fake()) == 4)

    ws.send(json.dumps({"type": "sandboxRemove", "projectID": project, "name": "byhand"})); boxes = text("sandboxes")
    check("remove a sandbox", "byhand" not in [b["name"] for b in boxes.get("list", [])] and "byhand" not in fake())

    ws.send(json.dumps({"type": "start", "id": orphan, "resume": False})); gone = text("started")
    check("a session whose sandbox is gone does not start",
          gone.get("id") == orphan and "no longer exists" in (gone.get("error") or "") and orphan not in daemon_list())

    # The app owns state.json: deleting a session and adding a project are notes for it (web-changes.json),
    # and the catalog already shows them applied.
    def catalog_after(kind=None):
        if kind: text(kind)
        return text("catalog").get("catalog", {})
    def notes():
        try: return json.load(open(f"{state}/web-changes.json"))
        except OSError: return {}
    check("the catalog lets the page manage projects and sessions", cat.get("manage") is True)
    ws.send(json.dumps({"type": "deleteSession", "id": saved})); after = catalog_after()
    check("deleting a saved session hides it, ends it in the host and leaves a note for the app",
          saved not in [x["id"] for x in after.get("sessions", [])] and saved in notes().get("deleted", [])
          and saved not in daemon_list())
    ws.send(json.dumps({"type": "start", "id": saved, "resume": False}))
    check("a deleted session no longer starts", bool(text("started").get("error")))
    ws.send(json.dumps({"type": "deleteSession", "id": str(uuid.uuid4()).upper()}))
    check("an unknown session is not noted", bool(text("failed").get("error")) and len(notes().get("deleted", [])) == 1)

    extra = os.path.join(folder, "sub", "new project")
    ws.send(json.dumps({"type": "addProject", "path": "relative/path"}))
    check("a relative path is refused", bool(text("projectAdded").get("error")))
    ws.send(json.dumps({"type": "addProject", "path": extra})); missing = text("projectAdded")
    check("a folder that does not exist asks first", missing.get("missing") is True and not os.path.exists(extra))
    ws.send(json.dumps({"type": "addProject", "path": extra + "/", "name": "Extra", "create": True})); after = catalog_after("projectAdded")
    mine = [x for x in after.get("projects", []) if x["path"] == extra]
    check("adding a project creates the folder, shows it and leaves a note for the app",
          os.path.isdir(extra) and len(mine) == 1 and mine[0]["name"] == "Extra"
          and [x["path"] for x in notes().get("projects", [])] == [extra])
    ws.send(json.dumps({"type": "addProject", "path": extra})); after = catalog_after("projectAdded")
    ws.send(json.dumps({"type": "addProject", "path": folder})); after = catalog_after("projectAdded")
    check("a folder that already is a project is not added twice",
          len(after.get("projects", [])) == 2 and len(notes().get("projects", [])) == 1)
    ws.send(json.dumps({"type": "new", "projectID": mine[0]["id"] if mine else "", "presetID": "default-shell"})); made = text("started")
    check("a session starts in the project just added", not made.get("error") and daemon_list().get(made.get("id"), {}).get("cwd") == extra)
    ws.send(json.dumps({"type": "new", "home": True})); made = text("started")
    check("a shell starts in the home folder, in no project",
          not made.get("error") and daemon_list().get(made.get("id"), {}).get("cwd") == cat.get("home") == os.path.expanduser("~"))
    check("the catalog lets the page manage workspaces", cat.get("spaces") is True)
    ws.send(json.dumps({"type": "addWorkspace", "name": "  "}))
    check("a workspace without a name is refused", bool(text("workspaceAdded").get("error")) and not notes().get("workspaces"))
    def add_workspace(name, **style):
        ws.send(json.dumps(dict({"type": "addWorkspace", "name": name}, **style)))
        return text("catalog").get("catalog", {}), text("workspaceAdded").get("id")
    after, space = add_workspace(" Clients ", symbol="leaf.fill", color="green")
    check("a new workspace shows with its icon and color and is noted for the app",
          after.get("workspaces") == [{"id": space, "name": "Clients", "symbol": "leaf.fill", "color": "green"}]
          and [w["id"] for w in notes().get("workspaces", [])] == [space])
    after, other = add_workspace("Other")
    for target in (space, other):
        ws.send(json.dumps({"type": "moveProject", "id": project, "workspaceID": target})); after = catalog_after()
    check("moving a project shows it there and keeps only the last move",
          {x["id"]: x["workspaceID"] for x in after.get("projects", [])}.get(project) == other
          and notes().get("moves") == [{"projectID": project, "workspaceID": other}])
    ws.send(json.dumps({"type": "moveProject", "id": project, "workspaceID": str(uuid.uuid4()).upper()}))
    check("a project does not move to an unknown workspace", bool(text("failed").get("error")) and len(notes().get("moves", [])) == 1)
    ws.send(json.dumps({"type": "listDirs", "path": folder + "/s"}))
    check("folders are suggested while typing", text("dirs").get("dirs") == [folder + "/sub"])

    # Restarting the session host from the page. Nobody takes the note (no app here), so the bridge does it:
    # the agent that reported a conversation comes back resumed, the shell stays stopped.
    ws.send(json.dumps({"type": "new", "projectID": project, "presetID": "default-claude"})); agent = text("started").get("id")
    for _ in range(50):
        if daemon_list().get(agent, {}).get("agentSessionID") == "conv-123": break
        time.sleep(0.1)
    shell = made.get("id")
    old = daemon_list()
    check("an agent and a shell run before the restart",
          old.get(agent, {}).get("agentSessionID") == "conv-123" and old.get(shell, {}).get("running") is True)
    ws.send(json.dumps({"type": "restartHost", "cols": 90, "rows": 25}))
    going = text("restarting", 2000); done = text("restarted", 2000)
    check("the bridge restarts the host when no app takes the note",
          going.get("stopped", 0) >= 2 and not done.get("error") and done.get("resumed") == 1
          and "restartAt" not in notes())
    now = {}
    for _ in range(50):
        now = daemon_list()
        if now.get(agent, {}).get("agentSessionID"): break
        time.sleep(0.1)
    check("the agent is resumed in a new host, the shell is not",
          now.get(agent, {}).get("command") == "claude --resume conv-123" and now.get(agent, {}).get("pid") != old.get(agent, {}).get("pid")
          and shell not in now and "--resume conv-123" in open(f"{state}/claude-args").read())
    check("the bridge never writes state.json", open(f"{state}/state.json").read() == before)
    ws.send(struct.pack(">H", 1000), opcode=8)
except Exception as e:
    check(f"no exception ({type(e).__name__}: {e})", False)
finally:
    web.terminate(); web.wait(timeout=5)
    subprocess.run([tly, "shutdown"], env=env, capture_output=True)
    if fails:
        print(open(f"{state}/web.err").read()[-2000:])
    shutil.rmtree(state, ignore_errors=True)
    shutil.rmtree(folder, ignore_errors=True)
    shutil.rmtree(claude, ignore_errors=True)
print("WEB SANDBOX SMOKE PASS" if not fails else f"WEB SANDBOX SMOKE FAIL ({fails})")
sys.exit(fails)
