#!/usr/bin/env bash
# Check of herdr.sh and of crew's choice of the multiplexer. Part A runs on a stub herdr and nc. Part B runs the installed herdr on a PRIVATE server:
# its HOME, socket, config and panes are in a temp directory, every call goes through a wrapper that refuses any other socket or home, and omp is a stub.
# Never the user's Herdr server, socket or ~/.config/herdr; never a Rex server, a real omp or a Git write (no chef open but the refused one). Prints ok.
# Without the chef skill beside crewit its checks are skipped, with one line that says so.
# shellcheck disable=SC2016   # single-quoted jq filters, bash -c bodies and the stubs: their $… are expanded later
set -euo pipefail
[[ -n ${CREWIT_TEST_REAL:-} ]] || CREWIT_TEST_REAL=1 exec /usr/bin/env bash "$0" "$@"; unset CREWIT_TEST_REAL   # a real bash process, as chef's test.sh
export LC_ALL=en_US.UTF-8
unset TERM_PROGRAM CREWIT_MULTIPLEXER CREWIT_HOME CHEF_HOME REX_BLOCK REX_SERVER REX_CONFIG OSC7577_TOKEN XDG_CONFIG_HOME WORKSPACE PI_SESSION_FILE PI_CODING_AGENT_DIR PI_CONFIG_DIR
for v in $(compgen -e HERDR_ || true); do unset "$v"; done   # never the caller's Herdr server or pane
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd -P)
HERDR=$(type -P herdr || true)          # the installed binary: only the wrapper of part B runs it
USER_CONFIG=$HOME/.config/herdr         # must exist after the suite exactly when it did before
USER_CONFIG_BEFORE=$([[ -e $USER_CONFIG ]] && echo present || echo absent)
CHEF=$HERE/../../chef/bin/chef
[[ -x $CHEF ]] || { CHEF=''; echo 'skip: chef not found: its checks'; }
TMP=$(cd "$(mktemp -d /tmp/crew.XXXXXX)" && pwd -P) SERVER_PID=''   # physical: herdr reports physical cwds. Under /tmp: a socket path holds 103 characters at most
trap 'if [[ -n $SERVER_PID ]]; then
        env -i HOME="$TMP/b/h" HERDR_SOCKET_PATH="$TMP/b/h/.config/herdr/herdr.sock" "$HERDR" server stop >/dev/null 2>&1 || kill "$SERVER_PID" 2>/dev/null || true
        for _ in {1..50}; do kill -0 "$SERVER_PID" 2>/dev/null || break; sleep 0.1; done
        kill -KILL "$SERVER_PID" 2>/dev/null || true
      fi
      for _ in {1..25}; do rm -rf "$TMP" 2>/dev/null; [[ -e $TMP ]] || break; sleep 0.2; done' EXIT   # pane shells end after the server: retry

last()   { printf '  last stdout: %s\n  last stderr: %s\n' "${OUT:-}" "$(cat "$TMP/stderr" 2>/dev/null)"; }
assert() { [[ $1 ]] || { echo "FAIL: $2"; last; exit 1; }; }
t()      { "$@" >/dev/null 2>&1 && echo y || true; }                     # command succeeded → non-empty
eq()     { [[ $1 == "$2" ]] || { printf 'FAIL: %s\n  got:  %s\n  want: %s\n' "$3" "$1" "$2"; last; exit 1; }; }
run()    { RC=0; OUT=$("$@" 2>"$TMP/stderr") || RC=$?; L1=${OUT%%$'\n'*}; }
hj()     { run bash -c 'c=$1; shift; source "$c"; herdr_json "$@"' _ "$CREW" "$@"; }   # herdr_json of a sourced crew, as chef calls it
rq()     { run bash -c 'source "$1"; herdr_request <<<"$2"' _ "$CREW" "$1"; }         # herdr_request: the request line chef sends
jqo()    { jq -r "$1" <<<"$OUT"; }                                       # $1=jq filter over the last answer
errcode() { jq -r '.error.code // ""' "$TMP/stderr" 2>/dev/null || true; }   # the error JSON held on stderr
REGISTRY_HEAD=$'# crewit registry\n\n## Decisions & incidents'
MODEL_ROLES=$'modelRoles:\n  default: prov/model-d:high\n  implementation: "@default"'

# ══ Part A: stub herdr and nc ══
export STUB=$TMP
mkdir -p "$TMP/bin" "$TMP/h/.omp/agent" "$TMP/cwd" "$TMP/skill dir/bin"
cp "$HERE/crew" "$HERE/rex.sh" "$HERE/herdr.sh" "$HERE/questions-clear.sh" "$TMP/skill dir/bin/"   # a copy whose path has a space
CREW="$TMP/skill dir/bin/crew"
# herdr: logs its words, "|" between them; $STUB/err → it to stderr, exit $STUB/rc or 1; else $STUB/out. nc: logs its words and stdin; $STUB/reply, exit 1 without one
cat >"$TMP/bin/herdr" <<'EOF'
#!/usr/bin/env bash
(IFS='|'; printf '%s\n' "$*") >>"$STUB/herdr.log"
if [[ -f $STUB/err ]]; then cat "$STUB/err" >&2; exit "$(cat "$STUB/rc" 2>/dev/null || echo 1)"; fi
[[ ! -f $STUB/out ]] || cat "$STUB/out"
EOF
cat >"$TMP/bin/nc" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "$*" "$(cat)" >>"$STUB/nc.log"
cat "$STUB/reply" 2>/dev/null
EOF
printf '#!/usr/bin/env bash\necho "$*" >>"$STUB/rex.log"; exit 1\n' >"$TMP/bin/rex"
printf '#!/usr/bin/env bash\nexit 1\n' >"$TMP/bin/git"   # never a repository
chmod +x "$TMP/bin/"*
printf '%s\n' "$MODEL_ROLES" >"$TMP/h/.omp/agent/config.yml"
REG=$TMP/crewit.md; printf '%s\n' "$REGISTRY_HEAD" >"$REG"
OLD_PATH=$PATH OLD_HOME=$HOME
export PATH=$TMP/bin:$PATH HOME=$TMP/h
stub()   { rm -f "$TMP"/{herdr.log,nc.log,rex.log,out,err,rc,reply}; local kv; for kv; do printf '%s\n' "${kv#*=}" >"$TMP/${kv%%=*}"; done; }   # [out=|err=|rc=|reply=<text>]…: the stubs' answers; the logs start empty
log()    { cat "$TMP/$1.log" 2>/dev/null || true; }
detect() { run env "$@" bash -c 'source "$1"; printf "%s %s %s" "$CREWIT_MULTIPLEXER" "${CREWIT_HOME#"$HOME"/}" "$CALLER_PANE_ENV"' _ "$CREW"; }   # $@=the environment
REXB=block:11111111-1111-4111-8111-111111111111
ON_REX='rex .omp/rex/crewit REX_BLOCK' ON_HERDR='herdr .omp/herdr/crewit HERDR_PANE_ID'
HP=(HERDR_ENV=1 HERDR_PANE_ID=w1:p1 HERDR_TAB_ID=w1:t1 HERDR_WORKSPACE_ID=w1 HERDR_SOCKET_PATH="$HOME/.config/herdr/herdr.sock")   # the environment of a pane of the default session

# ── the multiplexer of a process, and its state home ──
stub
detect TERM_PROGRAM=rex "REX_BLOCK=$REXB";                                eq "$RC:$OUT" "0:$ON_REX" "detect: a Rex block"
detect TERM_PROGRAM=herdr "${HP[@]}";                                     eq "$RC:$OUT" "0:$ON_HERDR" "detect: a Herdr pane"
detect TERM_PROGRAM=herdr "REX_BLOCK=$REXB" CREWIT_MULTIPLEXER=rex;       eq "$RC:$OUT" "0:$ON_HERDR" "detect: a Herdr pane, the server started from a Rex block"
detect TERM_PROGRAM=rex "REX_BLOCK=$REXB" "${HP[@]}" CREWIT_MULTIPLEXER=herdr; eq "$RC:$OUT" "0:$ON_REX" "detect: a Rex block, the server started from a Herdr pane"
detect CREWIT_MULTIPLEXER=rex;                                            eq "$RC:$OUT" "0:$ON_REX" "detect: a chef forwarded to a host"
detect TERM_PROGRAM=ghostty;                                              eq "$RC:$OUT" "0:$ON_REX" "detect: a plain terminal"
detect CREWIT_MULTIPLEXER=herdr;                                          eq "$RC:$OUT" "0:$ON_HERDR" "detect: no pane, CREWIT_MULTIPLEXER decides"
detect TERM_PROGRAM=tmux "REX_BLOCK=$REXB" CREWIT_MULTIPLEXER=herdr;      eq "$RC:$OUT" "0:$ON_REX" "detect: tmux in a Rex block"
detect TERM_PROGRAM=tmux "${HP[@]}" CREWIT_MULTIPLEXER=rex;               eq "$RC:$OUT" "0:$ON_HERDR" "detect: tmux in a Herdr pane"
detect TERM_PROGRAM=tmux "REX_BLOCK=$REXB" HERDR_PANE_ID=w1:p1;           eq "$RC:$OUT" "0:$ON_REX" "detect: HERDR_PANE_ID without HERDR_ENV is no pane"
detect TERM_PROGRAM=tmux "REX_BLOCK=$REXB" "${HP[@]}" CREWIT_MULTIPLEXER=herdr; eq "$RC:$OUT" "0:$ON_HERDR" "detect: both pane variables, CREWIT_MULTIPLEXER decides"
stub; detect TERM_PROGRAM=tmux "REX_BLOCK=$REXB" "${HP[@]}"
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(log herdr)$(log rex)" "2::ambiguous multiplexer: REX_BLOCK and HERDR_PANE_ID are both set (export CREWIT_MULTIPLEXER):" "detect: both pane variables alone: exit 2, no call"
stub; detect TERM_PROGRAM=herdr CREWIT_MULTIPLEXER=tmux
eq "$RC:$OUT:$(cat "$TMP/stderr")" "2::bad CREWIT_MULTIPLEXER: tmux (herdr|rex)" "detect: a bad CREWIT_MULTIPLEXER ends crew first"
detect TERM_PROGRAM=herdr "CREWIT_HOME=$TMP/own"; eq "$RC:$OUT" "0:herdr $TMP/own HERDR_PANE_ID" "state home: an exported CREWIT_HOME wins"
detect TERM_PROGRAM=herdr "CREWIT_HOME=$HOME/.omp/herdr/crewit"; eq "$RC:$OUT" "0:$ON_HERDR" "state home: its own, exported"
for pair in herdr:rex rex:herdr; do
  stub; detect "TERM_PROGRAM=${pair%:*}" "CREWIT_HOME=$HOME/.omp/${pair#*:}/crewit"
  eq "$RC:$OUT:$(cat "$TMP/stderr")" "2::CREWIT_HOME $HOME/.omp/${pair#*:}/crewit is the state home of another multiplexer" "state home of ${pair#*:} on ${pair%:*}: exit 2"
done
# a named session is another server, which hands out the same ids: never on the default state home
DS=$HOME/.config/herdr
named()  { printf '%s is the state home of the default herdr session, not of %s: export CREWIT_HOME and CHEF_HOME for a named herdr session' "$1" "$2"; }   # $1=<variable> <its value> $2=socket path
for pair in "HERDR_SOCKET_PATH=$DS/sessions/foo/herdr.sock" HERDR_SESSION=foo; do
  stub; detect TERM_PROGRAM=herdr "$pair"
  eq "$RC:$OUT:$(cat "$TMP/stderr"):$(log herdr)" "2::$(named "CREWIT_HOME $HOME/.omp/herdr/crewit" "$DS/sessions/foo/herdr.sock"):" "named session ($pair), the default state home: exit 2, no call"
  detect TERM_PROGRAM=herdr "$pair" "CREWIT_HOME=$HOME/.omp/herdr/foo/crewit"; eq "$RC:$OUT" "0:herdr .omp/herdr/foo/crewit HERDR_PANE_ID" "named session ($pair), its own state home"
done
stub; detect TERM_PROGRAM=herdr HERDR_SESSION=foo "CREWIT_HOME=$HOME/.omp/herdr/crewit/"; eq "$RC:$OUT" 2: "named session, the default state home exported: exit 2"
detect TERM_PROGRAM=herdr HERDR_SESSION=default; eq "$RC:$OUT" "0:$ON_HERDR" "the session default is the default session"
detect TERM_PROGRAM=herdr "XDG_CONFIG_HOME=$TMP/x" "HERDR_SOCKET_PATH=$TMP/x/herdr/herdr.sock"; eq "$RC:$OUT" "0:$ON_HERDR" "the default socket follows XDG_CONFIG_HOME"
detect TERM_PROGRAM=herdr "XDG_CONFIG_HOME=$TMP/x" "HERDR_SOCKET_PATH=$DS/herdr.sock"; eq "$RC:$OUT" 2: "XDG_CONFIG_HOME set: the socket under ~/.config is another server"
detect TERM_PROGRAM=rex "REX_BLOCK=$REXB" HERDR_SESSION=foo; eq "$RC:$OUT" "0:$ON_REX" "named session: nothing on Rex"

# ── from here on: a Herdr pane ──
export TERM_PROGRAM=herdr "${HP[@]}"
J='{"id":"x","result":{"pane":{"pane_id":"w1:p1"}}}'
stub "out=$J"; hj pane get w1:p1
eq "$RC:$OUT:$(log herdr)" "0:$J:pane|get|w1:p1" "herdr_json: the verb line as it is, the answer on stdout"
stub; hj workspace report-metadata w1 --source coord --seq 7 --token "pr=a=b c" --clear-token dirty --ttl-ms 5
eq "$RC:$OUT:$(log herdr)" "0::workspace|report-metadata|w1|--source|coord|--seq|7|--token|pr=a=b c|--clear-token|dirty|--ttl-ms|5" "herdr_json: a verb Herdr answers with nothing"
stub; hj workspace report-metadata w1 --source questions --token questions=3; hj workspace report-metadata w1 --source questions --token questions= --clear-token questions
eq "$(log herdr)" $'workspace|report-metadata|w1|--source|questions|--token|questions=❓3\nworkspace|report-metadata|w1|--source|questions|--token|questions=|--clear-token|questions' \
  "report-metadata: the questions counter carries its icon; an empty value and --clear-token stay"
E='{"error":{"code":"tab_not_found","message":"m"},"id":"x"}'
stub "err=$E"; hj tab get w1:t9
eq "$RC:$OUT:$(cat "$TMP/stderr")" "1:tab_not_found:$E" "herdr_json, an error: the code on stdout, Herdr's JSON on stderr, 1"
stub 'err=usage: herdr tab get <tab_id>' rc=2; hj tab get
eq "$RC:$OUT:$(cat "$TMP/stderr")" "1:herdr_error:usage: herdr tab get <tab_id>" "herdr_json, an error without a code: herdr_error, 1"
stub "out=$J"; run env "HERDR_BIN_PATH=$TMP/bin/nc" bash -c 'source "$1"; herdr_json pane get w1:p1 </dev/null' _ "$CREW"
eq "$RC:$(log herdr):$(log nc)" "1::pane get w1:p1 " "herdr_json: HERDR_BIN_PATH is the binary"
stub 'out={"id":"x","result":{"tabs":[{"tab_id":"w1:t5","number":5},{"tab_id":"w1:t1","number":1}]}}'; hj tab list --workspace w1
eq "$RC:$(jqo '[.result.tabs[] | "\(.tab_id)=\(.number)"] | join(",")')" "0:w1:t5=1,w1:t1=2" "tab list: number is the place in the list"
stub 'out={"result":{"tab":{"tab_id":"w1:t1","workspace_id":"w1","number":9},"tabs":[{"tab_id":"w1:t3","number":3},{"tab_id":"w1:t1","number":9}]}}'   # the answer of both calls
for verb in 'get w1:t1' 'create --workspace w1'; do
  read -ra words <<<"$verb"; rm -f "$TMP/herdr.log"; hj tab "${words[@]}"
  eq "$RC:$(jqo .result.tab.number):$(log herdr | tail -n 1)" "0:2:tab|list|--workspace|w1" "tab ${words[0]}: number is the place in the workspace's list"
done
stub 'out={"result":{"tab":{"tab_id":"w1:t1","workspace_id":"w1","number":9}}}'; hj tab get w1:t1; eq "$RC:$(jqo .result.tab.number)" 0:9 "tab get, a list without the tab: Herdr's number"
stub; hj agent wait w1:p2 --until working --until idle --timeout 5; hj agent wait w1:p2 --until blocked; hj agent wait w1:p2 --timeout 5
eq "$(log herdr)" $'agent|wait|w1:p2|--until|working|--until|idle|--until|done|--timeout|5\nagent|wait|w1:p2|--until|blocked\nagent|wait|w1:p2|--timeout|5' "agent wait: idle takes done too"
stub 'err={"error":{"code":"agent_not_running"}}'; hj agent wait w1:p2 --timeout 5; eq "$RC:$OUT" 1:agent_not_found "agent wait, the agent ended meanwhile: agent_not_found, as on Rex"
stub; hj agent prompt w1:p2 $'two\nlines --until idle'
eq "$RC:$(log herdr)" $'0:agent|prompt|w1:p2|two\nlines --until idle' "agent prompt: the text as it is; a pane id goes as it is"
# a name counts only in the run's workspace, else the caller's
A='{"result":{"agent":{"name":"j1","pane_id":"w1:p2","workspace_id":"w1"}}}'
stub "out=$A"; hj agent get j1; eq "$RC:$OUT:$(log herdr)" "0:$A:agent|get|j1" "agent get <name>: one call"
for verb in 'read --lines 5' 'wait --until blocked' 'prompt text' 'send-keys esc'; do
  read -ra words <<<"$verb"
  stub "out=$A"; hj agent "${words[0]}" j1 "${words[@]:1}"
  eq "$RC:$(log herdr)" "0:agent|get|j1"$'\n'"agent|${words[0]}|w1:p2|$(IFS='|'; echo "${words[*]:1}")" "agent ${words[0]} <name>: to the agent's pane"
  stub "out=${A/\"w1\"/\"w2\"}"; hj agent "${words[0]}" j1 "${words[@]:1}"
  eq "$RC:$OUT:$(errcode):$(log herdr)" "1:agent_not_found:agent_not_found:agent|get|j1" "agent ${words[0]} <name> of another workspace: agent_not_found, nothing sent"
done
stub "out=${A/\"w1\"/\"w2\"}"; hj agent get j1; eq "$RC:$OUT:$(errcode)" 1:agent_not_found:agent_not_found "agent get <name> of another workspace"
run env WORKSPACE=w2 bash -c 'source "$1"; herdr_json agent get j1' _ "$CREW"; eq "$RC" 0 "agent get <name>: WORKSPACE wins over CALLER_WORKSPACE"
stub 'err={"error":{"code":"agent_not_found"}}'; hj agent send-keys j1 esc; eq "$RC:$OUT:$(log herdr)" "1:agent_not_found:agent|get|j1" "agent send-keys <name>, no such agent"
stub; hj pane send-keys w1:p1 up enter
eq "$RC:$(log herdr)" "0:pane|send-keys|w1:p1|up|enter" "pane send-keys: one call"
stub; hj pane send-keys w1:p1 up pgup pgdn
eq "$RC:$(log herdr)" $'0:pane|send-keys|w1:p1|up\npane|send-text|w1:p1|\e[5~\npane|send-text|w1:p1|\e[6~' "pane send-keys pgup pgdn: their bytes, in order"
stub "err=${E/tab/pane}"; hj pane send-keys w1:p9 pgup enter
eq "$RC:$OUT:$(log herdr | grep -c .)" "1:pane_not_found:1" "pane send-keys pgup, an error: the code, nothing sent after it"
stub; run env -u HERDR_ENV bash -c 'source "$1"; herdr_json pane current --current' _ "$CREW"
eq "$RC:$OUT:$(errcode):$(log herdr)" "1:pane_not_found:pane_not_found:" "pane current outside a pane: pane_not_found, never the focused pane"

# ── tab move, requests, ids ──
stub 'reply={"id":"mv","result":{"type":"tab_list"}}'; hj tab move w1:t3 2
eq "$RC:$OUT:$(log nc):$(log herdr)" '0:{"id":"mv","result":{"type":"tab_list"}}:-U '"$DS"'/herdr.sock {"id":"mv","method":"tab.move","params":{"tab_id":"w1:t3","insert_index":1}}:' "tab move: the request tab.move"
stub 'reply={"id":"mv","error":{"code":"tab_not_found"}}'; hj tab move w1:t9 1
eq "$RC:$OUT:$(errcode)" "1:tab_not_found:tab_not_found" "tab move, an error reply"
stub; hj tab move w1:t9 1
eq "$RC:$OUT" "1:herdr_error" "tab move, no reply: herdr_error"
R='{"id":"mv","method":"workspace.move","params":{"workspace_id":"w1","insert_index":0}}'
stub 'reply={"id":"mv","result":{}}'; rq "$R"
eq "$RC:$OUT:$(log nc)" "0:{\"id\":\"mv\",\"result\":{}}:-U $DS/herdr.sock $R" "herdr_request: the line to the socket, the reply line back"
stub; rq "$R"; eq "$RC:$OUT:$(cat "$TMP/stderr")" "0::" "herdr_request, no reply: no output, 0"
stub; run env -u HERDR_SOCKET_PATH bash -c 'source "$1"; herdr_request <<<x' _ "$CREW"; eq "$RC:$(log nc)" "0:-U $DS/herdr.sock x" "herdr_request without HERDR_SOCKET_PATH: the default socket"
ids()    { bash -c 'c=$1; shift; source "$c"; for id; do if pane_id_ok "$id"; then printf p; fi; if tab_id_ok "$id"; then printf t; fi; printf ,; done' _ "$CREW" "$@"; }
eq "$(ids w1:p1 w1:t1 wA2:pB3 w1 "$REXB" window:aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa w1:p '')" 'p,t,p,,,,,,' "pane_id_ok/tab_id_ok on Herdr"
eq "$(TERM_PROGRAM=rex ids w1:p1 w1:t1 "$REXB" window:aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa)" ',,p,t,' "pane_id_ok/tab_id_ok on Rex"

# ── gates; Rex only: hosts ──
cd "$TMP/cwd"
INIT=(--registry "$REG" --session-id unavailable --session-path unavailable)
stub; run env -u HERDR_ENV "$CREW" init r1 "${INIT[@]}"
eq "$RC:$OUT:$(log herdr)$(log rex)" "1:error=not_in_herdr:" "init without HERDR_ENV: error=not_in_herdr, no call"
stub; run env -u HERDR_ENV -u HERDR_PANE_ID "REX_BLOCK=$REXB" CREWIT_MULTIPLEXER=rex "$CREW" init r1 "${INIT[@]}"
eq "$RC:$OUT:$(log herdr)$(log rex)" "1:error=not_in_herdr:" "init in a Herdr pane with an inherited REX_BLOCK: fails closed, no Rex call"
if [[ -n $CHEF ]]; then
stub; run env -u HERDR_ENV "$CHEF" init --session-id unavailable --session-path unavailable
eq "$RC:$OUT:$(log herdr)" "1:error=not_in_herdr:" "chef init without HERDR_ENV: error=not_in_herdr"
stub; run env "CHEF_HOME=$HOME/.omp/rex/chef" "$CHEF" status
eq "$RC:$(cat "$TMP/stderr"):$(log herdr)" "2:CHEF_HOME $HOME/.omp/rex/chef is the state home of another multiplexer:" "chef: Rex's CHEF_HOME on Herdr: exit 2"
stub; run env HERDR_SOCKET_PATH="$DS/sessions/foo/herdr.sock" "CREWIT_HOME=$TMP/own" "$CHEF" status
eq "$RC:$(cat "$TMP/stderr"):$(log herdr)" "2:$(named "CHEF_HOME $HOME/.omp/herdr/chef" "$DS/sessions/foo/herdr.sock"):" "chef in a named session on the default state home: exit 2"
mkdir -p "$HOME/.omp/herdr/chef"; printf '%s=%s\n' CHEF_WORKSPACE w1 CHEF_PANE w1:p1 CHEF_SESSION_ID unavailable CHEF_SESSION_PATH unavailable REPO_ROOT - >"$HOME/.omp/herdr/chef/chef.env"
stub; run "$CHEF" open p1 --host hostb
eq "$RC:$(head -n 1 "$TMP/stderr"):$(log herdr)$(log rex)" "2:usage::" "chef open --host on Herdr: refused, no call"
fi
stub; run bash "$TMP/skill dir/bin/questions-clear.sh" hostb
eq "$RC:$OUT:$(log herdr):$(log rex | grep -c -- '-S hostb do workspace_list ' || true)" "1:error=rex_error::1" "questions-clear.sh <host label> in a Herdr pane goes to Rex"
unset TERM_PROGRAM HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH
export PATH=$OLD_PATH HOME=$OLD_HOME
cd /

# ══ Part B: the installed herdr on a private server ══
[[ -n $HERDR ]] || { echo 'skip: herdr not found'; echo ok; exit 0; }
B=$TMP/b SOCK=$TMP/b/h/.config/herdr/herdr.sock   # the default session's socket of the private HOME
mkdir -p "$B/bin" "$B/fake" "$B/h/.omp/agent" "$B/h/.config/herdr" "$B/cwd" "$B/s/sid-q/local"
printf '%s\n' "$MODEL_ROLES" >"$B/h/.omp/agent/config.yml"
printf 'export PATH=%q:$PATH PS1="$ "\nunset HISTFILE\n' "$B/bin" >"$B/h/.bash_profile"   # a pane's shell is a login shell: the stubs win over a real omp
# herdr for crew, chef and this script: the private server only
{ printf '#!/usr/bin/env bash\nB=%q HERDR=%q\n' "$B" "$HERDR"
  cat <<'EOF'
[[ ${HERDR_SOCKET_PATH:-} == "$B/h/.config/herdr/herdr.sock" && $HOME == "$B/h" ]] || { printf '%s\n' "$*" >>"$B/refused.log"; exit 97; }
exec "$HERDR" "$@"
EOF
} >"$B/bin/herdr"
printf '#!/bin/sh\necho "$*" >>%q/rex.log; exit 1\n' "$B" >"$B/bin/rex"
printf '#!/bin/sh\nexit 1\n' >"$B/bin/git"
# omp: a copy of bash, so Herdr reports the process name omp; it reports what herdr-omp-agent-state.ts does: its session, idle; per input burst working 1.5 s,
#   then idle (a burst holding BLOCK: blocked until the next burst; EXIT: it exits). A burst holding REPORT writes the report file its line names
cp "$(readlink -f "$(type -P bash)")" "$B/fake/omp"
printf '#!/bin/sh\nexec %q %q "$@"\n' "$B/fake/omp" "$B/fake-omp.sh" >"$B/bin/omp"
cat >"$B/fake-omp.sh" <<'EOF'
echo "$* | TERM_PROGRAM=$TERM_PROGRAM HERDR_ENV=$HERDR_ENV" >>"${BASH_SOURCE[0]%/*}/omp.log"
report() { local verb=$1; shift; herdr pane "$verb" "$HERDR_PANE_ID" --source herdr:omp --agent omp --seq "${EPOCHREALTIME//[!0-9]/}" --agent-session-path "${BASH_SOURCE[0]%/*}/s/$HERDR_PANE_ID.jsonl" "$@" >/dev/null; }
report report-agent-session --session-start-source startup
report report-agent --state idle
while IFS= read -r line; do
  while IFS= read -r -t 0.6 more; do line+=$'\n'$more; done   # the Enter of a prompt comes some time after its text
  report report-agent --state working
  [[ $line != *EXIT* ]] || exit 0
  sleep 1.5
  [[ ! $line =~ REPORT\ ([^[:space:]]+) ]] || echo 'RESULT: done' >"${BASH_REMATCH[1]}"
  case $line in *BLOCK*) report report-agent --state blocked;; *) report report-agent --state idle;; esac
done
EOF
chmod +x "$B/bin/"*
env -i HOME="$B/h" HERDR_SOCKET_PATH="$SOCK" SHELL="$(type -P bash)" TERM=xterm-256color LC_ALL=en_US.UTF-8 PATH="$B/bin:$PATH" "$HERDR" server >"$B/server.log" 2>&1 &
SERVER_PID=$!
CREW=$HERE/crew
export HOME=$B/h PATH=$B/bin:$PATH HERDR_SOCKET_PATH=$SOCK TERM_PROGRAM=herdr HERDR_ENV=1
for _ in {1..100}; do herdr workspace list >/dev/null 2>&1 && break; sleep 0.1; done
assert "$(t herdr workspace list)" "private server up: $(tail -n 3 "$B/server.log")"
# the socket herdr_socket_path answers is the one Herdr uses
for pair in A=1 "XDG_CONFIG_HOME=$B/x" HERDR_SESSION=foo; do
  eq "$(env -u HERDR_SOCKET_PATH "$pair" "CREWIT_HOME=$B/own" bash -c 'source "$1"; herdr_socket_path' _ "$CREW")" \
    "$(env -i HOME="$HOME" "$pair" "$HERDR" status | sed -n 's/^ *socket: //p')" "herdr_socket_path ($pair)"
done
cd "$B/cwd"
tabs()   { herdr tab list --workspace "$1" | jq -r '[.result.tabs[].tab_id] | join(",")'; }   # $1=workspace → its tabs, first to last
poll()   { local i; for ((i = 0; i < 100; i++)); do "$@" && return 0; sleep 0.1; done; return 1; }

# ── workspaces: the paths crew and chef read; the two requests ──
hj workspace create --cwd "$B/cwd" --label proj --no-focus
read -r W1 T1 P1 <<<"$(jqo '.result | [.workspace.workspace_id, .tab.tab_id, .root_pane.pane_id] | join(" ")')"
eq "$(ids "${P1:-}" "${T1:-}")" p,t, "workspace create: tab and pane ids"
export HERDR_PANE_ID=$P1 HERDR_TAB_ID=$T1 HERDR_WORKSPACE_ID=$W1   # this suite plays the coordinator's pane
hj workspace create --cwd "$B/cwd" --label second --no-focus; W2=$(jqo .result.workspace.workspace_id)
hj workspace create --cwd "$B/cwd" --label third --no-focus; W3=$(jqo .result.workspace.workspace_id)
wl()     { hj workspace list; jqo '[.result.workspaces[] | "\(.number)=\(.workspace_id)"] | join(",")'; }
eq "$(wl)" "1=$W1,2=$W2,3=$W3" "workspace list: number is the place"
rq "$(jq -cn --arg w "$W3" '{id: "mv", method: "workspace.move", params: {workspace_id: $w, insert_index: 0}}')"
eq "$RC:$(jqo '.id, has("result")' | paste -sd, -):$(wl)" "0:mv,true:1=$W3,2=$W1,3=$W2" "workspace.move"
rq "$(jq -cn --arg w "$W2" --arg a "$W1" '{id: "sort", method: "workspace.move_block", params: {workspace_ids: [$w], before_workspace_id: $a}}')"
eq "$RC:$(jqo 'has("result")'):$(wl)" "0:true:1=$W3,2=$W2,3=$W1" "workspace.move_block with an anchor"
rq "$(jq -cn --arg w "$W2" '{id: "sort", method: "workspace.move_block", params: {workspace_ids: [$w]}}')"
eq "$RC:$(wl)" "0:1=$W3,2=$W1,3=$W2" "workspace.move_block without an anchor: to the end"
rq '{"id":"mv","method":"workspace.move","params":{"workspace_id":"w99","insert_index":0}}'
eq "$RC:$(jqo .error.code)" 0:workspace_not_found "workspace.move, an error reply"
hj workspace rename "$W2" renamed; eq "$RC" 0 "workspace rename"
hj workspace report-metadata "$W2" --source coord --seq 1764512345678000 --token pr=💬 --token ci=✗ --ttl-ms 3600000; eq "$RC" 0 "workspace report-metadata"
hj workspace report-metadata "$W2" --source questions --token questions=2
hj workspace report-metadata "$W2" --source coord --seq 1764512345678001 --clear-token ci
hj workspace report-metadata "$W2" --source coord --seq 5 --token pr=old
hj workspace get "$W2"; eq "$RC:$(jqo '.result.workspace | [.label, .tokens.pr, .tokens.ci, .tokens.questions] | join(",")')" "0:renamed,💬,,❓2" "workspace get: label and tokens; an old --seq changes nothing"
hj workspace list; eq "$(jqo '.result.workspaces[] | select(.tokens | objects | has("questions")) | .workspace_id')" "$W2" "workspace list: tokens"
hj workspace close "$W2"; eq "$RC" 0 "workspace close"
hj workspace get "$W2"; eq "$RC:$OUT:$(errcode)" 1:workspace_not_found:workspace_not_found "workspace get, gone"

# ── tabs ──
hj tab create --workspace "$W1" --cwd "$B/cwd" --label two --no-focus
read -r T2 P2 num <<<"$(jqo '.result | [.tab.tab_id, .root_pane.pane_id, .tab.number] | map(tostring) | join(" ")')"
eq "$(ids "$P2" "$T2"),$num" p,t,,2 "tab create"
hj tab create --workspace "$W1" --cwd "$B/cwd" --label three --no-focus; T3=$(jqo .result.tab.tab_id)
hj tab move "$T3" 1; eq "$RC:$(tabs "$W1")" "0:$T3,$T1,$T2" "tab move: the last tab to the first place"
hj tab move "$T2" 2; eq "$RC:$(tabs "$W1")" "0:$T3,$T2,$T1" "tab move: to the middle"
hj tab move "$T2" 2; eq "$RC:$(tabs "$W1")" "0:$T3,$T2,$T1" "tab move: to its own place"
hj tab list --workspace "$W1"; eq "$(jqo '[.result.tabs[] | "\(.number)=\(.tab_id)"] | join(",")')" "1=$T3,2=$T2,3=$T1" "tab list: number is the place, also after a move"
hj tab rename "$T2" "╰── 🔨 r"; hj tab get "$T2"; eq "$RC:$(jqo '.result.tab | [.tab_id, .label] | join(",")')" "0:$T2,╰── 🔨 r" "tab rename, tab get"
hj tab close "$T3"; eq "$RC:$(tabs "$W1")" "0:$T2,$T1" "tab close"
for verb in get close; do hj tab "$verb" "$T3"; eq "$RC:$OUT" 1:tab_not_found "tab $verb, gone"; done

# ── panes ──
hj pane current --current; eq "$RC:$(jqo '.result.pane | [.pane_id, .tab_id, .workspace_id] | join(",")')" "0:$P1,$T1,$W1" "pane current"
hj pane split --pane "$P2" --direction right --ratio 0.5 --cwd "$B/cwd" --no-focus; P3=$(jqo .result.pane.pane_id); eq "$RC:$(ids "$P3")" 0:p, "pane split"
hj pane get "$P3"; eq "$RC:$(jqo '.result.pane | [.pane_id, .tab_id, .workspace_id, .cwd] | join(",")')" "0:$P3,$T2,$W1,$B/cwd" "pane get"
hj pane list --workspace "$W1"; eq "$RC:$(jqo '[.result.panes[] | select(.tab_id == "'"$T2"'") | .pane_id] | sort | join(",")')" "0:$(printf '%s\n' "$P2" "$P3" | sort | paste -sd, -)" "pane list"
hj pane rename "$P3" j9; eq "$RC" 0 "pane rename"
hj pane layout --pane "$P3"; eq "$RC:$(jqo '.result.layout | "\(.panes | length) \(.panes[0].rect | has("width"))"')" "0:2 true" "pane layout"
hj pane run "$P3" 'cat -v'; eq "$RC" 0 "pane run"
running() { hj pane process-info --pane "$1"; [[ $(jqo '.result.process_info.foreground_processes[0].name') == "$2" ]]; }   # $1=pane $2=process name
assert "$(poll running "$P3" cat && echo y)" "pane process-info: the pane's foreground process"; hj pane process-info --pane "$P3"
eq "$(jqo '.result.process_info.foreground_processes[0] | "\(.pid | type) \(.argv | join(" "))"')" "number cat -v" "pane process-info: pid, argv"
hj pane send-text "$P3" 'typed "text"'; eq "$RC" 0 "pane send-text"
hj pane send-keys "$P3" pgup up pgdn enter; eq "$RC" 0 "pane send-keys"
shows()  { hj pane read "$1" --source visible --format text; [[ $OUT == *"$2"* ]]; }   # $1=pane $2=text
assert "$(poll shows "$P3" 'typed "text"^[[5~^[[A^[[6~' && echo y)" "pane read --source visible: the text and the bytes of pgup, up, pgdn"
hj pane read "$P3" --source recent --format text --lines 120; assert "$(t grep -qF 'typed "text"' <<<"$OUT")" "pane read --source recent"
run bash -c 'source "$1"; herdr_json pane send-keys "$2" "${KEYS_ALLOWED[@]}"' _ "$CREW" "$P3"; eq "$RC:$OUT" 0: "pane send-keys: every key crew smoke allows"
hj pane send-keys "$P3" nokey; eq "$RC:$OUT" 1:invalid_key "pane send-keys, an unknown key"
hj pane close "$P3"; eq "$RC" 0 "pane close"
for verb in get close; do hj pane "$verb" "$P3"; eq "$RC:$OUT" 1:pane_not_found "pane $verb, gone"; done
hj tab close "$T2"; eq "$RC" 0 "tab close: the verbs' tab"

# ── one crew run ──
REG=$B/crewit.md; printf '%s\n' "$REGISTRY_HEAD" >"$REG"
INIT[1]=$REG R=$HOME/.omp/herdr/crewit/r1
MC=$(bash -c 'source "$1"; printf %s "$TAB_MARKER_COORD"' _ "$CREW") MR=$(bash -c 'source "$1"; printf %s "$TAB_MARKER_RUN"' _ "$CREW")
hj tab rename "$T1" proj
run "$CREW" init r1 "${INIT[@]}"
eq "$RC:$L1" "0:run=r1 workspace=$W1 coord_tab=$T1 coord_pane=$P1 dir=$R registry=$REG baseline=no-repo" "init: the pane's ids, Herdr's state home"
hj tab get "$T1"; eq "$(jqo .result.tab.label)" "${MC}🧑‍✈️ proj" "init: the caller's tab labelled"
run "$CREW" pane r1 P1 work j1 j2
eq "$RC" 0 "pane: exit"
T2=$(sed -n 's/^tab_id=//p' "$R/run.tab"); IFS=, read -r P2 P3 <<<"$(sed -n 's/^panes=//p' "$R/run.tab")"
eq "$(ids "$P2" "$P3" "$T2"):${L1#* }" "p,p,t,:number=2 panes=$P2,$P3 label=${MR}🔨 r1" "pane: a new tab, its root pane and a split"
printf 'TASK: do the thing\n' >"$B/body.md"
run "$CREW" assign r1 j1 "$P2" implementation "$B/body.md"
eq "$RC:$OUT" "0:assignment=$R/j1.assignment.md report=$R/j1.report.md model=prov/model-d" "assign"
assert "$(t grep -qF -- "- Your identity line: $W1/$T2/$P2, agent name j1." "$R/j1.assignment.md")" "assign: the identity line"
run "$CREW" start r1 j1 "$P2" implementation; eq "$RC:$L1" "0:job=j1 pane=$P2 status=idle model=prov/model-d" "start j1"
run "$CREW" start r1 j2 "$P3" implementation; eq "$RC:$L1" "0:job=j2 pane=$P3 status=idle model=prov/model-d" "start j2"
eq "$(sort -u "$B/omp.log")" "--model @implementation --thinking high --worker | TERM_PROGRAM=herdr HERDR_ENV=1" "start: omp's arguments; a pane names its multiplexer"
hj agent get j1; eq "$RC:$(jqo '.result.agent | [.name, .pane_id, .tab_id, .agent_status, (.state_change_seq | type), .agent_session.value] | join(",")')" \
  "0:j1,$P2,$T2,idle,number,$B/s/$P2.jsonl" "agent get: every field crew and chef read"
hj agent get "$P2"; eq "$RC:$(jqo .result.agent.name)" 0:j1 "agent get by pane"
hj agent list; eq "$RC:$(jqo '[.result.agents[] | "\(.name)=\(.pane_id)=\(.tab_id)=\(.agent_status)"] | sort | join(",")')" "0:j1=$P2=$T2=idle,j2=$P3=$T2=idle" "agent list"
hj pane process-info --pane "$P2"; eq "$(jqo 'first(.result.process_info.foreground_processes[] | select(.name == "omp")) | .argv[-1]')" --worker "pane process-info: omp and its arguments (chef's pane_omp)"
hj agent start j1 --kind omp --pane "$P1" --timeout 5000; eq "$RC:$OUT" 1:agent_name_taken "agent start: a name is free once in the whole server"
hj agent start j3 --kind omp --pane "$P2" --timeout 5000; eq "$RC:$OUT" 1:agent_pane_busy "agent start in a busy pane: the code crew start tries again on"
hj agent get j9; eq "$RC:$OUT" 1:agent_not_found "agent get, none"
hj agent wait j1 --until working --timeout 300; eq "$RC:$OUT" 1:timeout "agent wait: timeout"
printf 'do the thing\nand a second line\n' >"$B/prompt.txt"
run "$CREW" send r1 j1 "$B/prompt.txt"; eq "$RC:$L1" "0:job=j1 submitted=yes status=working enter=0 report=missing" "send"
run "$CREW" watch r1 j1 --until idle --timeout 20000
eq "$RC:$L1" "0:job=j1 status=done watch=idle error=- report=missing path=$R/j1.report.md" "watch --until idle: a turn that ended in a tab nobody looks at"
assert "$(t grep -qF 'and a second line' <<<"$OUT")" "watch: the agent's text"
run "$CREW" read r1 j1 --lines 40; eq "$RC" 0 "read: exit"; assert "$(t grep -qF 'do the thing' <<<"$OUT")" "read: the agent's text"
printf 'REPORT %s\n' "$R/j1.report.md" >"$B/report.txt"
run "$CREW" send r1 j1 "$B/report.txt"; eq "$RC:${L1%% report=*}" "0:job=j1 submitted=yes status=working enter=0" "send to an agent that is done"
run "$CREW" watch r1 j1 --until report --timeout 20000
eq "$RC:$(sed 's/status=[a-z]*/status=/' <<<"$L1"):$(sed -n 2p <<<"$OUT")" "0:job=j1 status= watch=report error=- report=fresh path=$R/j1.report.md:RESULT: done" "watch --until report"
hj agent wait j1 --timeout 20000
printf 'BLOCK\n' >"$B/block.txt"; run "$CREW" send r1 j1 "$B/block.txt"; eq "$RC" 0 "send: the blocking prompt"
run "$CREW" watch r1 j1 --timeout 20000; eq "$RC:${L1%% report=*}" "0:job=j1 status=blocked watch=settled error=-" "watch: blocked"
hj agent prompt j1 more; eq "$RC:$OUT" 1:agent_blocked "agent prompt, blocked"
hj agent send-keys j1 g o enter; eq "$RC" 0 "agent send-keys"
hj agent wait j1 --until idle --timeout 20000; eq "$RC:$(jqo .result.agent.agent_status)" 0:done "agent wait: the blocked turn went on and ended"
run "$CREW" status r1; hj tab list --workspace "$W1"; num=2; run "$CREW" status r1
eq "$RC:$(sed -n '2,$p' <<<"$OUT")" "0:$(printf 'j1\t%s\t%s\t%s\tdone\tworking\nj2\t%s\t%s\t%s\tidle\tprovisioned' "$P2" "$T2" "$num" "$P3" "$T2" "$num")" "status"

# ── tab_order: a tab nobody owns in front, the run tab before its coordinator's → the tree, on real moves ──
hj tab create --workspace "$W1" --cwd "$B/cwd" --label other --no-focus; T3=$(jqo .result.tab.tab_id)
hj tab move "$T2" 1; hj tab move "$T3" 1
eq "$(tabs "$W1")" "$T3,$T2,$T1" "tab_order: the order before"
tord()   { run bash -c 'source "$1"; load_run r1; tab_order' _ "$CREW"; }
tord; eq "$RC:$(cat "$TMP/stderr"):$(tabs "$W1")" "0::$T1,$T2,$T3" "tab_order: the coordinator's tab, its run tab, the other tab"
tord; eq "$RC:$(cat "$TMP/stderr"):$(tabs "$W1")" "0::$T1,$T2,$T3" "tab_order: in order, nothing moves"
# a number printed or recorded after the ordering moved its tab is the new place
hj tab move "$T2" 1; run "$CREW" label r1 "$T2" decision-needed; eq "$RC:$(cut -d' ' -f2 <<<"$L1"):$(tabs "$W1")" "0:number=2:$T1,$T2,$T3" "label: the number after the ordering"
printf '%s\n' "$REGISTRY_HEAD" >"$B/r2.md"; run "$CREW" init r2 "${INIT[@]/$REG/$B/r2.md}" --nested; run "$CREW" pane r2 P1 work k1; T5=$(sed -n 's/^tab_id=//p' "$HOME/.omp/herdr/crewit/r2/run.tab")
eq "$(cut -d' ' -f2 <<<"$L1"),$(tabs "$W1")" "number=4,$T1,$T2,$T3,$T5" "pane: a new tab is the last"
run "$CREW" label r2 "$T5" validated; eq "$RC:$(cut -d' ' -f2 <<<"$L1"):$(tabs "$W1")" "0:number=3:$T1,$T2,$T5,$T3" "label: the new tab moved before the other tab, its new number"
hj tab move "$T5" 1; run "$CREW" pane r2 P2 work k2; eq "$RC:$(cut -d' ' -f2 <<<"$L1"):$(tabs "$W1")" "0:number=2:$T1,$T5,$T2,$T3" "pane in a validated tab: relabelled and ordered, its number after that"
run "$CREW" row r2 k1 state stopped; run "$CREW" row r2 k2 state stopped; run "$CREW" cleanup r2; eq "$RC:$OUT" "0:closed=$T5 gone= skipped= failed=" "cleanup of the second run"
run "$CREW" label r1 "$T2" working

# ── cleanup; an agent that ended ──
printf 'EXIT\n' >"$B/exit.txt"; hj agent prompt j2 EXIT; eq "$RC" 0 "agent prompt"
gone()   { hj agent get "$1"; [[ $RC:$OUT == 1:agent_not_found ]]; }
assert "$(poll gone j2 && echo y)" "an agent that exits is gone"
# its name taken by an agent of another workspace: that one gets no prompt and no key
hj pane list --workspace "$W3"; P4=$(jqo '.result.panes[0].pane_id')
hj agent start j2 --kind omp --pane "$P4" --timeout 20000; eq "$RC" 0 "agent start: the name in another workspace"
hj agent get "$P4"; seq0=$(jqo '.result.agent | "\(.agent_status) \(.state_change_seq)"')
run "$CREW" send r1 j2 "$B/prompt.txt"; eq "$RC:${L1%% enter=*}" "1:error=agent_not_idle submitted=no status=gone" "send to a name that is another workspace's"
run "$CREW" stop r1 j2; eq "$RC:$L1" "1:error=agent_not_found job=j2" "stop: the same"
for words in 'prompt j2 hello' 'send-keys j2 esc' 'read j2' 'wait j2 --timeout 300'; do
  read -ra words <<<"$words"; hj agent "${words[@]}"; eq "$RC:$OUT" 1:agent_not_found "agent ${words[0]}: the same"
done
run "$CREW" status r1 j2; eq "$RC:$(sed -n 2p <<<"$OUT")" "0:$(printf 'j2\t%s\t-\t-\tgone\tprovisioned' "$P3")" "status: the job's own agent is gone, whatever another workspace names so"
sleep 1; hj agent get "$P4"; eq "$(jqo '.result.agent | "\(.agent_status) \(.state_change_seq)"')" "$seq0" "the other workspace's agent went through no turn"
hj pane read "$P4" --source recent --format text --lines 50; assert "$(t test "$(grep -cE 'do the thing|hello' <<<"$OUT" || true)" = 0)" "the other workspace's agent got no text"
run "$CREW" row r1 j2 state stopped
run "$CREW" cleanup r1; eq "$RC:$OUT" "0:closed=$T2 gone= skipped= failed=" "cleanup"
eq "$(tabs "$W1"),$(t test -e "$R/run.tab")" "$T1,$T3," "cleanup: the run's tab and its record are gone"

# ── the questions counters ──
printf '{"type":"session","id":"sid-q"}\n' >"$B/s/sid-q.jsonl"
jq -n '{items: [range(2) | {title: "blocking — q\(.)", fields: {Status: "pending"}}]}' >"$B/s/sid-q/local/questions.json"
mkdir -p "$HOME/.omp/herdr/chef"
printf '%s=%s\n' CHEF_WORKSPACE "$W1" CHEF_PANE "$P1" CHEF_SESSION_ID sid-q CHEF_SESSION_PATH "$B/s/sid-q.jsonl" REPO_ROOT - >"$HOME/.omp/herdr/chef/chef.env"
export PI_SESSION_FILE=$B/s/sid-q.jsonl
run bash "$HERE/questions-show.sh"; eq "$RC:$OUT:$(cat "$TMP/stderr")" 0:: "questions-show.sh"
hj workspace get "$W1"; eq "$(jqo .result.workspace.tokens.questions)" ❓2 "questions-show.sh: the count on the chef's workspace"
run "$CREW" log r1 hello; hj tab get "$T1"; eq "$RC:$(jqo .result.tab.label)" "0:${MC}🧑‍✈️ proj ❓2" "the count on the coordinator's tab"
run bash "$HERE/questions-clear.sh"; eq "$RC:$OUT" "0:cleared=$T1" "questions-clear.sh"
unset PI_SESSION_FILE

# ── chef init; omp's integration ──
if [[ -n $CHEF ]]; then
  rm "$HOME/.omp/herdr/chef/chef.env"
  run "$CHEF" init --session-id sid-q --session-path "$B/s/sid-q.jsonl"
  eq "$RC:$OUT:$(cat "$TMP/stderr")" "0:chef_pane=$P1 workspace=$W1 repo_root=- rebound=no:" "chef init"
  assert "$(t grep -qxF "CHEF_PANE=$P1" "$HOME/.omp/herdr/chef/chef.env")" "chef init: Herdr's state home"
  hj workspace list; eq "$(jqo '.result.workspaces[0] | [.workspace_id, .label] | join(",")')" "$W1,chef" "chef init: its workspace first, named chef"
  hj tab get "$T1"; eq "$(jqo .result.tab.label)" "${MC}🧑‍🍳 chef" "chef init: its tab"
fi
run herdr integration install omp; eq "$RC" 0 "integration install omp"
EXT=$HOME/.omp/agent/extensions/herdr-omp-agent-state.ts
assert "$(t test -f "$EXT")" "integration install omp: the extension under the private HOME"
if type -P bun >/dev/null; then run bun build --no-bundle "$EXT"; eq "$RC" 0 "integration install omp: bun reads the extension"; else echo 'skip: bun not found'; fi

# ── the end: the server stops; nothing left, nothing outside ──
herdr server stop >/dev/null
for _ in {1..100}; do kill -0 "$SERVER_PID" 2>/dev/null || break; sleep 0.1; done
assert "$(kill -0 "$SERVER_PID" 2>/dev/null || echo y)" "server stop: the server ended"; SERVER_PID=''
poll eval '! pgrep -f "$B/" >/dev/null' || { echo "FAIL: processes of the private server are left: $(pgrep -fl "$B/")"; exit 1; }
assert "$(t test ! -e "$B/refused.log")" "no call named another server: $(cat "$B/refused.log" 2>/dev/null)"
assert "$(t test ! -e "$B/rex.log")" "no rex call on Herdr: $(cat "$B/rex.log" 2>/dev/null)"
eq "$([[ -e $USER_CONFIG ]] && echo present || echo absent)" "$USER_CONFIG_BEFORE" "the user's $USER_CONFIG"
echo ok
