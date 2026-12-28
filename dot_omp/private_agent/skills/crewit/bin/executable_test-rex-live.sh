#!/usr/bin/env bash
# End-to-end check of chef and crew under CREWIT_MULTIPLEXER=rex on a PRIVATE Rex server that loads the Rex config module crewit.lua.
# Never the user's server, socket or ~/.config/rex; never herdr; never a real omp; no Git write (no chef open, close or recover).
# shellcheck disable=SC2016   # single-quoted jq filters and the fake omp's script: their $… are expanded later
set -euo pipefail
export LC_ALL=en_US.UTF-8
unset TERM_PROGRAM PI_SESSION_FILE HERDR_ENV HERDR_PANE_ID CREWIT_HOME   # crew plays Rex, whatever pane and omp session this suite runs in
HERE=$(cd "$(dirname "$0")" && pwd)
REX_BIN_DIR="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"
[[ -x $REX_BIN_DIR/rex ]] || { echo 'skip: rex not found'; exit 0; }
CREW=$HERE/crew
mark() { env -u CREWIT_MULTIPLEXER -u REX_BLOCK -u REX_SERVER bash -c 'source "$1" && printf %s "${!2}"' _ "$CREW" "$1"; }   # crew's constant $1, sourced off Rex
MC=$(mark TAB_MARKER_COORD) MR=$(mark TAB_MARKER_RUN)
CHEF=$(cd "$HERE/../../chef/bin" && pwd -P)/chef
MODULE_SRC=$HERE/../../../../config/rex/crewit.lua   # the dev copy's module; after install ${XDG_CONFIG_HOME:-$HOME/.config}/rex/crewit.lua
[[ -f $MODULE_SRC ]] || MODULE_SRC=${XDG_CONFIG_HOME:-$HOME/.config}/rex/crewit.lua
INIT_LINE='local ok, err = pcall(require, "crewit"); if not ok then rex.log("error", "crewit: " .. tostring(err)) end'   # §2.6, the one install line

TMP=$(cd "$(mktemp -d)" && pwd -P)   # physical: Rex reports physical cwds
SERVER_PID=''
trap 'if [[ -n $SERVER_PID ]]; then
        "$REX_BIN_DIR/rex" --autostart=false -S "unix://$TMP/server.sock" server stop >/dev/null 2>&1 || kill "$SERVER_PID" 2>/dev/null || true
        for _ in {1..50}; do kill -0 "$SERVER_PID" 2>/dev/null || break; sleep 0.1; done
        kill -KILL "$SERVER_PID" 2>/dev/null || true
      fi
      for _ in {1..25}; do chmod -R u+w "$TMP" 2>/dev/null; rm -rf "$TMP" 2>/dev/null; [[ -e $TMP ]] || break; sleep 0.2; done' EXIT   # block shells end after the server: retry
mkdir -p "$TMP/bin" "$TMP/fake" "$TMP/h/.omp/agent" "$TMP/cfg" "$TMP/state" "$TMP/cwd" "$TMP/side"
cp "$MODULE_SRC" "$TMP/cfg/crewit.lua"
printf '%s\n' "$INIT_LINE" >"$TMP/cfg/init.lua"
MODULE=$TMP/cfg/crewit.lua   # rex_module: the directory of REX_CONFIG
printf 'modelRoles:\n  default: prov/model-d:high\n  implementation: "@default"\n' >"$TMP/h/.omp/agent/config.yml"
# a block's shell is `login -flp <user>` (observed): HOME is the account's, the server's environment is kept. ZDOTDIR (below) makes
# zsh read this .zshrc instead of the account's, so the fakes in $TMP/bin win over a real omp
printf 'export PATH=%q:$PATH\nunset HISTFILE\n' "$TMP/bin" >"$TMP/h/.zshrc"

# rex for crew, chef and this script: refuses any server but the private one; logs every `rex do` to do.log
{ printf '#!/usr/bin/env bash\nTMP=%q REX_BIN_DIR=%q\n' "$TMP" "$REX_BIN_DIR"
  cat <<'EOF'
[[ ${REX_SERVER:-} == "unix://$TMP/server.sock" ]] || { printf '%s\n' "$*" >>"$TMP/rex-refused.log"; exit 97; }
[[ ${1:-} != --autostart=false || ${2:-} != do ]] || printf '%s\n' "${*:3}" >>"$TMP/do.log"
exec "$REX_BIN_DIR/rex" "$@"
EOF
} >"$TMP/bin/rex"
# herdr and nc must never run on Rex; git: never a repository (baseline=no-repo, no Git write)
printf '#!/bin/sh\necho "${0##*/} $*" >>%q/herdr.log; exit 1\n' "$TMP" >"$TMP/bin/herdr"
cp "$TMP/bin/herdr" "$TMP/bin/nc"
printf '#!/bin/sh\nexit 1\n' >"$TMP/bin/git"
# fake omp (§11): a copy of Homebrew bash, so Rex reports the process name omp; a copy of /bin/bash is killed
cp "$(readlink -f /opt/homebrew/bin/bash)" "$TMP/fake/omp"
printf '#!/bin/sh\nexec %q %q "$@"\n' "$TMP/fake/omp" "$TMP/fake-omp.sh" >"$TMP/bin/omp"
cat >"$TMP/fake-omp.sh" <<'EOF'
# fake omp: logs its arguments and env words; reports idle; per input burst working 1.5 s, then idle
# (a burst holding BLOCK: then blocked until the next burst; EXIT: working 1 s, then it exits)
echo "$* | $(env | grep -E '^(HERDR_|CREWIT_|CHEF_HOME=|REX_SERVER=)' | sort | tr '\n' ' ')" >>"${BASH_SOURCE[0]%/*}/omp.log"
printf '\033]7501;state=idle:app=omp\033\\'
while IFS= read -r line; do
  while IFS= read -r -t 0.2 more; do line+=$more; done
  printf '\033]7501;state=working:app=omp\033\\'
  case $line in *EXIT*) sleep 1; exit 0;; esac
  sleep 1.5
  case $line in *BLOCK*) printf '\033]7501;state=blocked:app=omp\033\\';; *) printf '\033]7501;state=idle:app=omp\033\\';; esac
done
EOF
chmod +x "$TMP/bin/"* "$TMP/fake/omp"

unset HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_BIN_PATH CREWIT_HOME CHEF_HOME REX_BLOCK XDG_CONFIG_HOME WORKSPACE PI_SESSION_FILE
export PATH=$TMP/bin:$REX_BIN_DIR:$PATH HOME=$TMP/h CREWIT_MULTIPLEXER=rex REX_SERVER=unix://$TMP/server.sock REX_CONFIG=$TMP/cfg/init.lua

# the private server: a clean environment, so no block inherits HERDR_* or the caller's PATH; ZDOTDIR: the test's .zshrc.
# --restore=true: the restart below (kill -9) brings back the same sessions, windows, blocks and labels
env -i HOME="$TMP/h" ZDOTDIR="$TMP/h" TERM=xterm-256color PATH="$TMP/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$REX_BIN_DIR/rex" server run \
  --listen "unix://$TMP/server.sock" --state-dir "$TMP/state" --restore=true --config "$TMP/cfg/init.lua" >"$TMP/server.log" 2>&1 &
SERVER_PID=$!

last()   { printf '  last stdout: %s\n  last stderr: %s\n' "${OUT:-}" "$(cat "$TMP/stderr" 2>/dev/null)"; }
assert() { [[ $1 ]] || { echo "FAIL: $2"; last; exit 1; }; }
t()      { "$@" >/dev/null 2>&1 && echo y || true; }                     # command succeeded → non-empty
eq()     { [[ $1 == "$2" ]] || { printf 'FAIL: %s\n  got:  %s\n  want: %s\n' "$3" "$1" "$2"; last; exit 1; }; }
rex()    { command rex --autostart=false "$@"; }                         # as rex.sh: a missing server is an error, never started here
run()    { RC=0; OUT=$("$@" 2>"$TMP/stderr") || RC=$?; L1=${OUT%%$'\n'*}; }   # $1=crew or chef, rest=its arguments
hj()     { RC=0; OUT=$(bash -c 'c=$1; shift; source "$c"; herdr_json "$@"' _ "$CREW" "$@" 2>"$TMP/stderr") || RC=$?; }   # herdr_json of a sourced crew, as chef calls it
rq()     { RC=0; OUT=$(printf '%s\n' "$1" | bash -c 'source "$1"; rex_request' _ "$CREW" 2>"$TMP/stderr") || RC=$?; }  # rex_request: the request line chef sends for sidebar sort and workspace move
jqo()    { jq -r "$1" <<<"$OUT"; }                                       # $1=jq filter over the last answer
label()  { rex block inspect "$1" --json | jq -r .block.label; }          # $1=pane id → its block label (the agent name)
ID='^(block|window|session):[0-9a-f-]{36}$'

for _ in {1..100}; do rex ls -q >/dev/null 2>&1 && break; sleep 0.1; done
assert "$(t rex ls -q)" "private server up: $(tail -n 3 "$TMP/server.log")"
eq "$(rex actions | grep -c 'crewit: ' || true)" 31 "module loaded: 31 actions"
eq "$(rex config check | grep -c '^  omp (crewit.lua:[0-9]*)$' || true)" 1 "config check: the omp resume rule of crewit.lua"

# sessions: W1 the crew coordinator's (P1 = REX_BLOCK of crew), W3 the relay-only project's (P4), W4 the chef's (P5), created in this order
new_session() { rex new "$1" -c "$2" --json | jq -r '[.session_id, .initial_windows[0].window_id, .initial_windows[0].block_ids[0]] | @tsv'; }   # rex new: $1=label $2=cwd
IFS=$'\t' read -r W1 T1 P1 < <(new_session proj "$TMP/cwd")
IFS=$'\t' read -r W3 _ P4 < <(new_session side "$TMP/side")
IFS=$'\t' read -r W4 _ P5 < <(new_session chef "$TMP/cwd")
for id in "$W1" "$T1" "$P1" "$W3" "$P4" "$W4" "$P5"; do [[ $id =~ $ID ]] || { echo "FAIL: rex new: id $id"; exit 1; }; done

# ── guard, before the first agent start: a block resolves omp to the fake and holds no HERDR_* ──
rex send -b "$P1" "command -v omp >'$TMP/which.out'; env >'$TMP/block.env'"$'\r'
for _ in {1..100}; do [[ -s $TMP/block.env ]] && break; sleep 0.1; done
eq "$(cat "$TMP/which.out" 2>/dev/null)" "$TMP/bin/omp" "guard: omp in a block is the fake"
eq "$(grep -c '^HERDR_' "$TMP/block.env" || true)" 0 "no block inherits HERDR_*"
assert "$(t grep -qx "REX_BLOCK=$P1" "$TMP/block.env")" "a block knows its REX_BLOCK"

# ── crew: gate, init (ids, state home, HERDR_* in the caller changes nothing) ──
REG=$TMP/crewit.md; printf '# crewit registry\n\n## Decisions & incidents\n' >"$REG"
cd "$TMP/cwd"
R=$HOME/.omp/rex/crewit/r1
INIT=(--registry "$REG" --session-id unavailable --session-path unavailable)
for rb in '' block:00000000-0000-4000-8000-000000000000; do
  REX_BLOCK=$rb run "$CREW" init r0 "${INIT[@]}"
  eq "$RC:$OUT" 1:error=not_in_rex "init, REX_BLOCK='$rb': error=not_in_rex"
done
export REX_BLOCK=$P1
L0=$(rex window inspect "$T1" --json | jq -r .label)   # the window's own label: crew init only puts TAB_MARKER_COORD 🧑‍✈️ before it (no chef project yet)
run "$CREW" init r1 "${INIT[@]}"
eq "$RC:$L1" "0:run=r1 workspace=$W1 coord_tab=$T1 coord_pane=$P1 dir=$R registry=$REG baseline=no-repo" "init: Rex ids, Rex state home"
eq "$(rex window inspect "$T1" --json | jq -r .label)" "${MC}🧑‍✈️ $L0" "init: caller's window labelled TAB_MARKER_COORD 🧑‍✈️ <its label>"
HERDR_ENV=1 HERDR_PANE_ID=w1:p1 HERDR_TAB_ID=w1:t1 HERDR_WORKSPACE_ID=w1 run "$CREW" init r2 "${INIT[@]}" --nested
eq "$RC:$L1" "0:run=r2 workspace=$W1 coord_tab=$T1 coord_pane=$P1 dir=$HOME/.omp/rex/crewit/r2 registry=$REG baseline=no-repo" "init: HERDR_* in the caller change nothing"

# ── questions: the counter on the coordinator's window, from the calling session's ledger; questions-clear.sh ──
QL=$TMP/s/sid-q/local/questions.json; mkdir -p "${QL%/*}"
ledger() { jq -n --argjson n "$1" '{items: [range($n) | {title: "blocking — q\(.)", fields: {Status: "pending"}}]}' >"$QL"; }   # $1 open blocking questions
tl1()    { rex window inspect "$T1" --json | jq -r .label; }                                                                    # the label Rex holds for T1
B="${MC}🧑‍✈️ "; LONG=$B$(printf '%*s' $((125 - $(jq -rn --arg l "$B" '$l | length'))) '' | tr ' ' x)   # 125 characters: " ❓9" fits Rex's 128, " ❓10" does not
ledger 2; PI_SESSION_FILE=$TMP/s/sid-q.jsonl run "$CREW" status r1
eq "$RC:$(tl1)" "0:${MC}🧑‍✈️ $L0 ❓2" "questions: the count shows on the coordinator's window"
run "$CREW" status r1
eq "$RC:$(tl1)" "0:${MC}🧑‍✈️ $L0 ❓2" "questions: a command no omp session runs leaves the window alone"
rm "$QL"; PI_SESSION_FILE=$TMP/s/sid-q.jsonl run "$CREW" status r1
eq "$RC:$(tl1)" "0:${MC}🧑‍✈️ $L0" "questions: the ledger archived, the counter goes"
hj tab rename "$T1" "$LONG"
eq "$RC" 0 "questions: a counter that fits a long label"
ledger 9; PI_SESSION_FILE=$TMP/s/sid-q.jsonl run "$CREW" status r1
eq "$RC:$(tl1)" "0:$LONG ❓9" "questions: a counter that fits a long label"
ledger 10; PI_SESSION_FILE=$TMP/s/sid-q.jsonl run "$CREW" status r1
eq "$RC:$(tl1):$(tail -n 1 "$TMP/stderr")" "0:$LONG:warn: questions not shown: rex_error" "questions: a counter Rex refuses leaves the label without one, never the old number"
hj tab rename "$T1" "${MC}🧑‍✈️ $L0"
eq "$RC" 0 "questions: shown again"
ledger 2; PI_SESSION_FILE=$TMP/s/sid-q.jsonl run "$CREW" status r1
eq "$RC:$(tl1)" "0:${MC}🧑‍✈️ $L0 ❓2" "questions: shown again"
run bash "$HERE/questions-clear.sh"
eq "$RC:$OUT:$(tl1)" "0:cleared=$T1:${MC}🧑‍✈️ $L0" "questions-clear.sh: the counter goes, the name stays"
run bash "$HERE/questions-clear.sh"
eq "$RC:$OUT:$(tl1)" "0::${MC}🧑‍✈️ $L0" "questions-clear.sh: a second run clears nothing"

# ── crew pane: a new window, its root pane and one split ──
run "$CREW" pane r1 P1 work j1 j2
eq "$RC" 0 "pane: exit"
read -r T2 P2 P3 < <(sed -nE "s/^tab_id=([^ ]+) number=2 panes=([^,]+),([^ ]+) label=${MR}🔨 r1\$/\\1 \\2 \\3/p" <<<"$L1")
for id in "${T2:-}" "${P2:-}" "${P3:-}"; do [[ $id =~ $ID ]] || { echo "FAIL: pane: line $L1"; exit 1; }; done
eq "$(rex window inspect "$T2" --json | jq -r .label)" "${MR}🔨 r1" "pane: window created and labelled"
rex window move "$T2" --index 1 >/dev/null; hj tab move "$T1" 1
eq "$RC:$(rex window ls -s "$W1" --json | jq -c '[.windows[].window_id]')" "0:$(jq -cn --arg a "$T1" --arg b "$T2" '[$a, $b]')" "tab move: rex window move by window id puts the coordinator's window first"
eq "$(rex block ls -s "$W1" --json | jq -c --arg t "$T2" '[.blocks[] | select(.window_id == $t) | .block_id] | sort')" "$(jq -cn --arg a "$P2" --arg b "$P3" '[$a, $b] | sort')" "pane: the window holds the root pane and the split"

# ── crew start: agents named after their jobs, idle, started with the Rex env words ──
run "$CREW" start r1 j1 "$P2" implementation
eq "$RC:$L1" "0:job=j1 pane=$P2 status=idle model=prov/model-d" "start j1"
run "$CREW" start r1 j2 "$P3" implementation
eq "$RC:$L1" "0:job=j2 pane=$P3 status=idle model=prov/model-d" "start j2"
eq "$(label "$P2"),$(label "$P3")" j1,j2 "start: block labels are the job names"
WORDS="CREWIT_HOME=$HOME/.omp/rex/crewit CREWIT_MULTIPLEXER=rex REX_SERVER=$REX_SERVER "
eq "$(sort -u "$TMP/omp.log")" "--model @implementation --thinking high --worker | $WORDS" "start: omp args and env words; no HERDR_*"

# ── prompt and the waits: working, idle, timeout, blocked, gone ──
printf 'do the thing\n' >"$TMP/prompt.txt"
run "$CREW" send r1 j1 "$TMP/prompt.txt"
eq "$RC:$L1" "0:job=j1 submitted=yes status=working enter=0 report=missing" "send: submitted, working"
run "$CREW" watch r1 j1 --until idle --timeout 20000
eq "$RC:$L1" "0:job=j1 status=idle watch=idle error=- report=missing path=$R/j1.report.md" "watch --until idle"
eq "$(sed -n 2p <<<"$OUT")" '--- agent read 120 ---' "watch: agent read follows"
assert "$(t grep -q 'do the thing' <<<"$OUT")" "watch: agent read shows the prompt"
run "$CREW" read r1 j1 --lines 40
eq "$RC" 0 "read: exit"
assert "$(t grep -q 'do the thing' <<<"$OUT")" "read: shows the prompt"
hj agent wait j1 --until working --timeout 1000
eq "$RC:$OUT" 1:timeout "agent wait: timeout"
hj agent prompt j1 again
eq "$RC:$OUT" '0:{"result":{}}' "agent prompt by name"
run "$CREW" watch r1 j1 --transition --timeout 20000
eq "$RC:${L1%% report=*}" "0:job=j1 status=idle watch=transition error=-" "watch --transition: working, then settled"
printf 'BLOCK now\n' >"$TMP/block.txt"
run "$CREW" send r1 j1 "$TMP/block.txt"
eq "$RC:${L1%% report=*}" "0:job=j1 submitted=yes status=working enter=0" "send: the blocking prompt"
run "$CREW" watch r1 j1 --timeout 20000
eq "$RC:${L1%% report=*}" "0:job=j1 status=blocked watch=settled error=-" "watch: blocked"
run "$CREW" send r1 j1 "$TMP/prompt.txt"
eq "$RC:${L1%% enter=*}" "1:error=agent_not_idle submitted=no status=blocked" "send to a blocked agent: refused"
hj agent prompt j1 again
eq "$RC:$OUT" 1:agent_blocked "agent prompt, blocked: agent_blocked"
hj pane send-text "$P2" $'go\r'
eq "$RC:$OUT" '0:{"result":{}}' "pane send-text"
run "$CREW" watch r1 j1 --until idle --timeout 20000
eq "$RC:${L1%% report=*}" "0:job=j1 status=idle watch=idle error=-" "watch: idle again after the send-text"
printf 'EXIT now\n' >"$TMP/exit.txt"
run "$CREW" send r1 j2 "$TMP/exit.txt"
eq "$RC:${L1%% report=*}" "0:job=j2 submitted=yes status=working enter=0" "send: the exiting prompt"
run "$CREW" watch r1 j2 --timeout 20000
eq "$RC:${L1%% report=*}" "1:error=agent_not_found job=j2 status=gone watch=error error=agent_not_found" "watch: gone"

# ── status, stop ──
run "$CREW" status r1
eq "$RC:$(sed -n 2,3p <<<"$OUT" | paste -sd'|' -)" "0:j1	$P2	$T2	2	idle	working|j2	$P3	-	-	gone	working" "status: rows"
run "$CREW" stop r1 j1
eq "$RC:$L1" "0:job=j1 status=idle" "stop: esc"

# ── the actions no Git-free chef/crew command reaches, called through herdr_json; shapes of §4.2, codes of §4.3 ──
hj agent get "$P2"
eq "$RC:$(jqo '.result.agent | [.name, .pane_id, .tab_id, .workspace_id, .agent_status] | join(",")')" "0:j1,$P2,$T2,$W1,idle" "agent get: AGENT"
assert "$(jqo '.result.agent.state_change_seq | tostring | test("^[0-9]{15}$") // empty')" "agent get: state_change_seq, 15 digits"
hj agent get nobody
eq "$RC:$OUT" 1:agent_not_found "agent get: agent_not_found"
hj agent list
eq "$RC:$(jq -r --arg p "$P2" '[.result.agents[] | select(.pane_id == $p) | .name] | join(",")' <<<"$OUT")" 0:j1 "agent list"
hj pane process-info --pane "$P2"
eq "$RC:$(jq -r --arg p "$P2" '.result.process_info | select(.pane_id == $p) | [.foreground_processes[] | select(.name == "omp") | .argv[0]] | first' <<<"$OUT")" \
  "0:$TMP/fake/omp $TMP/fake-omp.sh --model @implementation --thinking high --worker" "pane process-info: the omp's ps line"
hj pane read "$P2" --source recent --format text --lines 5
eq "$RC:$(wc -l <<<"$OUT" | tr -d ' ')" 0:5 "pane read recent --lines 5: five lines"
hj pane read "$P2" --source visible --format text
eq "$RC" 0 "pane read visible: exit"
assert "$(t grep -q -- '--worker' <<<"$OUT")" "pane read visible: the screen"
hj pane layout --pane "$P2"
eq "$RC:$(jqo .result.layout.window_id)" "0:$T2" "pane layout: the pane's window"
hj tab get "$T2"
eq "$RC:$(jq -cS . <<<"$OUT")" "0:$(jq -cnS --arg t "$T2" --arg l "${MR}🔨 r1" '{result: {tab: {tab_id: $t, number: 2, label: $l}}}')" "tab get"
hj workspace create --cwd "$TMP/cwd" --label extra --no-focus
eq "$RC" 0 "workspace create: exit"
read -r W5 T5 P7 < <(jqo '[.result.workspace.workspace_id, .result.tab.tab_id, .result.root_pane.pane_id] | join(" ")')
for id in "${W5:-}" "${T5:-}" "${P7:-}"; do [[ $id =~ $ID ]] || { echo "FAIL: workspace create: $OUT"; exit 1; }; done
hj workspace get "$W5"
eq "$RC:$(jqo '.result.workspace | [.workspace_id, .label] | join(",")')" "0:$W5,extra" "workspace get"
hj pane split --pane "$P7" --direction right --ratio 0.5 --cwd "$TMP/cwd" --no-focus
P8=$(jqo '.result.pane.pane_id // ""')
eq "$RC:$([[ $P8 =~ $ID ]] && echo id)" 0:id "pane split"
hj pane get "$P8"
eq "$RC:$(jqo '.result.pane | [.pane_id, .tab_id, .workspace_id] | join(",")')" "0:$P8,$T5,$W5" "pane get"
hj pane close "$P8"
eq "$RC:$OUT" '0:{"result":{}}' "pane close"
hj pane get "$P8"
eq "$RC:$OUT" 1:pane_not_found "pane get, closed: pane_not_found"
hj workspace report-metadata "$W5" --source coord --seq 1 --token coordinator_state_icon=✅
eq "$RC:$(jq -r .label "$HOME/.omp/rex/workspaces/${W5#session:}.json")" 0:extra "report-metadata: the store file holds the plain label"
hj workspace close "$W5"
eq "$RC:$OUT" '0:{"result":{}}' "workspace close"
assert "$(t test ! -e "$HOME/.omp/rex/workspaces/${W5#session:}.json")" "workspace close: the store file removed"
hj workspace get "$W5"
eq "$RC:$OUT" 1:workspace_not_found "workspace get, closed: workspace_not_found"
# registered by name, the two waiting actions refuse: no rex.wait outside the script form (§2.6)
for a in agent_wait agent_start; do
  eq "$(rex 'do' "$a" --args - <<<'{"target":"j1","name":"j1","pane":"x","timeout":1,"command":"x","states":["idle"]}' | jq -r .error.code)" rex_error "$a by name: rex_error"
done

# ── crew cleanup: the run window closes ──
run "$CREW" row r1 j2 state stopped
eq "$RC:$L1" "0:job=j2 changed=state" "row: j2 stopped"
run "$CREW" cleanup r1
eq "$RC:$L1" "0:closed=$T2 gone= skipped= failed=" "cleanup: run window closed"
hj tab get "$T2"
eq "$RC:$OUT" 1:tab_not_found "tab get, closed: tab_not_found"

# ── chef (Git-free): init, workspaces, adopt --relay-only, relay, status ──
REX_BLOCK=$P5 run "$CHEF" init --session-id unavailable --session-path unavailable
eq "$RC:$L1" "0:chef_pane=$P5 workspace=$W4 repo_root=- rebound=no" "chef init: line"
eq "$(rex ls --json | jq -r '.sessions[0] | [.session_id, .label] | join(",")')" "$W4,chef" "chef init: session first, label chef"
eq "$(rex block ls -s "$W4" --json | jq -r '[.blocks[].block_id] | join(",")')" "$P5" "chef init: no status pane"
hj pane split --pane "$P5" --direction right --ratio 0.5 --cwd "$TMP/cwd" --no-focus
P6=$(jqo '.result.pane.pane_id // ""')
[[ $P6 =~ $ID ]] || { echo "FAIL: pane split: id $P6"; exit 1; }
hj pane run "$P6" "sleep 1"
eq "$RC:$OUT" '0:{"result":{}}' "pane run"
REX_BLOCK=$P5 run "$CHEF" workspaces
eq "$RC:$(sed -n 2p <<<"$OUT")" "0:1	$W4	chef	-	chef" "chef workspaces"
rq "$(jq -cn --arg a "$W3" --arg b "$W1" '{id: "sort", method: "workspace.move_block", params: {workspace_ids: [$a], before_workspace_id: $b}}')"
eq "$RC:$OUT" '0:{"id":"sort","result":{}}' "workspace.move_block: reply"
eq "$(rex ls --json | jq -c '[.sessions[].session_id]')" "$(jq -cn --arg a "$W4" --arg b "$W3" --arg c "$W1" '[$a, $b, $c]')" "workspace.move_block: order"
hj agent start coord-side --kind omp --pane "$P4" --timeout 30000
eq "$RC:$OUT" '0:{"result":{}}' "agent start in the relay-only workspace"
REX_BLOCK=$P1 run "$CHEF" adopt side --workspace "$W3" --relay-only
eq "$RC:$(cat "$TMP/stderr")" "2:caller pane $P1 is not an owner of this operation" "adopt from another pane: not an owner"
REX_BLOCK=$P5 run "$CHEF" adopt side --workspace "$W3" --relay-only
eq "$RC:$L1" "0:project=side workspace=$W3 pane=$P4 cwd=$TMP/side branch=- linked=false session=unavailable run=-" "adopt --relay-only: the lone agent"
printf 'please look\n' >"$TMP/relay.md"
REX_BLOCK=$P5 run "$CHEF" relay send side --file "$TMP/relay.md"
eq "$RC:$L1" "0:relay=side-r1 project=side state=sent agent=idle blocked_by=-" "relay send: sent"
hj agent wait "$P4" --until idle --timeout 20000
eq "$RC" 0 "relay: the agent took it and is idle again"
REX_BLOCK=$P5 run "$CHEF" status
eq "$RC:$(sed -n 2p <<<"$OUT")" "0:side	relay-only	2:$W3	idle	-	-	-	-	-	-	-	-	-	-" "chef status: row, '-' for icon (attention), pr, ci"
# a cross-session agent wait (REX_BLOCK names W1, the agent is in W3) wakes on the block event, not on its 1 s look:
# working starts about 0.2 s after the Enter; a woken wait returns well under 0.8 s, a 1 s look exceeds it in about 2 of 5 tries
for _ in 1 2 3; do
  ( REX_BLOCK=$P1 bash -c 'c=$1; shift; source "$c"; herdr_json "$@"' _ "$CREW" agent wait "$P4" --until working --timeout 10000 >"$TMP/woke.out" 2>&1
    printf '%s\n' "${EPOCHREALTIME/./}" >"$TMP/woke" ) &
  sleep 0.5   # the wait is armed
  hj agent prompt "$P4" ping
  eq "$RC:$OUT" '0:{"result":{}}' "cross-session agent prompt"
  t0=${EPOCHREALTIME/./}
  wait "$!"
  eq "$(jq -r .result.agent.agent_status "$TMP/woke.out")" working "cross-session agent wait: working"
  ms=$((($(<"$TMP/woke") - t0) / 1000))
  eq "$((ms < 800))" 1 "cross-session agent wait woke $ms ms after the prompt (≥ 800 ms: the 1 s look, no event)"
  hj agent wait "$P4" --until idle --timeout 10000
  eq "$RC" 0 "cross-session agent wait: idle again"
done

# ── workspace metadata (§2.8): the tokens, the one session label "<icon> · <label>", chef status attention, plain labels in chef ──
hj workspace report-metadata "$W3" --source coord --seq 100 --token coordinator_state_icon=🧠 --token pr=💬
eq "$RC:$OUT" '0:{"result":{}}' "report-metadata: result"
eq "$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "🧠 · side" "report: the session label is <icon> · <label>"
hj workspace get "$W3"
eq "$RC:$(jqo '.result.workspace | [.label, .tokens.coordinator_state_icon, .tokens.pr] | join(",")')" "0:side,🧠,💬" "workspace get: the plain label and the tokens"
seq=100
for att in '❓ blocked' '🔴 error' '🟡 retry'; do
  read -r icon att <<<"$att"; seq=$((seq + 100))
  hj workspace report-metadata "$W3" --source coord --seq "$seq" --token "coordinator_state_icon=$icon"
  eq "$RC:$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "0:$icon · side" "report $icon: the session label"
  REX_BLOCK=$P5 run "$CHEF" status
  eq "$RC:$(awk -F'\t' '$1 == "side" { print $5 "," $9 }' <<<"$OUT")" "0:$att,💬" "chef status: attention=$att for $icon, pr from the tokens"
done
hj workspace report-metadata "$W3" --source coord --seq 350 --token coordinator_state_icon=✅
eq "$RC:$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "0:🟡 · side" "a stale --seq is ignored"
hj workspace report-metadata "$W3" --source coord --seq 1000 --token coordinator_state_icon=❓
eq "$RC:$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "0:❓ · side" "a longer --seq is newer (decimal strings)"
hj workspace rename "$W3" "balance bug"
eq "$RC:$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "0:❓ · balance bug" "workspace rename during a token: the emoji stays"
hj workspace list
eq "$RC:$(jq -r --arg w "$W3" '.result.workspaces[] | select(.workspace_id == $w) | [.label, .tokens.coordinator_state_icon] | join(",")' <<<"$OUT")" "0:balance bug,❓" "workspace list: the plain label and the token"
REX_BLOCK=$P5 run "$CHEF" workspaces
eq "$RC:$(awk -F'\t' -v w="$W3" '$2 == w { print $3 }' <<<"$OUT")" "0:balance bug" "chef workspaces: the plain label"
rex session rename "$W3" "side two"
hj workspace list
eq "$RC:$(jq -r --arg w "$W3" '.result.workspaces[] | select(.workspace_id == $w) | .label' <<<"$OUT")" "0:side two" "a rename made in Rex is the new plain label"
eq "$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "❓ · side two" "a rename made in Rex: the emoji comes back"
hj workspace report-metadata "$W3" --source coord --seq 1100 --token coordinator_state_icon=🔴 --ttl-ms 1000
eq "$RC:$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "0:🔴 · side two" "report with --ttl-ms: shown"
sleep 2.1
hj workspace list
eq "$RC:$(jq -r --arg w "$W3" '.result.workspaces[] | select(.workspace_id == $w) | .tokens.coordinator_state_icon // "-"' <<<"$OUT")" "0:-" "--ttl-ms: the token expired"
eq "$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "side two" "--ttl-ms: the label is plain again"
REX_BLOCK=$P5 run "$CHEF" status
eq "$RC:$(awk -F'\t' '$1 == "side" { print $5 }' <<<"$OUT")" "0:-" "chef status: attention '-' without an icon"
hj workspace report-metadata "$W3" --source coord --seq 1200 --token coordinator_state_icon=✅
hj workspace report-metadata "$W3" --source coord --seq 1300 --clear-token coordinator_state_icon
eq "$RC:$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "0:side two" "--clear-token: the label is plain"
# ── questions on the session label: the token questions; questions-show.sh for the chef. REX_BLOCK is P1 here: every read below is made from another session ──
sl() { rex ls --json | jq -r --arg w "$1" '.sessions[] | select(.session_id == $w) | .label'; }   # $1=session → its line in the session list
hj workspace report-metadata "$W3" --source questions --token questions=2
eq "$RC:$(sl "$W3")" "0:side two ❓2" "questions token: the session label ends in the count"
hj workspace report-metadata "$W3" --source coord --seq 1400 --token coordinator_state_icon=🧠
eq "$RC:$(sl "$W3")" "0:🧠 · side two ❓2" "questions token: behind the state emoji and the label"
hj workspace list
eq "$RC:$(jq -c --arg w "$W3" '.result.workspaces[] | select(.workspace_id == $w) | [.label, .tokens.questions]' <<<"$OUT")" '0:["side two","2"]' "questions token: the plain label holds no count"
hj workspace report-metadata "$W3" --source questions --token questions=0
eq "$RC:$(sl "$W3")" "0:🧠 · side two" "questions token: 0 shows nothing"
hj workspace report-metadata "$W3" --source questions --token questions=3
hj workspace report-metadata "$W3" --source questions --clear-token questions
hj workspace report-metadata "$W3" --source coord --seq 1500 --clear-token coordinator_state_icon
eq "$RC:$(sl "$W3")" "0:side two" "questions token: cleared, the label is plain"
QC=$TMP/qchef; mkdir -p "$QC"; printf '%s=%q\n' CHEF_WORKSPACE "$W4" CHEF_PANE "$P5" CHEF_SESSION_ID sid-q CHEF_SESSION_PATH "$TMP/s/sid-q.jsonl" >"$QC/chef.env"
qs() { RC=0; OUT=$(CHEF_HOME=$QC REX_BLOCK=$1 PI_SESSION_FILE=$2 bash "$HERE/questions-show.sh" 2>"$TMP/stderr") || RC=$?; }   # $1=the calling pane $2=its session file
ledger 2; qs "$P5" "$TMP/s/sid-q.jsonl"
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(sl "$W4")" "0:::chef ❓2" "questions-show.sh: the chef's count on its line of the session list, seen from another session"
hj workspace report-metadata "$W3" --source questions --token questions=5   # W3 as a former chef's workspace that survives and still shows its count
qs "$P6" "$TMP/s/none.jsonl"
eq "$RC:$(cat "$TMP/stderr"):$(sl "$W4"):$(sl "$W3")" "0:warn: questions not shown: not_chef_pane:chef ❓2:side two ❓5" "questions-show.sh: a sibling pane of the chef's window with no ledger leaves every count"
qs "$P5" "$TMP/s/none.jsonl"
eq "$RC:$(cat "$TMP/stderr"):$(sl "$W4"):$(sl "$W3")" "0:warn: questions not shown: not_chef_session:chef ❓2:side two ❓5" "questions-show.sh: another session in the chef's pane leaves every count"
qs "$P5" "$TMP/s/sid-q.jsonl"
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(sl "$W4"):$(sl "$W3")" "0:::chef ❓2:side two" "questions-show.sh: a former chef workspace that survives loses its count at the chef's refresh"
hj workspace report-metadata "$W3" --source questions --token questions=5
rm "$QL"; qs "$P5" "$TMP/s/sid-q.jsonl"
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(sl "$W4"):$(sl "$W3")" "0:::chef:side two" "questions-show.sh: a chef with no open blocking question clears its own count and retires the former workspace's"
# 20 reports and 20 lists at once end consistent: the session label is what the store says
( for seq in {2001..2020}; do
    hj workspace report-metadata "$W3" --source coord --seq "$seq" --token "coordinator_state_icon=$seq" &
    hj workspace list &
  done; wait )
hj workspace list
eq "$RC:$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" \
  "0:$(jq -r --arg w "$W3" '.result.workspaces[] | select(.workspace_id == $w) | "\(.tokens.coordinator_state_icon) · \(.label)"' <<<"$OUT")" "20 concurrent reports and lists: consistent"
eq "$(jq -r --arg w "$W3" '.result.workspaces[] | select(.workspace_id == $w) | .label' <<<"$OUT")" "side two" "20 concurrent reports and lists: the plain label kept"

# ── L1: pane close of a tab's only pane: the pane is gone, and so is its tab (what crew close's notice observes) ──
hj tab create --workspace "$W1" --cwd "$TMP/cwd" --label l1 --no-focus
eq "$RC" 0 "L1: tab create"
read -r TL PL < <(jqo '[.result.tab.tab_id, .result.root_pane.pane_id] | join(" ")')
for id in "${TL:-}" "${PL:-}"; do [[ $id =~ $ID ]] || { echo "FAIL: L1: tab create: $OUT"; exit 1; }; done
hj pane close "$PL"
eq "$RC:$OUT" '0:{"result":{}}' "L1: pane close of the tab's only pane"
hj pane get "$PL"
eq "$RC:$OUT" 1:pane_not_found "L1: pane get → pane_not_found"
hj tab get "$TL"
eq "$RC:$OUT" 1:tab_not_found "L1: tab get → tab_not_found"

# ── L2: a sub-coordinator closes itself (crew close from its pane): its pane closes once its turn ended, the parent's watcher wakes on the notice; crew reconcile ──
printf 'TASK: coordinate layer x — acceptance: the layer lines\n' >"$TMP/sub.body.md"
run "$CREW" sub r1 lay "$TMP/sub.body.md"
eq "$RC" 0 "L2: crew sub r1 lay"
read -r SP ST < <(sed -nE 's/^job=lay pane=([^ ]+) tab=([^ ]+)$/\1 \2/p' <<<"$L1")
for id in "${SP:-}" "${ST:-}"; do [[ $id =~ $ID ]] || { echo "FAIL: L2: crew sub: $L1"; exit 1; }; done
NREG=$TMP/n1.md; printf '# n1\n\n## Decisions & incidents\n' >"$NREG"
REX_BLOCK=$SP run "$CREW" init n1 --nested --registry "$NREG" --session-id unavailable --session-path unavailable
eq "$RC:$L1" "0:run=n1 workspace=$W1 coord_tab=$ST coord_pane=$SP dir=$HOME/.omp/rex/crewit/n1 registry=$NREG baseline=no-repo" "L2: crew init n1 --nested from the sub-coordinator's pane"
( rc=0; "$CREW" watch r1 lay --until report --timeout 60000 >"$TMP/l2.watch" 2>"$TMP/l2.watch.err" || rc=$?; echo "$rc" >"$TMP/l2.watch.rc" ) &
sleep 1   # the watcher is armed
REX_BLOCK=$SP run "$CREW" close n1 r1 lay
eq "$RC:$L1" "0:run=n1 job=lay parent=r1 close=scheduled worktree=none" "L2: crew close from the sub-coordinator's pane → close=scheduled"
for _ in {1..150}; do [[ -e $TMP/l2.watch.rc && -e $R/lay.closed ]] && break; sleep 0.1; done
hj pane get "$SP"
eq "$RC:$OUT" 1:pane_not_found "L2: within 15 s its pane is gone"
assert "$(t test -f "$R/lay.closed")" "L2: within 15 s lay.closed exists"
eq "$(cat "$TMP/l2.watch.rc" 2>/dev/null):$(sed -n 1p "$TMP/l2.watch")" "0:job=lay status=gone watch=report error=- report=fresh path=$R/lay.report.md" "L2: within 15 s the watcher ended: exit 0, report=fresh"
eq "$(sed -n 2p "$TMP/l2.watch")" "layer: state=closed order=none tree=clean registry=$NREG" "L2: the watcher's head shows layer: state=closed"
assert "$(t grep -qE " · pane $SP · tab closed · worktree none\$" <(sed -n 3p "$R/lay.report.md"))" "L2: the notice says tab closed: $(sed -n 3p "$R/lay.report.md")"
run "$CREW" status r1
eq "$RC:$(awk -F'\t' '$1 == "lay" { print $5 }' <<<"$OUT")" "0:closed" "L2: crew status shows closed"
run "$CREW" reconcile r1
eq "$RC:$L1" "0:closed=lay dropped=" "L2: crew reconcile"
eq "$(awk -F'|' '$2 == " lay " { gsub(/^ +| +$/, "", $8); print $8 }' "$REG")" stopped "L2: the row is stopped"
assert "$(t grep -q "^## Phase .*($ST) .* · closed\$" "$REG")" "L2: the Phase line ends · closed"

# ── the module not loaded: absent, then broken (the keymap still loads), then restored ──
mv "$MODULE" "$TMP/crewit.lua.away"
assert "$(t rex config reload)" "reload, module absent"
eq "$(rex actions | grep -c 'crewit: ' || true)" 0 "module absent: no action"
run "$CREW" status r1
eq "$RC:$OUT" 1:error=rex_config_missing "module absent: crew status → rex_config_missing"
hj agent wait j1 --timeout 1000
eq "$RC:$OUT" 1:rex_config_missing "module absent: script form → rex_config_missing"
printf 'this is ( not lua\n' >"$MODULE"
printf 'rex.bind("ctrl+space>h", "pane.focus.left")\n%s\n' "$INIT_LINE" >"$TMP/cfg/init.lua"
eq "$(rex config check | grep -E '^(bindings|actions):' | paste -sd, -)" "bindings: 1,actions: 0" "module broken: config check keeps the binding"
assert "$(t rex config reload)" "reload, module broken"
run "$CREW" status r1
eq "$RC:$OUT" 1:error=rex_config_missing "module broken: crew status → rex_config_missing"
cp "$TMP/crewit.lua.away" "$MODULE"; printf '%s\n' "$INIT_LINE" >"$TMP/cfg/init.lua"
assert "$(t rex config reload)" "reload, module restored"
eq "$(rex actions | grep -c 'crewit: ' || true)" 31 "module restored: 31 actions"
run "$CREW" status r1
eq "$RC:$L1" "0:job	pane	tab	tab_number	agent_status	task_state" "module restored: crew status works again"

# ── restart (kill -9, --restore=true): ids, block labels, the session label and the store survive; tokens of the earlier server are not shown ──
hj workspace report-metadata "$W3" --source coord --seq 9000 --token coordinator_state_icon=❓
eq "$RC:$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "0:❓ · side two" "before the restart: the emoji"
sleep 0.5   # Rex saves a label change within 0.2 s (measured); a kill -9 sooner restores the label before it
kill -KILL "$SERVER_PID"
wait "$SERVER_PID" 2>/dev/null || true   # reaped here: no "Killed: 9" job notice
env -i HOME="$TMP/h" ZDOTDIR="$TMP/h" TERM=xterm-256color PATH="$TMP/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$REX_BIN_DIR/rex" server run \
  --listen "unix://$TMP/server.sock" --state-dir "$TMP/state" --restore=true --config "$TMP/cfg/init.lua" >>"$TMP/server.log" 2>&1 &
SERVER_PID=$!
for _ in {1..100}; do rex ls -q >/dev/null 2>&1 && break; sleep 0.1; done
assert "$(t rex ls -q)" "private server up again: $(tail -n 3 "$TMP/server.log")"
eq "$(rex ls --json | jq -c '[.sessions[] | [.session_id, .label]]')" "$(jq -cn --arg a "$W4" --arg b "$W3" --arg c "$W1" '[[$a, "chef"], [$b, "❓ · side two"], [$c, "proj"]]')" \
  "restart: the same sessions, order and labels"
for p in "$P1" "$P4" "$P5" "$P6"; do hj pane get "$p"; eq "$RC:$(jqo .result.pane.pane_id)" "0:$p" "restart: pane $p still answers"; done
hj tab get "$T1"
eq "$RC:$(jqo .result.tab.label)" "0:${MC}🧑‍✈️ $L0" "restart: the coordinator's window and its label"
eq "$(unset REX_BLOCK; label "$P4")" coord-side "restart: block labels (agent names) kept"
assert "$(t jq -e '.sources.coord' "$HOME/.omp/rex/workspaces/${W3#session:}.json")" "restart: the store file survives"
hj workspace list
eq "$RC:$(jq -c --arg w "$W3" '.result.workspaces[] | select(.workspace_id == $w) | [.label, .tokens]' <<<"$OUT")" '0:["side two",{}]' "restart: tokens of the earlier server not shown"
eq "$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "side two" "restart: the label is plain until a report"
hj workspace report-metadata "$W3" --source coord --seq 1 --token coordinator_state_icon=🧠
eq "$RC:$(rex ls --json | jq -r --arg w "$W3" '.sessions[] | select(.session_id == $w) | .label')" "0:🧠 · side two" "restart: the next report shows the emoji again"

# ── separation: state only under $HOME/.omp/rex; no herdr, no nc, no other server ──
assert "$(t test -f "$HOME/.omp/rex/chef/chef.env")" "chef.env under \$HOME/.omp/rex/chef"
assert "$(t test -f "$R/crew.env")" "crew.env under \$HOME/.omp/rex/crewit"
eq "$(cd "$HOME" && find .omp .omp/rex -mindepth 1 -maxdepth 1 | sort | paste -sd, -)" ".omp/agent,.omp/rex,.omp/rex/chef,.omp/rex/crewit,.omp/rex/workspaces" "state homes: nothing under \$HOME/.omp/chef or crewit"
assert "$(t test ! -e "$TMP/herdr.log")" "no herdr and no nc call: $(cat "$TMP/herdr.log" 2>/dev/null)"
assert "$(t test ! -e "$TMP/rex-refused.log")" "every rex call named the private server: $(cat "$TMP/rex-refused.log" 2>/dev/null)"

# ── every action ran: 27 by name, agent_wait and agent_start as the script form ──
for a in workspace_list workspace_get workspace_create workspace_rename workspace_close workspace_move workspace_move_block workspace_report_metadata \
         tab_create tab_get tab_list tab_rename tab_close pane_get pane_list pane_split pane_close pane_rename pane_layout \
         pane_process_info pane_read pane_run pane_send_text agent_list agent_get agent_read agent_prompt; do
  assert "$(t grep -qx -- "$a --args -" "$TMP/do.log")" "action $a ran by name"
done
for a in agent_wait agent_start; do assert "$(t grep -qxF -- "$MODULE --action $a --args -" "$TMP/do.log")" "action $a ran as the script form"; done

# ── stop the private server; nothing it started is left ──
rex -S "unix://$TMP/server.sock" server stop >/dev/null
for _ in {1..100}; do kill -0 "$SERVER_PID" 2>/dev/null || break; sleep 0.1; done
assert "$(t test -z "$(pgrep -f "$TMP/" || true)")" "server stopped, no process left: $(pgrep -fl "$TMP/" || true)"
SERVER_PID=''
echo ok
exit 0   # explicit: the EXIT trap runs even under a shell that skips it at the end of the file
