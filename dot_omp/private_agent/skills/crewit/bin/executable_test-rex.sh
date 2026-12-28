#!/usr/bin/env bash
# Stub-rex check of rex.sh and crew. No live Rex, no Herdr, no agent launch.
# The Rex config module crewit.lua is not run here: test-rex-live.sh runs it on a private Rex server.
# shellcheck disable=SC2016   # single-quoted jq filters: their $P1 … are jq variables (J)
set -euo pipefail
export LC_ALL=en_US.UTF-8
unset TERM_PROGRAM CREWIT_MULTIPLEXER CREWIT_HOME CHEF_HOME REX_BLOCK REX_SERVER REX_CONFIG XDG_CONFIG_HOME WORKSPACE PI_SESSION_FILE \
  HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_BIN_PATH HERDR_SESSION   # before the first source of crew: it plays Rex, whatever pane and omp session this suite runs in
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(cd "$(mktemp -d)" && pwd -P); trap 'chmod -R u+w "$TMP" 2>/dev/null; rm -rf "$TMP"' EXIT   # physical: crew resolves its own physical path
export STUB=$TMP
mkdir -p "$TMP/bin" "$TMP/h/.omp/agent" "$TMP/cwd" "$TMP/cfg"
# crew and rex.sh run from a copy whose path has a space.
SK="$TMP/skill dir"; mkdir -p "$SK/bin"
cp "$HERE/crew" "$HERE/rex.sh" "$SK/bin/"
CREW=$SK/bin/crew
MC=$(env -u CREWIT_MULTIPLEXER -u REX_BLOCK bash -c 'source "$1" && printf %s "$TAB_MARKER_COORD"' _ "$CREW")   # crew's tab markers, sourced off Rex
MR=$(env -u CREWIT_MULTIPLEXER -u REX_BLOCK bash -c 'source "$1" && printf %s "$TAB_MARKER_RUN"' _ "$CREW")
MODULE=$TMP/cfg/crewit.lua   # rex_module: the directory of REX_CONFIG

P1=block:11111111-1111-4111-8111-111111111111    # the caller's block (REX_BLOCK)
P2=block:22222222-2222-4222-8222-222222222222    # a worker pane
P3=block:33333333-3333-4333-8333-333333333333    # another live block, in the caller's tab
P4=block:44444444-4444-4444-8444-444444444444    # a live block in another workspace
P9=block:99999999-9999-4999-8999-999999999999    # a block the stub does not know
T1=window:aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa   # the caller's tab
T2=window:bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb   # the run tab
T4=window:dddddddd-dddd-4ddd-8ddd-dddddddddddd   # P4's tab
W1=session:cccccccc-cccc-4ccc-8ccc-cccccccccccc
W2=session:eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee   # P4's workspace
TXT=$'line one\n"double" \'single\' $HOME `tick` \\ end'   # text with newlines and quotes

# rex stub: logs "$*" to calls.log; every `do` also logs "<script or action>\t<action>\t<stdin JSON>" to do.log and answers
# ANS_<action> from $STUB/state ({"result":{}} without one). MISSING: the module's actions are absent; DO_ERR: any other
# `rex do` failure; REX_DOWN: no server; SENDKEY_ERR: a failing send-key; MOVE_ERR: a failing window move. BLOCKS: "<block> <window> <session>" per live block.
# RENAME_MAX: a tab_rename whose label is longer (characters) answers rex_error, as Rex refuses a label over 128. A tab_rename answered {"result":{}}
# leaves its label in $STUB/tab.label: the label the stub's Rex holds.
# As the real rex: with REX_BLOCK in the environment a block target resolves only inside REX_BLOCK's session.
cat >"$TMP/bin/rex" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STUB/calls.log"
# shellcheck source=/dev/null
source "$STUB/state"
[[ ${1:-} == --autostart=false ]] || { echo 'Error: stub: called without --autostart=false' >&2; exit 2; }
shift
[[ -z $REX_DOWN ]] || { echo 'Error: no Rex server is running' >&2; exit 4; }
found() { # $1=block target → its BLOCKS line, "" when rex would not find it
  local scope=''; [[ -z ${REX_BLOCK:-} ]] || scope=$(awk -v p="$REX_BLOCK" '$1 == p { print $3 }' <<<"$BLOCKS")
  awk -v p="$1" -v s="$scope" '$1 == p && (s == "" || $3 == s)' <<<"$BLOCKS"; }
case $1 in
  block)    [[ $2 == inspect && ${4:-} == --json ]] || { echo "Error: stub: $*" >&2; exit 2; }
            read -r _ tab ws <<<"$(found "$3")"
            [[ -n $tab ]] || { printf 'Error: block target "%s" not found\n' "$3" >&2; exit 3; }
            printf '{"session_id":"%s","block":{"block_id":"%s","label":"shell","placement":"placed","window_id":"%s"},"api":{}}\n' "$ws" "$3" "$tab";;
  send-key) [[ $2 == -b && -n $(found "$3") ]] || { printf 'Error: block target "%s" not found\n' "${3:-}" >&2; exit 3; }
            [[ -z $SENDKEY_ERR ]] || { printf '%s\n' "$SENDKEY_ERR" >&2; exit 3; };;
  window)   [[ $2 == move && ${4:-} == --index && -n ${5:-} ]] || { echo "Error: stub: $*" >&2; exit 2; }
            [[ -z $MOVE_ERR ]] || { printf '%s\n' "$MOVE_ERR" >&2; exit 1; };;
  do)       if [[ $2 == */* ]]; then [[ $3 == --action && $5 == --args && $6 == - ]] || exit 2; action=$4
            else [[ $3 == --args && $4 == - ]] || exit 2; action=$2; fi
            args=$(cat); printf '%s\t%s\t%s\n' "$2" "$action" "$args" >>"$STUB/do.log"
            if [[ -n $MISSING && $2 == */* ]]; then printf 'Error: reading script: open %s: no such file or directory\n' "$2" >&2; exit 2; fi
            if [[ -n $MISSING ]]; then printf 'Error: no action named "%s"\n' "$action" >&2; exit 1; fi
            [[ -z $DO_ERR ]] || { printf '%s\n' "$DO_ERR" >&2; exit 1; }
            ans=ANS_$action ok='{"result":{}}'; out=${!ans:-$ok}
            if [[ $action == tab_rename && -n $RENAME_MAX ]] && (($(jq -r '.label | length' <<<"$args") > RENAME_MAX)); then
              out='{"error":{"code":"rex_error","message":"stub: label too long"},"id":"rex"}'; fi
            [[ $action != tab_rename || $out != "$ok" ]] || jq -r .label <<<"$args" >"$STUB/tab.label"
            printf '%s\n' "$out";;
  *)        echo "Error: stub: unknown command $1" >&2; exit 2;;
esac
EOF
# herdr and nc must never run on Rex: they log and fail.
cat >"$TMP/bin/herdr" <<'EOF'
#!/usr/bin/env bash
echo "${0##*/} $*" >>"$STUB/herdr.log"; exit 1
EOF
cp "$TMP/bin/herdr" "$TMP/bin/nc"
printf '#!/usr/bin/env bash\nexit 1\n' >"$TMP/bin/git"   # never a repository: baseline=no-repo
chmod +x "$TMP/bin/"*
printf 'modelRoles:\n  default: prov/model-d:high\n  implementation: "@default"\n' >"$TMP/h/.omp/agent/config.yml"
export PATH=$TMP/bin:$PATH CREWIT_MULTIPLEXER=rex REX_BLOCK=$P1 HOME=$TMP/h REX_CONFIG=$TMP/cfg/init.lua CREWIT_REX_PASTE_WAIT_S=0
R=$HOME/.omp/rex/crewit/r1   # the run directory under the Rex state home
PRE="env -u HERDR_ENV -u HERDR_PANE_ID -u HERDR_TAB_ID -u HERDR_WORKSPACE_ID -u HERDR_SOCKET_PATH -u HERDR_BIN_PATH CREWIT_MULTIPLEXER=rex CREWIT_HOME=$HOME/.omp/rex/crewit"

last()   { printf '  last stdout: %s\n  last stderr: %s\n' "${OUT:-}" "$(cat "$TMP/stderr" 2>/dev/null)"; }
assert() { [[ $1 ]] || { echo "FAIL: $2"; last; exit 1; }; }
t()      { "$@" >/dev/null 2>&1 && echo y || true; }                     # command succeeded → non-empty
eq()     { [[ $1 == "$2" ]] || { printf 'FAIL: %s\n  got:  %s\n  want: %s\n' "$3" "$1" "$2"; last; exit 1; }; }
run()    { RC=0; OUT=$("$CREW" "$@" 2>"$TMP/stderr") || RC=$?; L1=${OUT%%$'\n'*}; }
hj()     { RC=0; OUT=$(bash -c 'c=$1; shift; source "$c"; herdr_json "$@"' _ "$CREW" "$@" 2>"$TMP/stderr") || RC=$?; }   # herdr_json of a sourced crew, as chef calls it
rq()     { RC=0; OUT=$(printf '%s\n' "$1" | bash -c 'source "$1"; rex_request' _ "$CREW" 2>"$TMP/stderr") || RC=$?; }  # rex_request: the request line chef sends for sidebar sort and workspace move
J()      { jq -cn --arg P1 "$P1" --arg P2 "$P2" --arg P3 "$P3" --arg P4 "$P4" --arg T1 "$T1" --arg T2 "$T2" --arg W1 "$W1" --arg PRE "$PRE" --arg TXT "$TXT" \
             --arg CWD "$TMP/cwd" --arg MC "$MC" --arg MR "$MR" "${@:2}" "$1"; }   # $1=jq filter over the fixed ids and markers, rest=extra jq options
errj()   { jq -cn --arg code "$1" '{error: {$code, message: "stub"}, id: "rex"}'; }
agent()  { J '{name: "j1", pane_id: $P2, tab_id: $T2, workspace_id: $W1, agent_status: $s, state_change_seq: 5}' --arg s "$1"; }
dos()    { grep -c . "$TMP/do.log" || true; }                             # rex do calls since setstate
calls()  { grep -vc '^--autostart=false block inspect ' "$TMP/calls.log" || true; }   # rex calls since setstate but rex_caller's
lastcall() { tail -n 1 "$TMP/calls.log"; }
errcode() { jq -r '.error.code // ""' "$TMP/stderr" 2>/dev/null || true; }   # the error JSON held on stderr

TAB_GET=$(J '{result: {tab: {tab_id: $T2, number: 2, label: ($MR + "🔨 r1")}}}')
setstate() {  # rewrite the stub's state (defaults + KEY=VALUE overrides); reset the call logs
  {
    printf '%s=%q\n' REX_DOWN '' MISSING '' DO_ERR '' SENDKEY_ERR '' MOVE_ERR '' RENAME_MAX '' BLOCKS "$P1 $T1 $W1"$'\n'"$P2 $T2 $W1"$'\n'"$P3 $T1 $W1"$'\n'"$P4 $T4 $W2" \
      ANS_workspace_list "$(J '{result: {workspaces: [{workspace_id: $W1, number: 1, label: "x"}]}}')" \
      ANS_tab_create "$(J '{result: {tab: {tab_id: $T2, number: 2, label: ($MR + "🔨 r1")}, root_pane: {pane_id: $P2}}}')" \
      ANS_tab_get "$TAB_GET" \
      ANS_tab_list "$(J '{result: {tabs: [{tab_id: $T1, number: 1, label: ($MC + "🧑‍✈️ r1")}, {tab_id: $T2, number: 2, label: ($MR + "🔨 r1")}]}}')" \
      ANS_pane_list "$(J '{result: {panes: [{pane_id: $P1, tab_id: $T1}, {pane_id: $P2, tab_id: $T2}]}}')" \
      ANS_pane_get "$(J '{result: {pane: {pane_id: $P2, tab_id: $T2, workspace_id: $W1, cwd: $CWD}}}')" \
      ANS_pane_split "$(J '{result: {pane: {pane_id: $P3}}}')" \
      ANS_pane_read '{"result":{"text":"PANE-READ-TEXT"}}' \
      ANS_agent_list "$(J '{result: {agents: [$a]}}' --argjson a "$(agent idle)")" \
      ANS_agent_get "$(J '{result: {agent: $a}}' --argjson a "$(agent idle)")" \
      ANS_agent_wait "$(J '{result: {agent: $a}}' --argjson a "$(agent working)")" \
      ANS_agent_prompt "$(J '{result: {pane_id: $P2}}')" \
      ANS_agent_read '{"result":{"text":"AGENT-READ-TEXT"}}'
    local kv; for kv; do printf '%s=%q\n' "${kv%%=*}" "${kv#*=}"; done
  } >"$TMP/state"
  : >"$TMP/calls.log"; : >"$TMP/do.log"; rm -f "$TMP/tab.label"
}
fwd() { # $1=rex do target (the action, or $MODULE for the script form) $2=action $3=jq filter of its arguments, rest=the Herdr verb line
  local target=$1 action=$2 want; want=$(J "$3"); shift 3
  setstate; hj "$@"
  eq "$RC" 0 "$1 $2: exit"
  eq "$(dos)" 1 "$1 $2: one rex do"
  eq "$(cut -f1 "$TMP/do.log")" "$target" "$1 $2: rex do target"
  eq "$(cut -f2 "$TMP/do.log")" "$action" "$1 $2: action"
  eq "$(cut -f3- "$TMP/do.log" | jq -cS .)" "$(jq -cS . <<<"$want")" "$1 $2: arguments on stdin"
}

# ── invalid CREWIT_MULTIPLEXER: exit 2 before any call ──
setstate; CREWIT_MULTIPLEXER=tmux run status r1
eq "$RC" 2 "bad CREWIT_MULTIPLEXER=tmux: exit 2"
eq "$(cat "$TMP/stderr")" "bad CREWIT_MULTIPLEXER: tmux (herdr|rex)" "bad CREWIT_MULTIPLEXER=tmux: message"
eq "$(grep -c . "$TMP/calls.log" || true)" 0 "bad CREWIT_MULTIPLEXER=tmux: no rex call"
eq "$(env -u CREWIT_MULTIPLEXER -u CREWIT_HOME -u REX_BLOCK bash -c 'source "$1"; printf "%s %s" "$CREWIT_MULTIPLEXER" "$CREWIT_HOME"' _ "$CREW")" "rex $HOME/.omp/rex/crewit" "CREWIT_MULTIPLEXER unset: rex and its state home"

# ── forwarding: every row of §5 (one action, its arguments on stdin) ──
fwd workspace_list workspace_list '{}' workspace list
fwd workspace_get workspace_get '{workspace: $W1}' workspace get "$W1"
fwd workspace_create workspace_create '{cwd: "/c d", label: "p"}' workspace create --cwd "/c d" --label p --no-focus
fwd workspace_rename workspace_rename '{workspace: $W1, label: "chef"}' workspace rename "$W1" chef
fwd workspace_close workspace_close '{workspace: $W1}' workspace close "$W1"
# row 5a: seq stays a string (16 digits); a token value holding "=" and spaces arrives whole
fwd workspace_report_metadata workspace_report_metadata \
  '{workspace: $W1, source: "coord", seq: "1764512345678000", tokens: {coordinator_state_icon: "❓", note: "a=b c  d"}, clear_tokens: ["coordinator_state_text"], ttl_ms: 3600000}' \
  workspace report-metadata "$W1" --source coord --seq 1764512345678000 --token coordinator_state_icon=❓ --token "note=a=b c  d" \
  --clear-token coordinator_state_text --ttl-ms 3600000
fwd workspace_report_metadata workspace_report_metadata '{workspace: $W1, source: "coord", seq: "7", tokens: {}, clear_tokens: ["dirty", "pr"]}' \
  workspace report-metadata "$W1" --source coord --seq 7 --clear-token dirty --clear-token pr
fwd tab_create tab_create '{workspace: $W1, cwd: "/c", label: "r1·work"}' tab create --workspace "$W1" --cwd /c --label "r1·work" --no-focus
fwd tab_get tab_get '{tab: $T2}' tab get "$T2"
fwd tab_list tab_list '{workspace: $W1}' tab list --workspace "$W1"
fwd tab_rename tab_rename '{tab: $T2, label: "r1·coord"}' tab rename "$T2" "r1·coord"
fwd tab_close tab_close '{tab: $T2}' tab close "$T2"
fwd pane_get pane_get '{pane: $P2}' pane get "$P2"
fwd pane_list pane_list '{workspace: $W1}' pane list --workspace "$W1"
fwd pane_split pane_split '{pane: $P2, direction: "right", ratio: 0.5, cwd: "/c"}' pane split --pane "$P2" --direction right --ratio 0.5 --cwd /c --no-focus
fwd pane_split pane_split '{pane: $P2, direction: "down", cwd: "/c"}' pane split --pane "$P2" --direction down --cwd /c --no-focus
fwd pane_close pane_close '{pane: $P2}' pane close "$P2"
fwd pane_rename pane_rename '{pane: $P2, label: "j1"}' pane rename "$P2" j1
fwd pane_layout pane_layout '{pane: $P2}' pane layout --pane "$P2"
fwd pane_process_info pane_process_info '{pane: $P2}' pane process-info --pane "$P2"
fwd pane_run pane_run '{pane: $P2, command: ($PRE + " sleep 1")}' pane run "$P2" "sleep 1"
fwd pane_send_text pane_send_text '{pane: $P2, text: $TXT}' pane send-text "$P2" "$TXT"
fwd pane_read pane_read '{pane: $P2, source: "visible"}' pane read "$P2" --source visible --format text
fwd pane_read pane_read '{pane: $P2, source: "recent", lines: 120}' pane read "$P2" --source recent --format text --lines 120
fwd agent_list agent_list '{}' agent list
fwd agent_get agent_get '{target: "j1", workspace: $W1}' agent get j1
fwd agent_get agent_get '{target: $P2, workspace: $W1}' agent get "$P2"
fwd "$MODULE" agent_start '{name: "j1", pane: $P2, timeout: 60000, command: ($PRE + " omp --model @implementation --thinking high --worker")}' \
  agent start j1 --kind omp --pane "$P2" --timeout 60000 -- --model @implementation --thinking high --worker
fwd "$MODULE" agent_start '{name: "coord-p", pane: $P2, timeout: 60000, command: ($PRE + " omp")}' agent start coord-p --kind omp --pane "$P2" --timeout 60000
fwd "$MODULE" agent_wait '{target: "j1", workspace: $W1, states: ["idle", "done", "blocked"], timeout: 5000}' agent wait j1 --timeout 5000
fwd "$MODULE" agent_wait '{target: "j1", workspace: $W1, states: ["working", "blocked"], timeout: 10000}' agent wait j1 --until working --until blocked --timeout 10000
fwd agent_read agent_read '{target: "j1", workspace: $W1, lines: 80}' agent read j1 --source recent-unwrapped --lines 80 --format text
# the workspace an agent name is looked up in: the run's WORKSPACE wins over the caller's
setstate; RC=0; OUT=$(WORKSPACE=session:other bash -c 'c=$1; shift; source "$c"; herdr_json "$@"' _ "$CREW" agent get j1 2>"$TMP/stderr") || RC=$?
eq "$(cut -f3- "$TMP/do.log" | jq -r .workspace)" session:other "agent get: WORKSPACE wins over CALLER_WORKSPACE"
# agent start: the env words of every program started on Rex
setstate; REX_SERVER=unix:///tmp/x.sock CHEF_HOME=/c/h hj agent start j1 --kind omp --pane "$P2" --timeout 1000
eq "$(cut -f3- "$TMP/do.log" | jq -r .command)" "$PRE CHEF_HOME=/c/h REX_SERVER=unix:///tmp/x.sock omp" "agent start: CHEF_HOME and REX_SERVER passed on when set"
setstate; hj agent start j1 --kind claude --pane "$P2" --timeout 1000
eq "$RC:$OUT:$(dos)" 1:rex_error:0 "agent start --kind claude: rex_error, no rex do"

# ── rows without an action ──
setstate; hj pane current --current
eq "$RC" 0 "pane current: exit"
eq "$OUT" "$(J '{result: {pane: {pane_id: $P1, tab_id: $T1, workspace_id: $W1}}}')" "pane current: from CALLER_*"
eq "$(calls)" 0 "pane current: no rex call but rex_caller's"
setstate; REX_BLOCK=$P9 hj pane current --current
eq "$RC:$OUT" 1:pane_not_found "pane current, REX_BLOCK names no live block: pane_not_found"
setstate; hj pane send-keys "$P2" pgup pgdn enter ctrl+o
eq "$RC:$OUT:$(dos)" '0:{"result":{}}:0' "pane send-keys: result, no rex do"
eq "$(lastcall)" "--autostart=false send-key -b $P2 pageup pagedown enter ctrl+o" "pane send-keys: rex send-key, pgup/pgdn mapped"
setstate; hj agent send-keys j1 esc
eq "$RC:$OUT" '0:{"result":{}}' "agent send-keys: result"
eq "$(cut -f2 "$TMP/do.log")" agent_get "agent send-keys: agent_get for the pane id"
eq "$(lastcall)" "--autostart=false send-key -b $P2 esc" "agent send-keys: rex send-key to the agent's pane"
setstate "ANS_agent_get=$(errj agent_not_found)"; hj agent send-keys j9 esc
eq "$RC:$OUT:$(calls)" 1:agent_not_found:1 "agent send-keys, no agent: agent_not_found, no send-key"
setstate; hj agent prompt j1 "$TXT"
eq "$RC:$OUT" '0:{"result":{}}' "agent prompt: result"
eq "$(cut -f2 "$TMP/do.log")" agent_prompt "agent prompt: action"
eq "$(cut -f3- "$TMP/do.log" | jq -cS .)" "$(J '{target: "j1", workspace: $W1, text: $TXT}' | jq -cS .)" "agent prompt: text with newlines and quotes intact"
eq "$(tail -n 2 "$TMP/calls.log" | paste -sd'|' -)" "--autostart=false do agent_prompt --args -|--autostart=false send-key -b $P2 enter" "agent prompt: paste, then Enter to the pane"
for code in agent_blocked agent_not_found; do
  setstate "ANS_agent_prompt=$(errj "$code")"; hj agent prompt j1 x
  eq "$RC:$OUT:$(calls)" "1:$code:1" "agent prompt, $code: the code, no key sent"
done
# a block of another workspace: the caller's REX_BLOCK must not scope the target (chef relay to another project's coordinator)
setstate; hj pane send-keys "$P4" enter
eq "$RC:$OUT" '0:{"result":{}}' "pane send-keys to a block of another workspace"
setstate "ANS_agent_prompt=$(J '{result: {pane_id: $P4}}')"; hj agent prompt coord-x hi
eq "$RC:$OUT:$(lastcall)" "0:{\"result\":{}}:--autostart=false send-key -b $P4 enter" "agent prompt in another workspace: the Enter arrives"
setstate 'ANS_agent_prompt={"result":{}}'; hj agent prompt j1 hi
eq "$RC:$OUT:$(calls)" 1:pane_not_found:1 "agent prompt answer without pane_id: pane_not_found, no untargeted send-key"
setstate "SENDKEY_ERR=Error: block target \"$P2\" not found"; hj pane send-keys "$P2" enter
eq "$RC:$OUT:$(errcode)" 1:pane_not_found:pane_not_found "send-key, block not found: pane_not_found"
setstate "SENDKEY_ERR=Error: unknown key \"pgup\""; hj pane send-keys "$P2" enter
eq "$RC:$OUT" 1:rex_error "send-key, other failure: rex_error"
setstate; hj tab focus "$T2"
eq "$RC:$OUT:$(dos)" 1:rex_unknown_command:0 "unlisted verb: rex_unknown_command, no rex do"
setstate; hj tab move "$T2" 1
eq "$RC:$OUT:$(dos):$(lastcall)" "0:{\"result\":{}}:0:--autostart=false window move $T2 --index 1" "tab move: rex window move, no rex do"
setstate 'MOVE_ERR=Error: window not found'; hj tab move "$T2" 1
eq "$RC:$OUT" 1:rex_error "tab move, failure: rex_error"
# tab_order: a tree from the run records of this workspace — the coordinator's tab, its run tabs, then each sub-coordinator tab (crew sub's
# default-<job>, an older run's shared default) followed by the tabs of the runs it coordinates; old review|work tabs the same way; tabs no
# record names last, in their order; a 🧑‍✈️ tab with no run first; nothing moved when already so; a failure only warns
TREE=$TMP/tree   # a CREWIT_HOME: run a (P1 in T1) with its run tab T2 and sub-coordinators s1, s2 (crew sub) and s0 (shared default.tab);
                 #   run n1 coordinated from s1's pane, run n2 (an old review tab) from s2's; run w2 in another workspace
mkdir -p "$TREE/a" "$TREE/n1" "$TREE/n2" "$TREE/w2"
printf 'WORKSPACE=%s\nCOORD_TAB=%s\nCOORD_PANE=%s\n' "$W1" "$T1" "$P1" >"$TREE/a/crew.env"
printf 'WORKSPACE=%s\nCOORD_TAB=window:s1\nCOORD_PANE=block:s1\n' "$W1" >"$TREE/n1/crew.env"
printf 'WORKSPACE=%s\nCOORD_TAB=window:gone\nCOORD_PANE=block:s2\n' "$W1" >"$TREE/n2/crew.env"
printf 'WORKSPACE=%s\nCOORD_TAB=window:u\nCOORD_PANE=block:u\n' "$W2" >"$TREE/w2/crew.env"
rec() { printf 'tab_id=%s\npanes=%s\n' "$2" "$3" >"$TREE/$1.tab"; }
rec a/run "$T2" "$P2"; rec a/default-s1 window:s1 block:s1; rec a/default-s2 window:s2 block:s2; rec a/default window:s0 block:s0
rec n1/run window:n1 block:n1; rec n2/review window:n2 block:n2; rec w2/run window:u block:u
TPL=$(J '{result: {panes: [{pane_id: $P1, tab_id: $T1}, {pane_id: "block:s1", tab_id: "window:s1"}, {pane_id: "block:s2", tab_id: "window:s2"}]}}')
tabs() { local i=0 t out=''; for t; do i=$((i + 1)); out+=${out:+,}$(jq -cn --arg t "${t%%=*}" --arg l "${t#*=}" --argjson n "$i" '{tab_id: $t, number: $n, label: $l}'); done
         printf '{"result":{"tabs":[%s]}}' "$out"; }   # tab=label … in tab order
tord() { RC=0; OUT=$(CREWIT_HOME=${TH:-$TREE} bash -c 'c=$1; source "$c"; WORKSPACE=$2 tab_order' _ "$CREW" "$W1" 2>"$TMP/stderr") || RC=$?; }
moves() { grep '^--autostart=false window move' "$TMP/calls.log" | cut -d' ' -f4,6 | paste -sd, -; }
setstate "ANS_tab_list=$(tabs window:u=x window:n2=n window:s2=s "$T2=${MR}🔨 a" window:n1=n window:s1=s "$T1=${MC}🧑‍✈️ p" window:s0=s)" "ANS_pane_list=$TPL"
tord; eq "$RC:$(moves)" "0:$T1 1,$T2 2,window:s2 3,window:n2 4,window:s1 5,window:n1 6,window:s0 7,window:u 8" \
  "tab_order: coordinator, its run tab, each sub-coordinator with its nested run's tab, the unattributed tab last"
setstate "ANS_tab_list=$(tabs "$T1=x" "$T2=x" window:s2=x window:n2=x window:s1=x window:n1=x window:s0=x window:u=x)" "ANS_pane_list=$TPL"
tord; eq "$RC:$(cut -f2 "$TMP/do.log" | paste -sd, -):$(moves)" "0:tab_list,pane_list:" "tab_order: in order → one tab list, one pane list, no move"
setstate "ANS_tab_list=$(tabs window:z=x window:s1=s "$T1=y" window:n1=n)" "ANS_pane_list=$TPL"
tord; eq "$RC:$(moves)" "0:$T1 1,window:s1 2,window:n1 3,window:z 4" "tab_order: a tab no record names goes after the tree"
setstate "ANS_tab_list=$(tabs "$T1=${MC}🧑‍✈️ p" window:y="${MC}🧑‍💼 j" "$T2=x")" "ANS_pane_list=$TPL"
TH=$TMP/empty tord; eq "$RC:$(moves)" "0:" "tab_order: no run → a 🧑‍✈️ tab first, a 🧑‍💼 tab no record names stays in its place"
setstate "ANS_tab_list=$(tabs "$T2=x" "$T1=🧑‍✈️ p")" 'MOVE_ERR=Error: boom'
TH=$TMP/empty tord; eq "$RC:$(cat "$TMP/stderr")" "0:warn: tabs not ordered: rex_error" "tab_order: a failure only warns"

# ── answers ──
setstate; hj tab get "$T2"
eq "$RC:$OUT" "0:$TAB_GET" "result printed as it came"
setstate "ANS_workspace_list=$(J '{result: {workspaces: [{workspace_id: $W1, number: 1, label: "proj", tokens: {coordinator_state_icon: "❓", pr: "💬"}}]}}')"
hj workspace list
eq "$RC:$(jq -c '.result.workspaces[0] | [.label, .tokens]' <<<"$OUT")" '0:["proj",{"coordinator_state_icon":"❓","pr":"💬"}]' "workspace list: the tokens the module answers"
for list in workspaces tabs panes agents; do
  case $list in workspaces) a=workspace_list;; tabs) a=tab_list;; panes) a=pane_list;; agents) a=agent_list;; esac
  setstate "ANS_$a={\"result\":{\"$list\":{}}}"; hj "${a%_*}" list --workspace "$W1"
  eq "$RC:$OUT" "0:{\"result\":{\"$list\":[]}}" "empty $list {} printed as []"
done
setstate 'ANS_pane_read={"result":{"text":"a\n\"b\" c"}}'; hj pane read "$P2" --source recent --format text --lines 2
eq "$RC:$OUT" $'0:a\n"b" c' "pane read: text raw"
setstate 'ANS_agent_read={"result":{"text":"x\ny"}}'; hj agent read j1 --source recent-unwrapped --lines 2 --format text
eq "$RC:$OUT" $'0:x\ny' "agent read: text raw"
setstate "ANS_tab_get=$(errj tab_not_found)"; hj tab get "$T2"
eq "$RC:$OUT:$(errcode)" 1:tab_not_found:tab_not_found "error answer: code on stdout, JSON on stderr, exit 1"
setstate MISSING=1; hj tab get "$T2"
eq "$RC:$OUT:$(errcode)" 1:rex_config_missing:rex_config_missing "module missing (no action named): rex_config_missing"
setstate MISSING=1; hj agent wait j1 --timeout 1000
eq "$RC:$OUT:$(cut -f1 "$TMP/do.log")" "1:rex_config_missing:$MODULE" "module missing (reading script): rex_config_missing"
setstate 'DO_ERR=Error: stream is not attached to session'; hj tab get "$T2"
eq "$RC:$OUT:$(errcode)" 1:rex_error:rex_error "other rex do failure: rex_error"
setstate REX_DOWN=1; hj tab get "$T2"
eq "$RC:$OUT" 1:rex_error "no server: rex_error"

# ── ids, socket requests ──
ids() { bash -c 'c=$1; shift; source "$c"; for id; do if pane_id_ok "$id"; then printf p; fi; if tab_id_ok "$id"; then printf t; fi; printf ,; done' _ "$CREW" \
          "$P1" "$T1" w1:p1 w1:t1 block:xyz; }
eq "$(ids)" 'p,t,,,,' "pane_id_ok/tab_id_ok on Rex"
setstate; rq "$(J '{id: "mv", method: "workspace.move", params: {workspace_id: $W1, insert_index: 0}}')"
eq "$RC:$OUT" '0:{"id":"mv","result":{}}' "workspace.move: reply carries the request id"
eq "$(cut -f1,2 "$TMP/do.log"):$(cut -f3- "$TMP/do.log" | jq -cS .)" "workspace_move	workspace_move:$(J '{insert_index: 0, workspace_id: $W1}' | jq -cS .)" "workspace.move: params as they are"
setstate "ANS_workspace_move_block=$(errj workspace_not_found)"; rq "$(J '{id: "sort", method: "workspace.move_block", params: {workspace_ids: [$W1], before_workspace_id: "session:b"}}')"
eq "$RC:$OUT" '0:{"id":"sort","error":{"code":"workspace_not_found"}}' "workspace.move_block: error reply, exit 0"
eq "$(cut -f2 "$TMP/do.log"):$(cut -f3- "$TMP/do.log" | jq -cS .)" "workspace_move_block:$(J '{before_workspace_id: "session:b", workspace_ids: [$W1]}' | jq -cS .)" "workspace.move_block: params as they are"
setstate MISSING=1; rq '{"id":"mv","method":"workspace.move","params":{"workspace_id":"x","insert_index":0}}'
eq "$RC:$OUT" '0:{"id":"mv","error":{"code":"rex_config_missing"}}' "socket request, module missing: rex_config_missing reply"

# ── crew init: state home, caller identity, gate ──
REG=$TMP/crewit.md; printf '# crewit registry\n\n## Decisions & incidents\n' >"$REG"
cd "$TMP/cwd"
setstate; run init r1 --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC" 0 "init: exit"
eq "$L1" "run=r1 workspace=$W1 coord_tab=$T1 coord_pane=$P1 dir=$R registry=$REG baseline=no-repo" "init: Rex ids from REX_BLOCK, Rex state home"
assert "$(t test -f "$R/crew.env")" "init: crew.env under \$HOME/.omp/rex/crewit"
assert "$(t grep -qx "COORD_PANE=$P1" "$R/crew.env")" "init: COORD_PANE recorded"
eq "$(cut -f2 "$TMP/do.log" | paste -sd, -):$(sed -n 2p "$TMP/do.log" | cut -f3- | jq -cS .)" "tab_get,tab_rename,tab_list,pane_list:$(J '{label: ($MC + "🧑‍✈️ r1"), tab: $T1}' | jq -cS .)" \
  "init: caller's tab → marker 🧑‍✈️ + its label (the run marker and 🔨 not stacked), then tab_order"
setstate "ANS_tab_list=$(J '{result: {tabs: [{tab_id: $T2, number: 1, label: ($MR + "🔨 r1")}, {tab_id: $T1, number: 2, label: ($MC + "🧑‍✈️ r1")}]}}')"
run init r1 --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC:$(grep '^--autostart=false window move' "$TMP/calls.log" | cut -d' ' -f4,6 | paste -sd, -)" "0:$T1 1,$T2 2" "init: the coordinator's window moved first"
setstate; HERDR_ENV=1 HERDR_PANE_ID=w1:p1 HERDR_TAB_ID=w1:t1 HERDR_WORKSPACE_ID=w1 run init r2 --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC:$L1" "0:run=r2 workspace=$W1 coord_tab=$T1 coord_pane=$P1 dir=$HOME/.omp/rex/crewit/r2 registry=$REG baseline=no-repo" "init: HERDR_* in the environment change nothing"
eq "$(sed -n 2p "$TMP/do.log" | cut -f3- | jq -r .tab)" "$T1" "init: HERDR_TAB_ID not read"
setstate; CREWIT_HOME=$TMP/own run init r3 --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
assert "$(t test -f "$TMP/own/r3/crew.env")" "init: an exported CREWIT_HOME wins"
for rb in '' "$P9"; do
  setstate; REX_BLOCK=$rb run init r4 --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
  eq "$RC:$OUT:$(dos)" 1:error=not_in_rex:0 "init, REX_BLOCK='$rb': error=not_in_rex"
done
setstate REX_DOWN=1; run init r4 --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC:$OUT" 1:error=not_in_rex "init, no server: error=not_in_rex"
assert "$(t test ! -e "$HOME/.omp/rex/crewit/r4")" "init refused: no run dir"

# ── one crew pass on stub answers: init (above) → pane → start → send → watch → status → cleanup ──
setstate 'ANS_agent_list={"result":{"agents":{}}}'; run pane r1 P1 work j1
eq "$RC:$L1" "0:tab_id=$T2 number=2 panes=$P2 label=${MR}🔨 r1" "pane: the new tab's root pane"
eq "$(cut -f2 "$TMP/do.log" | paste -sd, -)" tab_create,tab_list,pane_list,agent_list "pane: actions"
eq "$(head -n 1 "$TMP/do.log" | cut -f3- | jq -cS .)" "$(J '{workspace: $W1, cwd: $CWD, label: ($MR + "🔨 r1")}' | jq -cS .)" "pane: tab_create arguments"
setstate; run start r1 j1 "$P2" implementation
eq "$RC:$L1" "0:job=j1 pane=$P2 status=idle model=prov/model-d" "start: output"
eq "$(cut -f1,2 "$TMP/do.log" | paste -sd, -)" "pane_rename	pane_rename,$MODULE	agent_start,tab_get	tab_get,agent_get	agent_get" "start: actions (the 🔨 label kept)"
eq "$(sed -n 2p "$TMP/do.log" | cut -f3- | jq -r .command)" "$PRE omp --model @implementation --thinking high --worker" "start: omp started with the Rex env words"
printf 'do the thing\n' >"$TMP/prompt.txt"
setstate; run send r1 j1 "$TMP/prompt.txt"
eq "$RC:$L1" "0:job=j1 submitted=yes status=working enter=0 report=missing" "send: submitted"
eq "$(cut -f2 "$TMP/do.log" | paste -sd, -)" agent_get,agent_prompt,agent_wait "send: actions (no seq read before the paste: seq is proof only after an Enter)"
assert "$(t grep -qxF -- "--autostart=false send-key -b $P2 enter" "$TMP/calls.log")" "send: Enter after the paste"
setstate; run watch r1 j1 --timeout 1000
eq "$RC:$L1" "0:job=j1 status=idle watch=settled error=- report=missing path=$R/j1.report.md" "watch: wake line"
eq "$(sed -n 2,3p <<<"$OUT" | paste -sd'|' -)" '--- agent read 120 ---|AGENT-READ-TEXT' "watch: agent read text raw"
eq "$(head -n 1 "$TMP/do.log" | cut -f3- | jq -cS .)" "$(J '{target: "j1", workspace: $W1, states: ["idle", "done", "blocked"], timeout: 1000}' | jq -cS .)" "watch: agent_wait default states"
eq "$(tail -n 1 "$TMP/do.log" | cut -f2,3 | cut -f1):$(tail -n 1 "$TMP/do.log" | cut -f3- | jq -r .lines)" agent_read:120 "watch: agent_read 120 lines"
setstate; run status r1
eq "$RC:$(sed -n 2p <<<"$OUT")" "0:j1	$P2	$T2	2	idle	working" "status: row"
setstate MISSING=1; run status r1
eq "$RC:$OUT" 1:error=rex_config_missing "status, module missing: error=rex_config_missing"
setstate; REX_BLOCK=$P3 run smoke r1 type j1 hi
eq "$RC:$(cat "$TMP/stderr")" "2:caller pane $P3 is not an owner of this operation" "mutating command from another block: not an owner"
setstate; REX_BLOCK='' run smoke r1 type j1 hi
eq "$RC:$(cat "$TMP/stderr")" "2:no REX_BLOCK in the caller environment" "caller_is with no caller"
setstate; run cleanup r1
eq "$RC:$L1" "0:closed=$T2 gone= skipped= failed=" "cleanup: run tab closed"
eq "$(cut -f2 "$TMP/do.log" | paste -sd, -)" agent_list,pane_list,tab_close "cleanup: actions"
assert "$(t test ! -e "$R/run.tab")" "cleanup: run tab record removed"
# crew sub on Rex: its own window "╰ 🧑‍💼 <job>", omp started with role default, the assignment sent, then tab_order
T5=window:55555555-5555-4555-8555-555555555555 P5=block:55555555-5555-4555-8555-555555555555
printf 'TASK: coordinate layer x\n' >"$TMP/sub.md"
setstate "ANS_tab_create=$(J '{result: {tab: {tab_id: $T, number: 3, label: ($MC + "🧑‍💼 s1")}, root_pane: {pane_id: $P}}}' --arg T "$T5" --arg P "$P5")" \
  "ANS_pane_get=$(J '{result: {pane: {pane_id: $P, tab_id: $T, workspace_id: $W1, cwd: $CWD}}}' --arg T "$T5" --arg P "$P5")" \
  "ANS_tab_get=$(J '{result: {tab: {tab_id: $T, number: 3, label: ($MC + "🧑‍💼 s1")}}}' --arg T "$T5")"
run sub r1 s1 "$TMP/sub.md"
eq "$RC:$OUT" "0:job=s1 pane=$P5 tab=$T5" "sub: output"
eq "$(head -n 1 "$TMP/do.log" | cut -f2-3 | cut -f1):$(head -n 1 "$TMP/do.log" | cut -f3- | jq -r .label)" "tab_create:${MC}🧑‍💼 s1" "sub: its own window"
eq "$(awk -F'\t' '$2 == "agent_start"' "$TMP/do.log" | cut -f3- | jq -r .command)" "$PRE omp --model @default --thinking high --worker" "sub: omp started with role default"
eq "$(cut -f2 "$TMP/do.log" | grep -c '^agent_prompt$'):$(cut -f2 "$TMP/do.log" | tail -n 2 | paste -sd, -)" "1:tab_list,pane_list" "sub: the assignment sent, then tab_order"
eq "$(cat "$R/default-s1.tab")" "tab_id=$T5"$'\n'"panes=$P5" "sub: record default-s1"
setstate; run pane r1 P1 default s2
eq "$RC:$(dos)" 2:0 "pane default on Rex: refused, nothing done"
setstate; run start r1 s2 "$P2" default
eq "$RC:$(dos)" 2:0 "start default outside a crew sub pane on Rex: refused"

# ── questions counter: label_questions; questions_show after a command of the run's coordinator; crew's label readers; questions-clear.sh ──
mkdir -p "$TMP/s/sid-q/local" "$TMP/s/sid-z/local" "$TMP/s/sid-x/local" "$TMP/s/sid-t/local"
printf '%s\n' '{"items": [{"title": "blocking — a", "fields": {"Status": "pending"}}, {"title": "blocking — b", "fields": {"Status": "revisit"}}, {"title": "blocking — c", "fields": {"Status": "deferred"}}, {"title": "optional — d", "fields": {"Status": "pending"}}, {"title": "blocking — e", "fields": {"Status": "discussed"}}]}' >"$TMP/s/sid-q/local/questions.json"   # counts 2
printf '%s\n' '{"items": [{"title": "optional — d", "fields": {"Status": "pending"}}, {"title": "blocking — e", "fields": {"Status": "discussed"}}]}' >"$TMP/s/sid-z/local/questions.json"   # counts 0
printf 'not json\n' >"$TMP/s/sid-x/local/questions.json"
jq -n '{items: [range(10) | {title: "blocking — q\(.)", fields: {Status: "pending"}}]}' >"$TMP/s/sid-t/local/questions.json"   # counts 10
SQ=$TMP/s/sid-q.jsonl   # $TMP/s/none.jsonl is a session without a ledger: no such directory exists
tg()      { J '{result: {tab: {tab_id: $T1, number: 1, label: $l}}}' --arg l "$1"; }                  # a tab get answer for the caller's tab, label $1
t5()      { J '{result: {tab: {tab_id: $T, number: 3, label: $l}}}' --arg T "$T5" --arg l "$1"; }     # the same for the sub-coordinator tab s1
acts()    { cut -f2 "$TMP/do.log" | paste -sd, -; }                                                  # the actions since setstate
renamed() { awk -F'\t' '$2 == "tab_rename"' "$TMP/do.log" | cut -f3- | jq -r .label | paste -sd'|' -; }   # the labels a rename asked for since setstate
held()    { cat "$TMP/tab.label" 2>/dev/null || echo -; }                                            # the label the stub's Rex accepted last; - when none
chars()   { jq -rn --arg l "$1" '$l | length'; }                                                     # a label's length as the stub counts it
lq()      { bash -c 'source "$1"; label_questions "$2"' _ "$CREW" "$1"; }
cp "$HERE/questions-clear.sh" "$SK/bin/"
clear()   { RC=0; OUT=$(bash "$SK/bin/questions-clear.sh" "$@" 2>"$TMP/stderr") || RC=$?; }

eq "$(lq "${MC}🧑‍✈️ a ❓12")|$(lq "${MR}🔨 a ❓7")|$(lq "${MC}🧑‍✈️ a ❓")|$(lq "${MC}🧑‍✈️ a❓3")|$(lq "${MC}🧑‍✈️ ❓3 a")|$(lq "a ❓3")" ' ❓12|||||' \
  'label_questions: only a trailing " ❓<n>" of a coordinator-marked label'
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1")"; PI_SESSION_FILE=$SQ run log r1 hello
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(acts):$(renamed):$(awk -F'\t' '$2 == "tab_rename"' "$TMP/do.log" | cut -f3- | jq -r .tab)" \
  "0:logged=1::tab_get,tab_rename:${MC}🧑‍✈️ r1 ❓2:$T1" "counter: shown after a command of the run's coordinator"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1 ❓2")"; PI_SESSION_FILE=$SQ run log r1 hello
eq "$RC:$(acts)" 0:tab_get "counter: already right, no write"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1 ❓5")"; PI_SESSION_FILE=$SQ run log r1 hello
eq "$(renamed)" "${MC}🧑‍✈️ r1 ❓2" "counter: a changed count replaces it"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1 ❓2")"; PI_SESSION_FILE=$TMP/s/sid-z.jsonl run log r1 hello
eq "$(renamed)" "${MC}🧑‍✈️ r1" "counter: zero removes it"
setstate "ANS_tab_get=$(tg "${MC}🧑‍💼 Relay export (ABC-1001) !")"; PI_SESSION_FILE=$SQ run log r1 hello
eq "$(renamed)" "${MC}🧑‍💼 Relay export (ABC-1001) ! ❓2" "counter: a refresh keeps a hand-made name, the counter comes after a state suffix"
for l in 'Window b6d93be6' "${MR}🔨 r1 ❓7"; do
  setstate "ANS_tab_get=$(tg "$l")"; PI_SESSION_FILE=$SQ run log r1 hello
  eq "$RC:$(acts)" 0:tab_get "counter: none on a label without the coordinator marker"
done
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1")"; REX_BLOCK=$P3 PI_SESSION_FILE=$SQ run log r1 hello
eq "$RC:$OUT:$(dos)" 0:logged=1:0 "counter: not from another pane of the tab"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1 ❓1")"; PI_SESSION_FILE=$TMP/s/none.jsonl run log r1 hello
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(acts):$(renamed)" "0:logged=1::tab_get,tab_rename:${MC}🧑‍✈️ r1" "counter: a session whose ledger is gone counts zero"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1")"; PI_SESSION_FILE=$TMP/s/none.jsonl run log r1 hello
eq "$RC:$(acts)" 0:tab_get "counter: a session whose ledger is gone counts zero"
setstate
PI_SESSION_FILE='' run log r1 hello
eq "$RC:$(dos)" 0:0 "counter: no session named by omp, no Rex call"
PI_SESSION_FILE=relative.jsonl run log r1 hello
eq "$RC:$(dos)" 0:0 "counter: no session named by omp, no Rex call"
RC=0; OUT=$(env -u PI_SESSION_FILE "$CREW" log r1 hello 2>"$TMP/stderr") || RC=$?
eq "$RC:$(dos)" 0:0 "counter: no session named by omp, no Rex call"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1")"; PI_SESSION_FILE=$SQ run watch r1 j1 --timeout 1000
eq "$RC:$(cut -f2 "$TMP/do.log" | grep -c '^tab_' || true)" 0:0 "counter: watch does not write it"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1 ❓2")"; PI_SESSION_FILE=$TMP/s/sid-x.jsonl run log r1 hello
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(dos)" "0:logged=1:warn: questions not shown: ledger_unreadable:0" "counter: an unreadable ledger is one warn line"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1 ❓9")" "RENAME_MAX=$(chars "${MC}🧑‍✈️ r1 ❓9")"; PI_SESSION_FILE=$TMP/s/sid-t.jsonl run log r1 hello
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(acts):$(renamed):$(held)" \
  "0:logged=1:warn: questions not shown: rex_error:tab_get,tab_rename,tab_rename:${MC}🧑‍✈️ r1 ❓10|${MC}🧑‍✈️ r1:${MC}🧑‍✈️ r1" \
  "counter: a label Rex refuses as too long falls back to the label without a number"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1 ❓9")" "ANS_tab_rename=$(errj rex_error)"; PI_SESSION_FILE=$SQ run log r1 hello
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(acts):$(held)" "0:logged=1:warn: questions not shown: rex_error:tab_get,tab_rename,tab_rename:-" \
  "counter: when the fallback is refused too, one warn line and the command still succeeds"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1 ❓2")" "ANS_tab_rename=$(errj rex_error)"; PI_SESSION_FILE=$TMP/s/sid-z.jsonl run log r1 hello
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(acts):$(renamed)" "0:logged=1:warn: questions not shown: rex_error:tab_get,tab_rename:${MC}🧑‍✈️ r1" \
  "counter: at zero a refused rename is not repeated"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ r1")" "ANS_tab_rename=$(errj rex_error)"; PI_SESSION_FILE=$SQ run log r1 hello
eq "$RC:$(cat "$TMP/stderr"):$(acts)" "0:warn: questions not shown: rex_error:tab_get,tab_rename" "counter: refused on a label without one, no second write"
setstate "ANS_tab_get=$(errj tab_not_found)"; PI_SESSION_FILE=$SQ run log r1 hello
eq "$RC:$OUT:$(tail -n 1 "$TMP/stderr")" "0:logged=1:warn: questions not shown: tab_not_found" "counter: a Rex failure never fails the command"
setstate REX_DOWN=1; PI_SESSION_FILE=$SQ run log r1 hello
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(calls)" "0:logged=1:warn: questions not shown: caller_unknown:0" \
  "counter: a stopped server, the run's coordinator gets one warn line and no rename"
for b in "$P2" ''; do
  setstate REX_DOWN=1; REX_BLOCK=$b PI_SESSION_FILE=$SQ run log r1 hello
  eq "$RC:$OUT:$(cat "$TMP/stderr"):$(calls)" "0:logged=1::0" "counter: a stopped server, a worker's pane or a caller outside Rex stays silent (REX_BLOCK=$b)"
done
setstate "ANS_tab_get=$(t5 "${MC}🧑‍💼 s1 ❓3")"; run label r1 "$T5" decision-needed
eq "$RC:$L1:$(renamed):$(grep -c "«${MC}🧑‍💼 s1 !» ($T5)" "$REG" || true)" "0:tab_id=$T5 number=3 label=${MC}🧑‍💼 s1 !:${MC}🧑‍💼 s1 ! ❓3:1" \
  "label: the counter stays behind the new state and is in no printed label"
setstate "ANS_tab_get=$(t5 "${MC}🧑‍💼 s1 ! ❓3")"; run label r1 "$T5" decision-needed
eq "$RC:$(acts)" 0:tab_get "label: the same state, no write"
setstate "ANS_tab_get=$(t5 "${MC}🧑‍💼 s1 ! ❓3")"; run label r1 "$T5" working
eq "$(renamed)" "${MC}🧑‍💼 s1 ❓3" "label: back to working keeps the counter"
setstate "ANS_tab_get=$(t5 "${MC}🧑‍💼 s1 ! ❓3")"; run label r1 "$T5" ''
eq "$RC:$L1:$(acts)" "0:tab_id=$T5 number=3 label=${MC}🧑‍💼 s1 !:tab_get" "label: the label's own state is read through the counter"
setstate "ANS_tab_get=$(t5 "${MC}🧑‍💼 Backup warning (ABC-1002) ❓2")"; run label r1 "$T5" decision-needed
eq "$RC:$L1:$(renamed)" "0:tab_id=$T5 number=3 label=${MC}🧑‍💼 s1 !:${MC}🧑‍💼 s1 ! ❓2" "label: a hand-made name is rebuilt from the job name as before, the counter stays"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ proj ❓4")"
PI_SESSION_FILE=$TMP/s/none.jsonl run init q2 --registry "$REG" --session-id sid-n --session-path "$TMP/s/none.jsonl"
eq "$RC:$(acts):$(renamed)" "0:tab_get,tab_rename,tab_list,pane_list,tab_get,tab_rename:${MC}🧑‍✈️ proj|${MC}🧑‍✈️ proj" "init: a counter is not taken into the name"
setstate "ANS_tab_get=$(tg "${MC}🧑‍💼 s1 ❓4")"
PI_SESSION_FILE=$TMP/s/none.jsonl run init q3 --registry "$REG" --session-id sid-n --session-path "$TMP/s/none.jsonl" --nested
eq "$RC:$(acts):$(renamed)" "0:tab_get,tab_rename:${MC}🧑‍💼 s1" "init --nested: the predecessor's counter goes"
setstate "ANS_tab_get=$(tg "${MC}🧑‍✈️ proj")"
PI_SESSION_FILE=$SQ run init q4 --registry "$REG" --session-id sid-q --session-path "$SQ"
eq "$RC:$(renamed)" "0:${MC}🧑‍✈️ proj|${MC}🧑‍✈️ proj ❓2" "init: the new session's count shows"
REG5=$TMP/reg5.md
printf '%s\n' '# crewit registry' '' "## Phase 1 — tab 3 «x» ($T5) · gate: approved" \
  '| job | pane | agent | role alias | resolved model | worker session | task state | scope (owned paths) | depends on | acceptance | report | watcher job |' \
  "| old | $P5 | old | @default | m | - | validated | - | - | - | - | - |" '' '## Decisions & incidents' >"$REG5"
setstate; run init q5 --registry "$REG5" --session-id sid-5 --session-path /s/sid-5.jsonl --nested          # exit 0
printf 'tab_id=%s\npanes=%s\n' "$T5" "$P5" >"$HOME/.omp/rex/crewit/q5/work.tab"                             # written again before R2
PL5=$(J '{result: {panes: [{pane_id: $P1, tab_id: $T1}, {pane_id: $P, tab_id: $T}]}}' --arg T "$T5" --arg P "$P5")
# R1 and R2 each: setstate "ANS_tab_get=$(t5 <label>)" "ANS_pane_list=$PL5" 'ANS_agent_list={"result":{"agents":{}}}'
setstate "ANS_tab_get=$(t5 "${MC}🧑‍💼 old ❓2")" "ANS_pane_list=$PL5" 'ANS_agent_list={"result":{"agents":{}}}'; run pane q5 P2 work newj
eq "$RC:$L1:$(renamed):$(grep -c "«${MC}🧑‍💼 old» ($T5)" "$REG5" || true):$(grep -c '❓' "$REG5" || true)" "0:tab_id=$T5 number=3 panes=$P3 label=${MC}🧑‍💼 old::1:0" \
  "pane: a legacy work tab reused, the counter is in no printed or recorded label"
printf 'tab_id=%s\npanes=%s\n' "$T5" "$P5" >"$HOME/.omp/rex/crewit/q5/work.tab"
setstate "ANS_tab_get=$(t5 "${MC}🧑‍💼 old ✓ ❓2")" "ANS_pane_list=$PL5" 'ANS_agent_list={"result":{"agents":{}}}'; run pane q5 P3 work newk
eq "$RC:$L1:$(renamed):$(grep -c '❓' "$REG5" || true)" "0:tab_id=$T5 number=3 panes=$P3 label=${MR}🔨 q5·work:${MR}🔨 q5·work:0" \
  "pane: a legacy work tab reused, a state suffix before the counter is seen"
setstate "ANS_tab_list=$(tabs "$T1=${MC}🧑‍✈️ r1 ! ❓2" "$T2=${MR}🔨 r1 ❓7")"; clear
eq "$RC:$OUT:$(acts):$(awk -F'\t' '$2 == "tab_rename"' "$TMP/do.log" | cut -f3- | jq -cS .)" \
  "0:cleared=$T1:workspace_list,tab_list,tab_rename:$(J '{label: ($MC + "🧑‍✈️ r1 !"), tab: $T1}' | jq -cS .)" "clear: the counter goes, the state suffix and other tabs stay"
setstate; clear
eq "$RC:$OUT:$(acts)" 0::workspace_list,tab_list "clear: nothing to clear"
setstate; clear hostb
eq "$RC:$OUT:$(grep -c '^--autostart=false -S hostb do workspace_list ' "$TMP/calls.log" || true)" 1:error=rex_error:1 "clear: a host label goes to rex as -S"
setstate "ANS_tab_list=$(tabs "$T1=${MC}🧑‍✈️ r1 ❓2")" "ANS_tab_rename=$(errj rex_error)"; clear
eq "$RC:$OUT" "1:error=rex_error tab_id=$T1" "clear: a failing rename ends it"

# ── questions-show.sh: the chef's count as the token questions of its workspace; only the recorded chef pane and session write it; a former chef workspace's count is retired ──
cp "$HERE/questions-show.sh" "$SK/bin/"
show()    { RC=0; OUT=$(bash "$SK/bin/questions-show.sh" "$@" 2>"$TMP/stderr") || RC=$?; }
chefenv() { mkdir -p "$HOME/.omp/rex/chef"; printf '%s=%q\n' CHEF_WORKSPACE "$W1" CHEF_PANE "$1" CHEF_SESSION_ID sid CHEF_SESSION_PATH "$2" >"$HOME/.omp/rex/chef/chef.env"; }   # $1=the chef's pane $2=its session path
sent()    { awk -F'\t' '$2 == "workspace_report_metadata"' "$TMP/do.log" | cut -f3- | jq -cS . | paste -sd'|' -; }   # the arguments of every report since setstate, in order
QSET=$(J '{clear_tokens: [], source: "questions", tokens: {questions: "2"}, workspace: $W1}' | jq -cS .)        # the report of a count of 2 for the chef's workspace W1
QCLR=$(J '{clear_tokens: ["questions"], source: "questions", tokens: {}, workspace: $W1}' | jq -cS .)           # the report that clears it there
QOLD=$(J '{clear_tokens: ["questions"], source: "questions", tokens: {}, workspace: $W2}' --arg W2 "$W2" | jq -cS .)   # the report that retires it in W2
WSL=$(J '{result: {workspaces: [{workspace_id: $W1, number: 1, label: "chef", tokens: {questions: "9"}}, {workspace_id: $W2, number: 2, label: "old", tokens: {questions: "3", pr: "x"}},
  {workspace_id: "session:other", number: 3, label: "p", tokens: {pr: "x"}}]}}' --arg W2 "$W2")   # W2: a former chef's workspace that still holds a count
setstate; PI_SESSION_FILE=$SQ show
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(dos)" "0::warn: questions not shown: no_chef:0" "show: no chef recorded, no Rex call"
chefenv "$P1" "$SQ"
setstate; PI_SESSION_FILE=$SQ show
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(acts):$(sent)" "0:::workspace_report_metadata,workspace_list:$QSET" "show: the chef's count goes to its workspace as the token questions"
setstate "ANS_workspace_list=$WSL"; PI_SESSION_FILE=$SQ show
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(acts):$(sent)" "0:::workspace_report_metadata,workspace_list,workspace_report_metadata:$QSET|$QOLD" "show: a former chef workspace that survives loses its count, no other workspace gets a report"
setstate "ANS_workspace_list=$(errj rex_error)"; PI_SESSION_FILE=$SQ show
eq "$RC:$OUT:$(tail -n 1 "$TMP/stderr"):$(sent)" "0::warn: questions not retired: rex_error:$QSET" "show: a list that fails is one warn line, the chef's own count is written"
setstate "ANS_workspace_list=$WSL"; REX_BLOCK=$P3 PI_SESSION_FILE=$TMP/s/none.jsonl show; a=$RC:$(dos):$(cat "$TMP/stderr")
setstate "ANS_workspace_list=$WSL"; REX_BLOCK=$P3 PI_SESSION_FILE=$SQ show
eq "$a|$RC:$(dos):$(cat "$TMP/stderr")" "0:0:warn: questions not shown: not_chef_pane|0:0:warn: questions not shown: not_chef_pane" "show: a sibling pane of the chef's tab writes nothing, with an empty ledger or the chef's own"
setstate; PI_SESSION_FILE=$TMP/s/none.jsonl show; a=$RC:$(dos):$(cat "$TMP/stderr")
setstate; PI_SESSION_FILE='' show
eq "$a|$RC:$(dos):$(cat "$TMP/stderr")" "0:0:warn: questions not shown: not_chef_session|0:0:warn: questions not shown: not_chef_session" "show: another session in the chef's pane writes nothing"
chefenv "$P1" unavailable
setstate; PI_SESSION_FILE=$SQ show
eq "$RC:$(dos):$(cat "$TMP/stderr")" "0:0:warn: questions not shown: not_chef_session" "show: a chef whose session was not verified writes nothing"
chefenv "$P1" "$TMP/s/sid-z.jsonl"
setstate; PI_SESSION_FILE=$TMP/s/sid-z.jsonl show; a=$RC:$(sent)
chefenv "$P1" "$TMP/s/none.jsonl"
setstate; PI_SESSION_FILE=$TMP/s/none.jsonl show
eq "$a|$RC:$(cat "$TMP/stderr"):$(sent)" "0:$QCLR|0::$QCLR" "show: no open blocking question, or no ledger: the token is cleared"
setstate "ANS_workspace_list=$WSL"; PI_SESSION_FILE=$TMP/s/none.jsonl show
eq "$RC:$OUT:$(cat "$TMP/stderr"):$(sent)" "0:::$QCLR|$QOLD" "show: a new chef with no open blocking question retires the former workspace's count too"
chefenv "$P1" "$TMP/s/sid-x.jsonl"
setstate; PI_SESSION_FILE=$TMP/s/sid-x.jsonl show
eq "$RC:$OUT:$(dos):$(cat "$TMP/stderr")" "0::0:warn: questions not shown: ledger_unreadable" "show: an unreadable ledger is one warn line"
chefenv "$P1" "$SQ"
setstate "ANS_workspace_report_metadata=$(errj workspace_not_found)"; PI_SESSION_FILE=$SQ show
eq "$RC:$OUT:$(tail -n 1 "$TMP/stderr"):$(acts)" "0::warn: questions not shown: workspace_not_found:workspace_report_metadata" "show: a Rex failure is one warn line, exit 0"
setstate; RC=0; OUT=$(env -u CREWIT_MULTIPLEXER -u REX_BLOCK PI_SESSION_FILE="$SQ" bash "$SK/bin/questions-show.sh" 2>&1) || RC=$?
eq "$RC:$OUT:$(dos)" "0::0" "show: off Rex nothing"
show extra
eq "$RC:$OUT" "2:" "show: takes no argument"

assert "$(t test ! -e "$TMP/herdr.log")" "no herdr and no nc call on Rex: $(cat "$TMP/herdr.log" 2>/dev/null)"
echo ok
