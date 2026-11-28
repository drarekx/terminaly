#!/usr/bin/env bash
# End-to-end check of Docker sandbox sessions in the daemon and CLI, against the fake sbx and a throwaway
# state dir (sbx is not installed here; never the real one, never the real daemon).
# Usage: scripts/sandbox-smoke.sh <path to tly>
set -u
TLY=${1:?path to tly}
TLY=$(cd "$(dirname "$TLY")" && pwd -P)/$(basename "$TLY")
export TERMINALY_STATE_DIR=$(mktemp -d)
unset TERMINALY_SESSION_ID
# The session's shell runs the sbx command: a plain shell, with the fake sbx in the daemon's environment.
export SHELL=/bin/sh
export TERMINALY_SBX="$(cd "$(dirname "$0")" && pwd)/fake-sbx" FAKE_SBX_DIR="$TERMINALY_STATE_DIR/sbx" FAKE_SBX_STOP_DELAY=1
fails=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }
field() { "$TLY" ls --json | python3 -c "import json,sys; print(next((s.get('$2') for s in json.load(sys.stdin) if s['id'].lower().startswith('$1'.lower())), None))"; }
sbx_field() { "$TERMINALY_SBX" ls | python3 -c "import json,sys; print(next((s['$2'] for s in json.load(sys.stdin) if s['name']=='$1'), None))"; }

proj="$TERMINALY_STATE_DIR/My.Proj"
other="$TERMINALY_STATE_DIR/other"
mkdir -p "$proj" "$other"

check "without sbx a sandbox session is refused" '! TERMINALY_SBX=/nonexistent "$TLY" new --cwd "$proj" --sandbox 2>/dev/null'
check "without sbx there is no sandbox command" '! TERMINALY_SBX=/nonexistent "$TLY" sandbox ls 2>/dev/null'
check "a sandbox takes an agent, not a command" '! "$TLY" new --cwd "$proj" --sandbox --command claude 2>/dev/null'
check "a sandbox takes no prompt yet" '! "$TLY" new --cwd "$proj" --sandbox --prompt hi 2>/dev/null'
check "sandbox options need --sandbox" '! "$TLY" new --cwd "$proj" --name box 2>/dev/null'
check "an unknown agent is refused" '! "$TLY" new --cwd "$proj" --sandbox --agent gemini 2>/dev/null'
check "an invalid sandbox name is refused" '! "$TLY" new --cwd "$proj" --sandbox --name "Bad Name" 2>/dev/null && ! "$TLY" new --cwd "$proj" --sandbox --name claude 2>/dev/null'
check "nothing was created by the refusals" '[ "$("$TERMINALY_SBX" ls)" = "[]" ] && [ "$("$TLY" ls --json | python3 -c "import json,sys; print(len(json.load(sys.stdin)))")" = 0 ]'

# The refusals may have started a host without sbx in its environment; the host is what stops sandboxes.
"$TLY" shutdown >/dev/null 2>&1; sleep 1
sb=$("$TLY" new --cwd "$proj" --sandbox --agent codex)
sleep 1.5
sbname="my-proj-$(echo "$sb" | cut -c1-8)"
check "the sandbox is named after the folder and the session" '[ "$(field "$sb" sandbox)" = "$sbname" ]'
check "the command creates it with the agent" '[ "$(field "$sb" command)" = "$TERMINALY_SBX run --name $sbname codex" ]'
check "sbx created it in the session folder" '[ "$(sbx_field "$sbname" agent):$(sbx_field "$sbname" status)" = "codex:running" ]'
custom=$("$TLY" new --cwd "$other" --sandbox --name custom-box --memory 4g --cpus 2)
sleep 1.5
check "a custom name, memory and cpus" '[ "$(field "$custom" sandbox)" = custom-box ] && [ "$(field "$custom" command)" = "$TERMINALY_SBX run --name custom-box --memory '"'4g'"' --cpus '"'2'"' claude" ] && [ "$(sbx_field custom-box agent)" = claude ]'
check "sandbox ls shows each one with its session" '"$TLY" sandbox ls | grep -q "^$sbname *running *codex *session $(echo "$sb" | cut -c1-8)$" && "$TLY" sandbox ls | grep -q "^custom-box *running *claude *session $(echo "$custom" | cut -c1-8)$"'
echo "claude stopped /somewhere/else" > "$FAKE_SBX_DIR/stranger"
check "sandbox ls shows sandboxes without a session too" '"$TLY" sandbox ls | grep -q "^stranger *stopped *claude *$"'
"$TLY" kill "$custom" >/dev/null; sleep 2.5
check "ending the session stops its sandbox: no agent is left running inside" '[ "$(sbx_field custom-box status)" = stopped ] && [ "$(sbx_field "$sbname" status)" = running ]'
"$TLY" sandbox stop "$sbname"
check "sandbox stop" '[ "$(sbx_field "$sbname" status)" = stopped ]'
check "stop and rm need a sandbox sbx knows" '! "$TLY" sandbox stop nothing 2>/dev/null && ! "$TLY" sandbox rm nothing 2>/dev/null && ! "$TLY" sandbox rm 2>/dev/null'
"$TLY" sandbox rm "$sbname"
check "sandbox rm" '[ "$(sbx_field "$sbname" status)" = None ]'
"$TLY" rm "$sb" >/dev/null; "$TLY" sandbox rm stranger
check "sandbox ls without a running host does not start one" '"$TLY" shutdown >/dev/null; sleep 1; "$TLY" sandbox ls | grep -q "^custom-box .*claude *$" && [ "$("$TLY" shutdown)" = "not running" ]'

# The agent's status from inside a sandbox: sbx calls two MCP tools on `tly sbx-bridge`.
"$TLY" sandbox bridge install >/dev/null
check "bridge install registers tly in sbx" 'grep -q "tly sbx-bridge$" "$FAKE_SBX_DIR.mcp-terminaly" && "$TLY" sandbox bridge | grep -q "bridge: installed" && grep -q "\"sandboxBridge\" : true" "$TERMINALY_STATE_DIR/daemon.json"'
box=$("$TLY" new --cwd "$proj" --sandbox --name boxed)
sleep 4
check "the loader goes before the sbx command" 'field "$box" command | grep -q "^(.*tly sbx-load boxed &); .*fake-sbx run --name boxed claude$"'
check "the bridge is loaded into the sandbox once it is up" '[ "$(cat "$FAKE_SBX_DIR.loaded-boxed" 2>/dev/null)" = terminaly ] && grep -q "loaded into boxed" "$TERMINALY_STATE_DIR/sbx-bridge.log"'
mcp() { name=$1; shift; printf '%s\n' "$@" | "$TLY" sbx-bridge $name; }
tool() { echo "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"tools/call\",\"params\":{\"name\":\"$1\",\"arguments\":$2}}"; }
out=$(mcp "" '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}' '{"jsonrpc":"2.0","method":"notifications/initialized"}' '{"jsonrpc":"2.0","id":2,"method":"tools/list"}')
check "the bridge speaks MCP and offers both tools" 'echo "$out" | grep -q "\"protocolVersion\":\"2025-03-26\"" && echo "$out" | grep -q agent_notify && echo "$out" | grep -q agent_statusline && [ "$(echo "$out" | wc -l | tr -d " ")" = 2 ]'
req='{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"nope","arguments":{}}}'
check "an unknown tool is an error" 'mcp "" "$req" | grep -q "\"code\":-32602"'
mcp boxed "$(tool agent_statusline '{"agent":"claude","model_name":"x","context_percent":5,"cost_usd":0.09}')" >/dev/null
check "a status line alone changes nothing" '[ "$(field "$box" status)" = idle ]'
# As sbx sends UserPromptSubmit: no sandbox name, and the prompt as the title; found by its folder.
req=$(tool agent_statusline '{"agent":"claude","cwd":"'"$proj"'","session_id":"conv-box","title":"do it"}')
mcp "" "$req" >/dev/null
check "a prompt inside the sandbox sets working" '[ "$(field "$box" status)" = working ] && [ "$(field "$box" agentSessionID)" = conv-box ]'
mcp boxed "$(tool agent_notify '{"event":"notification","notification_type":"permission_prompt","message":"Claude needs your permission to use Bash"}')" >/dev/null
check "a permission prompt sets needsInput with a permission" '[ "$(field "$box" status):$(field "$box" permission)" = "needsInput:True" ]'
turns=$(field "$box" turns)
# A second sandbox session in another folder: from now on only the name or the conversation decide.
two=$("$TLY" new --cwd "$other" --sandbox --name second)
"$TLY" wait "$two" --timeout 10 >/dev/null
sleep 1
mcp "" "$(tool agent_notify '{"event":"stop","message":"done in the box","session_id":"conv-box"}')" >/dev/null
check "stop ends the turn with its answer, found by its conversation" '[ "$(field "$box" status)" = idle ] && [ "$(field "$box" turns)" = $((turns + 1)) ] && [ "$("$TLY" result "$box")" = "done in the box" ] && [ "$(field "$box" permission)" != True ]'
# Reopening a sandbox starts a new conversation: the only sandbox session of the folder takes it.
req=$(tool agent_statusline '{"agent":"claude","cwd":"'"$proj"'","session_id":"conv-after-reopen","title":"again"}')
mcp "" "$req" >/dev/null
check "a new conversation in the folder is still this session" '[ "$(field "$box" status)" = working ] && [ "$(field "$box" agentSessionID)" = conv-after-reopen ]'
mcp "" "$(tool agent_notify '{"event":"stop","message":"done again","session_id":"conv-after-reopen"}')" >/dev/null
mcp "" "$(tool agent_notify '{"event":"stopfailure","cwd":"/workspace"}')" >/dev/null
check "with two sandbox sessions and nothing to tell them apart, nothing changes" '[ "$(field "$box" status)" = idle ] && [ "$(field "$two" status)" = idle ]'
mcp nobody "$(tool agent_notify '{"event":"notification","message":"hi"}')" >/dev/null
check "an unknown sandbox changes nothing" '[ "$(field "$box" status)" = idle ] && [ "$(field "$two" status)" = idle ] && grep -q "no session" "$TERMINALY_STATE_DIR/sbx-bridge.log"'
"$TLY" rm "$two" >/dev/null; sleep 0.5
mcp "" "$(tool agent_notify '{"event":"stopfailure","cwd":"/workspace"}')" >/dev/null
check "without a name the only running sandbox session gets it; a failure asks for the person" '[ "$(field "$box" status)" = needsInput ]'
plain=$("$TLY" new --cwd "$proj" --command "sleep 300")
sleep 0.5
mcp "" "$(tool agent_notify '{"event":"userpromptsubmit"}')" >/dev/null
check "a session without a sandbox is never a target" '[ "$(field "$box" status)" = working ] && [ "$(field "$plain" status)" != working ]'
"$TLY" rm "$plain" >/dev/null

"$TLY" sandbox bridge remove >/dev/null
check "bridge remove" '[ ! -e "$FAKE_SBX_DIR.mcp-terminaly" ] && "$TLY" sandbox bridge | grep -q "not installed" && ! grep -q sandboxBridge "$TERMINALY_STATE_DIR/daemon.json"'
check "without the bridge there is no loader" 'nb=$("$TLY" new --cwd "$other" --sandbox --name noloader) && [ "$(field "$nb" command)" = "$TERMINALY_SBX run --name noloader claude" ]'
echo "/usr/bin/true x" > "$FAKE_SBX_DIR.mcp-terminaly"
check "a bridge registered by hand counts as installed" '"$TLY" sandbox bridge | grep -q "bridge: installed" && grep -q "\"sandboxBridge\" : true" "$TERMINALY_STATE_DIR/daemon.json"'
rm "$FAKE_SBX_DIR.mcp-terminaly"; "$TLY" sandbox bridge >/dev/null

"$TLY" shutdown >/dev/null
# Loaders of sessions that went before their sandbox was up give up after 90 s; not in this run.
pkill -f "$TLY sbx-load" 2>/dev/null
sleep 1
[ $fails -eq 0 ] && echo "SANDBOX SMOKE PASS" || { echo "SANDBOX SMOKE FAIL ($fails)"; tail -20 "$TERMINALY_STATE_DIR/sbx-bridge.log" 2>/dev/null; }
rm -rf "$TERMINALY_STATE_DIR"
exit $fails
