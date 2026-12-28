#!/usr/bin/env bash
# Stub-rex check. Each assertion fails if the corresponding crew logic breaks. No live Rex, no agent launch.
# shellcheck disable=SC2016   # single-quoted jq filters: their $t, $p … are jq variables (J, args); hook texts run in the stub
set -euo pipefail
export LC_ALL=en_US.UTF-8
unset HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_BIN_PATH HERDR_SESSION CREWIT_MULTIPLEXER CREWIT_HOME CHEF_HOME REX_SERVER XDG_CONFIG_HOME WORKSPACE PI_SESSION_FILE TERM_PROGRAM   # never the caller's Rex server or real chef/crew state
HERE=$(cd "$(dirname "$0")" && pwd)
SKILL=${CREW_SKILL:-$HERE/../SKILL.md}
TMP=$(cd "$(mktemp -d)" && pwd -P); trap 'chmod -R u+w "$TMP" 2>/dev/null; rm -rf "$TMP"' EXIT   # physical: crew resolves its own physical path
export STUB=$TMP
mkdir -p "$TMP/bin" "$TMP/h/.omp/agent" "$TMP/cwd"
# crew and rex.sh run from a copy whose path has a space.
SK="$TMP/skill dir"; mkdir -p "$SK/bin"
cp "$HERE/crew" "$HERE/rex.sh" "$SK/bin/"
CREW=$SK/bin/crew
MC=$(env -u CREWIT_MULTIPLEXER -u REX_BLOCK bash -c 'source "$1" && printf %s "$TAB_MARKER_COORD"' _ "$CREW")   # crew's tab markers, sourced off Rex
MR=$(env -u CREWIT_MULTIPLEXER -u REX_BLOCK bash -c 'source "$1" && printf %s "$TAB_MARKER_RUN"' _ "$CREW")
rex_id()       { # $1=session|window|block $2=workspace name (≤ 4 characters) $3=tab or pane name (≤ 6 characters, "" for a session)
               #   → "$1:<hex of $2's bytes, left-padded with 0 to 8 digits>-0000-4000-8000-<hex of $3's bytes, padded to 12>"
  local w t
  w=$(printf '%s' "$2" | od -An -tx1 | tr -d ' \n'); t=$(printf '%s' "$3" | od -An -tx1 | tr -d ' \n')
  printf '%s:%s-0000-4000-8000-%s\n' "$1" "$(printf '%8s' "$w" | tr ' ' 0)" "$(printf '%12s' "$t" | tr ' ' 0)"; }
workspace_id() { rex_id session "$1" ''; }
tab_id()       { rex_id window "$1" "$2"; }
pane_id()      { rex_id block "$1" "$2"; }

last()   { printf '  last crew stdout: %s\n  last crew stderr: %s\n' "${OUT:-}" "$(cat "$TMP/stderr" 2>/dev/null)"; }
assert() { [[ $1 ]] || { echo "FAIL: $2"; last; exit 1; }; }
t()      { "$@" >/dev/null 2>&1 && echo y || true; }                     # command succeeded → non-empty
eq()     { [[ $1 == "$2" ]] || { printf 'FAIL: %s\n  got:  %s\n  want: %s\n' "$3" "$1" "$2"; last; exit 1; }; }
assert "$(t test -n "$MC" -a -n "$MR" -a "$MC" != "$MR")" "markers: TAB_MARKER_COORD and TAB_MARKER_RUN read from crew"
cnt()    { cut -f2 "$TMP/do.log" | grep -cxF -- "$1" || true; }          # rex do <action> calls since setstate
hc()     { grep -vc '^--autostart=false block inspect ' "$TMP/calls.log" || true; }   # rex calls since setstate but rex_caller's
nocall() { eq "$(hc)" 0 "$1: no rex call"; }
acts()   { cut -f2 "$TMP/do.log" | paste -sd, -; }                       # the actions since setstate
args()   { awk -F'\t' -v a="$1" '$2 == a { print $3 }' "$TMP/do.log" | jq -cS "${2:-.}"; }   # $1=action [$2=jq filter] → the arguments of each rex do $1
J()      { jq -cnS --arg PRE "$PRE" "${@:2}" "$1"; }                       # $1=jq filter of an expected arguments object, rest=extra jq options
errj()   { jq -cn --arg code "$1" '{error: {$code, message: "stub"}, id: "rex"}'; }
locks()  { grep -cxF "mkdir $1" "$TMP/fs.log" || true; }                  # lock acquisitions since setstate
run()    { RC=0; OUT=$("$CREW" "$@" 2>"$TMP/stderr") || RC=$?; L1=${OUT%%$'\n'*}; }
place()  { RC=0; OUT=$(bash -c 'c=$1; shift; source "$c"; pane_place "$@"' _ "$CREW" "$@" 2>"$TMP/stderr") || RC=$?; L1=${OUT%%$'\n'*}; }   # crew's pane_place: a crew sub tab with a reservation not started
cells()  { awk -F'|' '{ for (i = 2; i < NF; i++) { c = $i; gsub(/^ +| +$/, "", c); print c } }' <<<"$1"; }
row()    { grep "^| $1 |" "$REG"; }
cell()   { cells "$(row "$1")" | sed -n "$2p"; }                          # $2 = 1-based column (job=1)
keys()   { awk '{ for (i = 1; i <= NF; i++) sub(/=.*/, "", $i); print }' <<<"$1"; }  # "a=1 b=2" → "a b"
kv()     { local w ws; read -ra ws <<<"$L1"; for w in "${ws[@]}"; do [[ $w != "$1="* ]] || { printf '%s\n' "${w#*=}"; return; }; done; }
splits() { args pane_split '[.pane, .direction] | join(" ")' | tr -d '"' | paste -sd, -; }
split_new() { pane_id 1 "$(cat "$TMP/ids")"; }                           # the id the stub's last split returned
refuse() { # $1=what, rest = crew args → exit 2, no rex call, registry unchanged
  local what=$1 before; shift; before=$(cat "$REG"); setstate; run "$@"
  eq "$RC" 2 "$what: exit 2"; nocall "$what"; eq "$(cat "$REG")" "$before" "$what: registry unchanged"; }

AGENTS_DEFAULT="{\"result\":{\"agents\":[{\"name\":\"j1\",\"pane_id\":\"$(pane_id 1 2)\",\"tab_id\":\"$(tab_id 1 2)\",\"agent_status\":\"idle\"}]}}"
setstate() {  # rewrite the stub's state (defaults + KEY=VALUE overrides); reset the call logs and the wait queue
  {
    printf '%s=%q\n' AGENT_NAME j1 AGENT_STATUS idle AGENT_SEQ 5 TAB_LABEL x PROMPT_HOOK '' GIT_RC 0 GIT_STATUS '' AGENTS "$AGENTS_DEFAULT" RENAME_ERR '' \
      START_BUSY 2
    local kv; for kv; do printf '%s=%q\n' "${kv%%=*}" "${kv#*=}"; done
  } >"$TMP/state"
  : >"$TMP/calls.log"; : >"$TMP/do.log"; : >"$TMP/waits"; : >"$TMP/fs.log"
}
waits() { printf '%s\n' "$@" >"$TMP/waits"; }   # outcomes of successive `agent wait` calls: timeout|working|blocked|idle
# Id allocator for `tab_create` / `pane_split`: one counter (survives setstate) → tab_id 1 <n> / pane_id 1 <n>, n ≥ 101, never a seeded id (seeded ids are < 100).
# panes: "<pane> <tab>" per issued pane; tabs: "<tab> <number>" per issued tab.
echo 100 >"$TMP/ids"; : >"$TMP/panes"; : >"$TMP/tabs"

# rex stub: logs "$*" to calls.log; every `do` also logs "<action, or the module path>\t<action>\t<arguments JSON>" to do.log, runs HOOK_<action>
# (it sees $action, $args, err), then the action's arm. err <code> answers the error on stdout, as Rex does. block inspect: the block's session is its
# own id's (C6), its window the tab $STUB/panes holds for it, else tab 1 of its workspace; a block in GONE_PANES, or (PANEGET_LIVE) not in
# $STUB/panes, is not found. send-key and window move: logged. REX_DOWN: no server.
# State keys: SPLIT_PANE overrides the split result; *_ERR fail an action (CLOSE_ERR: only for the panes in CLOSE_PANES when set); GONE_TABS: tab_get /
# tab_close answer tab_not_found. pane_close and tab_close drop their panes from $STUB/panes; pane_list lists $STUB/panes.
# Self close (crew close): PANE_AGENTS="<pane>=<status> …" are agents addressed by pane id (agent_get, agent_wait; a pane id not listed → agent_not_found);
# PANEGET_LIVE: pane_get answers pane_not_found for a pane not in $STUB/panes; PANEGET_ERR fails pane_get; CLOSE_LOST: pane_close removes the pane,
# then fails; LASTPANE_CLOSES_TAB: a pane_close that empties its tab removes the tab (tab_get → tab_not_found), as Rex does; TABCLOSE_ERR fails tab_close.
cat >"$TMP/bin/rex" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STUB/calls.log"
# shellcheck source=/dev/null
source "$STUB/state"
[[ ${1:-} == --autostart=false ]] || { echo 'Error: stub: called without --autostart=false' >&2; exit 2; }
shift
[[ -z ${REX_DOWN:-} ]] || { echo 'Error: no Rex server is running' >&2; exit 4; }
rex_id()       { # $1=session|window|block $2=workspace name (≤ 4 characters) $3=tab or pane name (≤ 6 characters, "" for a session)
               #   → "$1:<hex of $2's bytes, left-padded with 0 to 8 digits>-0000-4000-8000-<hex of $3's bytes, padded to 12>"
  local w t
  w=$(printf '%s' "$2" | od -An -tx1 | tr -d ' \n'); t=$(printf '%s' "$3" | od -An -tx1 | tr -d ' \n')
  printf '%s:%s-0000-4000-8000-%s\n' "$1" "$(printf '%8s' "$w" | tr ' ' 0)" "$(printf '%12s' "$t" | tr ' ' 0)"; }
err()   { printf '{"error":{"code":"%s","message":"stub"},"id":"rex"}\n' "$1"; exit 0; }
agent() { printf '{"result":{"agent":{"name":"%s","pane_id":"%s","tab_id":"%s","agent_status":"%s","state_change_seq":%s}}}\n' "$AGENT_NAME" "${AGENT_PANE:-$(rex_id block 1 2)}" "$(rex_id window 1 2)" "$1" "$AGENT_SEQ"; }
next()  { local n; n=$(($(cat "$STUB/ids") + 1)); echo "$n" >"$STUB/ids"; echo "$n"; }
tabof() { awk -v p="$1" '$1 == p { t = $2 } END { print t }' "$STUB/panes"; }
pagent(){ printf '{"result":{"agent":{"name":"sub","pane_id":"%s","tab_id":"%s","agent_status":"%s","state_change_seq":1}}}\n' "$1" "$(tabof "$1")" "$2"; }
pstat() { local s=" ${PANE_AGENTS:-}"; [[ $s == *" $1="* ]] || return 1; s=${s#*" $1="}; printf '%s\n' "${s%% *}"; }   # $1=pane → its PANE_AGENTS status
case $1 in
  block)    [[ $2 == inspect && ${4:-} == --json ]] || { echo "Error: stub: $*" >&2; exit 2; }
            if [[ " ${GONE_PANES:-} " == *" $3 "* ]] || { [[ -n ${PANEGET_LIVE:-} ]] && ! grep -q "^$3 " "$STUB/panes"; }; then
              printf 'Error: block target "%s" not found\n' "$3" >&2; exit 3; fi
            t=$(tabof "$3"); w=${3#block:}; w=${w%-*}
            printf '{"session_id":"session:%s-000000000000","block":{"block_id":"%s","window_id":"%s"}}\n' "$w" "$3" "${t:-window:$w-000000000031}"; exit 0;;
  send-key) [[ $2 == -b && -n ${3:-} ]] || { echo "Error: stub: $*" >&2; exit 2; }; exit 0;;
  window)   [[ $2 == move && ${4:-} == --index && -n ${5:-} ]] || { echo "Error: stub: $*" >&2; exit 2; }; exit 0;;
  do)       ;;
  *)        echo "Error: stub: unknown command $1" >&2; exit 2;;
esac
if [[ $2 == */* ]]; then [[ $3 == --action && $5 == --args && $6 == - ]] || exit 2; action=$4
else [[ $3 == --args && $4 == - ]] || exit 2; action=$2; fi
args=$(cat); printf '%s\t%s\t%s\n' "$2" "$action" "$args" >>"$STUB/do.log"
hook=HOOK_$action; eval "${!hook:-}"
{ read -r pane; read -r tab; read -r target; } < <(jq -r '.pane // "", .tab // "", .target // ""' <<<"$args")
case $action in
  pane_get)     [[ " ${GONE_PANES:-} " != *" $pane "* ]] || err pane_not_found
                [[ -z ${PANEGET_ERR:-} ]] || err "$PANEGET_ERR"
                [[ -z ${PANEGET_LIVE:-} ]] || grep -q "^$pane " "$STUB/panes" || err pane_not_found
                t=$(tabof "$pane"); printf '{"result":{"pane":{"pane_id":"%s","tab_id":"%s","workspace_id":"%s","agent_status":"idle"}}}\n' "$pane" "${t:-$(rex_id window 1 2)}" "$(rex_id session 1 '')";;
  pane_split)   n=$(next); t=$(tabof "$pane"); [[ -z $t ]] || echo "$(rex_id block 1 "$n") $t" >>"$STUB/panes"
                printf '{"result":{"pane":{"pane_id":"%s"}}}\n' "${SPLIT_PANE-$(rex_id block 1 "$n")}";;
  tab_create)   n=$(next); p=$(rex_id block 1 "$n") t=$(rex_id window 1 "$n"); echo "$p $t" >>"$STUB/panes"; echo "$t $n" >>"$STUB/tabs"
                printf '{"result":{"tab":{"tab_id":"%s","number":%s},"root_pane":{"pane_id":"%s"}}}\n' "$t" "$n" "$p";;
  tab_get)      [[ " ${GONE_TABS:-} " != *" $tab "* ]] || err tab_not_found; [[ -z ${TABGET_ERR:-} ]] || err "$TABGET_ERR"
                [[ ! -f $STUB/tabs.gone ]] || ! grep -qxF -- "$tab" "$STUB/tabs.gone" || err tab_not_found
                n=$(awk -v t="$tab" '$1 == t { print $2 }' "$STUB/tabs")
                printf '{"result":{"tab":{"tab_id":"%s","number":%s,"label":"%s"}}}\n' "$tab" "${n:-2}" "$TAB_LABEL";;
  tab_list)     { echo "$(rex_id window 1 1) 1"; echo "$(rex_id window 1 2) 2"; cat "$STUB/tabs"; } |
                  jq -Rnc '{result:{tabs:[inputs | split(" ") | {tab_id:.[0], number:(.[1] | tonumber), label:"x"}]}}';;
  pane_rename)  [[ -z $RENAME_ERR ]] || err "$RENAME_ERR"; echo '{"result":{}}';;
  pane_close)   [[ -z ${CLOSE_ERR:-} || ( -n ${CLOSE_PANES:-} && " $CLOSE_PANES " != *" $pane "* ) ]] || err "$CLOSE_ERR"
                t=$(tabof "$pane")
                awk -v p="$pane" '$1 != p' "$STUB/panes" >"$STUB/panes.tmp"; /bin/mv "$STUB/panes.tmp" "$STUB/panes"
                if [[ -n ${LASTPANE_CLOSES_TAB:-} && -n $t ]] && ! awk -v t="$t" '$2 == t { f = 1 } END { exit !f }' "$STUB/panes"; then echo "$t" >>"$STUB/tabs.gone"; fi
                [[ -z ${CLOSE_LOST:-} ]] || err "$CLOSE_LOST"
                echo '{"result":{}}';;
  pane_list)    [[ -z ${PANELIST_ERR:-} ]] || err "$PANELIST_ERR"
                jq -Rnc '{result:{panes:[inputs | select(. != "") | split(" ") | {pane_id:.[0], tab_id:.[1]}]}}' <"$STUB/panes";;
  tab_close)    [[ " ${GONE_TABS:-} " != *" $tab "* ]] || err tab_not_found; [[ -z ${TABCLOSE_ERR:-} ]] || err "$TABCLOSE_ERR"
                awk -v t="$tab" '$2 != t' "$STUB/panes" >"$STUB/panes.tmp"; /bin/mv "$STUB/panes.tmp" "$STUB/panes"; echo '{"result":{}}';;
  pane_send_text|pane_layout|tab_rename) echo '{"result":{}}';;
  pane_read)    echo '{"result":{"text":"PANE-READ-TEXT"}}';;
  agent_list)   printf '%s\n' "$AGENTS";;
  agent_get)    if s=$(pstat "$target"); then pagent "$target" "$s"; exit 0; fi
                [[ $target == "$AGENT_NAME" ]] || err agent_not_found; agent "$AGENT_STATUS";;
  agent_start)  [[ -z ${START_ERR:-} ]] || err "$START_ERR"
                (($(cut -f2 "$STUB/do.log" | grep -cx agent_start) > START_BUSY)) || err agent_pane_busy; echo '{"result":{}}';;
  agent_prompt) [[ -n $(jq -r '.text // ""' <<<"$args") ]] || err empty_agent_prompt; eval "$PROMPT_HOOK"
                printf '{"result":{"pane_id":"%s"}}\n' "${AGENT_PANE:-$(rex_id block 1 2)}";;
  agent_wait)   s=''; if [[ $target == block:* ]]; then s=$(pstat "$target") || err agent_not_found; fi   # by pane id: a PANE_AGENTS agent
                { read -r w || w=''; cat >"$STUB/waits.next"; } <"$STUB/waits"; mv "$STUB/waits.next" "$STUB/waits"
                case $w in timeout) err timeout;; err:*) err "${w#err:}";; '') if [[ -n $s ]]; then pagent "$target" "$s"; else agent "$AGENT_STATUS"; fi;;
                  *) if [[ -n $s ]]; then pagent "$target" "$w"; else agent "$w"; fi;; esac;;
  agent_read)   echo '{"result":{"text":"AGENT-READ-TEXT"}}';;
  *)            err stub_unknown_command;;
esac
EOF
cat >"$TMP/bin/git" <<'EOF'
#!/usr/bin/env bash
# shellcheck source=/dev/null
source "$STUB/state"
case $1 in rev-parse) exit "$GIT_RC";; status) [[ -z $GIT_STATUS ]] || printf '%s\n' "$GIT_STATUS";; esac
EOF
# mkdir/ln/mv pass through to /bin, logged; $STUB/<cmd>.hook runs once before the next call, $STUB/<cmd>.fail fails it once.
cat >"$TMP/bin/mkdir" <<'EOF'
#!/bin/bash
c=${0##*/}; echo "$c $*" >>"$STUB/fs.log"
if [[ -f $STUB/$c.hook ]]; then h=$(cat "$STUB/$c.hook"); /bin/rm -f "$STUB/$c.hook"; eval "$h"; fi
if [[ -f $STUB/$c.fail ]]; then /bin/rm -f "$STUB/$c.fail"; echo "$c: stub failure" >&2; exit 1; fi
exec "/bin/$c" "$@"
EOF
cp "$TMP/bin/mkdir" "$TMP/bin/ln"; cp "$TMP/bin/mkdir" "$TMP/bin/mv"
chmod +x "$TMP/bin/"*
printf 'modelRoles:\n  default: prov/model-d:high\n  implementation: "@default"\n  review: prov/model-r:xhigh\n' >"$TMP/h/.omp/agent/config.yml"
REX_BLOCK=$(pane_id 1 1)
export PATH=$TMP/bin:$PATH CREWIT_HOME=$TMP/home HOME=$TMP/h REX_BLOCK REX_CONFIG=$TMP/cfg/init.lua CREWIT_REX_PASTE_WAIT_S=0
PRE="env -u HERDR_ENV -u HERDR_PANE_ID -u HERDR_TAB_ID -u HERDR_WORKSPACE_ID -u HERDR_SOCKET_PATH -u HERDR_BIN_PATH CREWIT_MULTIPLEXER=rex CREWIT_HOME=$CREWIT_HOME"
D=$CREWIT_HOME/smoke RP=$CREWIT_HOME/smoke/j1.report.md

# Registry fixture = SKILL §4 template with its "## Phase" placeholder → Phase 1 tab 5 (tab_id 1 5, pane_id 1 9) + row fix-auth.
REG=$TMP/crewit.md
HDR=$(awk '/^## 4\. Registry/{s=1} s && /^```/{if (p) exit; p=1; next} p' "$SKILL" | grep '^| job |')
awk '/^## 4\. Registry/{s=1} s && /^```/{if (p) exit; p=1; next} p' "$SKILL" | awk -v t="$(tab_id 1 5)" -v p="$(pane_id 1 9)" '
  /^## Phase/ { print "## Phase 1 — tab 5 «smoke·P1·plan» (" t ") · gate: approved"; next }
  /^\| job \|/ { print; print "| fix-auth | " p " | fix-auth | @implementation | prov/model-d | unavailable | reported | src/auth | - | tests pass | /r/fix-auth.report.md | bg_1 |"; next }
  { print }' >"$REG"
assert "$(t grep -q '^## Decisions & incidents' "$REG")" "fixture: SKILL §4 template not found in $SKILL"
assert "$(t grep -q '^| fix-auth |' "$REG")" "fixture: SKILL §4 template has a | job | header"
eq "$(cells "$HDR" | wc -l | tr -d ' ')" 12 "fixture: §4 header has 12 columns"

# usage
run; eq "$RC" 2 "no args → exit 2"
run bogus x; eq "$RC" 2 "unknown subcommand → exit 2"
run; assert "$(t grep -qF '  crew resume <run> <job> [--session <abs jsonl>] [--thinking <level>] [--model <exact id>]' "$TMP/stderr")" "usage: lists crew resume"

# init
setstate "GIT_STATUS= M a.txt"
cd "$TMP/cwd"
run init smoke --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC" 0 "init exit"
assert "$(t grep -q "^REGISTRY=$REG\$" "$D/crew.env")" "init: crew.env has REGISTRY"
assert "$(t test -f "$D/baseline.txt")" "init: baseline.txt exists"
assert "$(t grep -qxF "$(J '{tab: $t, label: $l}' --arg t "$(tab_id 1 1)" --arg l "${MC}🧑‍✈️ x")" <(args tab_rename))" "init: coord tab = marker 🧑‍✈️ + its label (no chef project)"
assert "$(t grep -q ' baseline=1$' <<<"$OUT")" "init: baseline=<n> in a repo"
RC=0; CREWIT_HOME="$TMP/a b" "$CREW" init smoke --registry "$REG" --session-id s --session-path p 2>/dev/null || RC=$?
eq "$RC" 2 "init: CREWIT_HOME with a space → exit 2"
setstate 'TAB_LABEL=🧑‍✈️ old'; run init smoke --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC,$(args tab_rename)" "0,$(J '{tab: $t, label: $l}' --arg t "$(tab_id 1 1)" --arg l "${MC}🧑‍✈️ old")" "init: an icon already there is not stacked"
setstate "TAB_LABEL=${MC}${MR}🧑‍✈️ ${MC}old"; run init smoke --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC,$(args tab_rename)" "0,$(J '{tab: $t, label: $l}' --arg t "$(tab_id 1 1)" --arg l "${MC}🧑‍✈️ old")" "init: markers and icon already there are not stacked"
mkdir -p "$TMP/chef/bin"; printf '#!/bin/sh\necho "project=proj chef_pane=-"\n' >"$TMP/chef/bin/chef"; chmod +x "$TMP/chef/bin/chef"   # crew's ../../chef/bin/chef
setstate; run init smoke --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC,$(args tab_rename)" "0,$(J '{tab: $t, label: $l}' --arg t "$(tab_id 1 1)" --arg l "${MC}🧑‍✈️ proj")" "init: coord tab = marker 🧑‍✈️ <chef project>"
rm -r "$TMP/chef"

# init 2 — not a git worktree (R3-1)
setstate GIT_RC=128
run init smoke --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC" 0 "init 2 exit"
eq "$(cat "$D/baseline.txt")" no-repo "init 2: baseline.txt"
assert "$(t grep -q ' baseline=no-repo$' <<<"$OUT")" "init 2: baseline=no-repo"
# init 3 — --nested (§4.3): no tab rename; crew.env and the output line as a plain init writes them
setstate
run init smoke --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC" 0 "init 3: plain init exit"
plain_env=$(cat "$D/crew.env") plain_out=$OUT
setstate
run init smoke --nested --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC" 0 "init 3: --nested exit"
eq "$(cnt tab_rename)" 0 "init 3: --nested renames no tab"
eq "$(cat "$D/crew.env")" "$plain_env" "init 3: --nested crew.env as before"
eq "$OUT" "$plain_out" "init 3: --nested output as before"

# ── pane (crew pane): a run has one run tab for its review and work jobs, sub-coordinators a tab of their own; a job gets a pane. The smoke registry and run-dir tab state are restored after the section ──
ag() { # name=pane=status … → an `agent list` JSON; each agent's tab_id is its pane's tab in the stub
  local a n p s tb out=''
  for a; do
    IFS='=' read -r n p s <<<"$a"; tb=$(awk -v p="$p" '$1 == p { t = $2 } END { print t }' "$TMP/panes")
    out+=${out:+,}$(jq -nc --arg n "$n" --arg p "$p" --arg t "$tb" --arg s "$s" '{name:$n, pane_id:$p, tab_id:$t, agent_status:$s}')
  done
  printf '{"result":{"agents":[%s]}}' "$out"; }
record()      { cat "$CREWIT_HOME/$1/$2.tab" 2>/dev/null || echo absent; }                      # $1=run $2=record → the tab record
closedpanes() { cat "$CREWIT_HOME/$1/closed.panes" 2>/dev/null | paste -sd, -; }               # $1=run → closed.panes, comma-joined
phline()      { awk -v p="## Phase $2 " -v t="($3)" 'index($0, p) == 1 && index($0, t) { print NR }' "$1" | paste -sd, -; }   # $1=registry $2=n $3=tab → line numbers
dline()       { grep -n '^## Decisions' "$1" | cut -d: -f1; }
tc()          { TC=$((TC + $(cnt tab_create))); }                                         # tab creates over the section
cp "$REG" "$TMP/reg.pane"; TC=0; /bin/mkdir -p "$TMP/layer" "$TMP/a b"
# pane 1 — create: first call → one tab create (marker 🔨 smoke, run CWD), no split, no pane rename; record, Phase line + header, reservation row
setstate; run pane smoke P2 work j1; tc
eq "$RC" 0 "pane 1: exit"
eq "$(keys "${L1%% label=*}") label" "tab_id number panes label" "pane 1: output keys (those of the removed tab verb)"
W=$(kv tab_id) WN=$(kv number) P1=$(kv panes)
eq "${L1##* label=}" "${MR}🔨 smoke" "pane 1: label TAB_MARKER_RUN 🔨 <run>"
eq "$(cnt tab_create),$(cnt pane_split),$(cnt pane_rename)" 1,0,0 "pane 1: one tab create, no split, no pane rename"
assert "$(t grep -qxF "$(J '{workspace: $w, cwd: $c, label: $l}' --arg w "$(workspace_id 1)" --arg c "$TMP/cwd" --arg l "${MR}🔨 smoke")" <(args tab_create))" "pane 1: tab create shape"
eq "$(record smoke run)" "tab_id=$W"$'\n'"panes=$P1" "pane 1: run.tab"
ph=$(phline "$REG" 2 "$W")
assert "$(t test -n "$ph" -a "$ph" -lt "$(dline "$REG")")" "pane 1: ## Phase 2 line with ($W) precedes ## Decisions"
eq "$(sed -n "${ph}p" "$REG")" "## Phase 2 — tab $WN «${MR}🔨 smoke» ($W) · gate: approved" "pane 1: Phase line"
eq "$(sed -n "$((ph + 1))p" "$REG")" "$HDR" "pane 1: registry header follows the Phase line"
eq "$(cell j1 2),$(cell j1 7)" "$P1," "pane 1: j1's row reserves the pane, task state empty"
assert "$(t grep -qF "pane: j1 → $P1 (new)" "$REG")" "pane 1: registry_log"
# pane 2 — split: j1 working in the root; two jobs → no tab create, root split right, then the second pane down; panes in job order
setstate "AGENTS=$(ag "j1=$P1=working")"; run pane smoke P2 work j2 j3; tc
eq "$RC,$(kv tab_id)" "0,$W" "pane 2: exit, same tab"
IFS=, read -r P2 P3 <<<"$(kv panes)"
eq "$(cnt tab_create),$(splits),$(cnt pane_close)" "0,$P1 right,$P2 down,0" "pane 2: no tab create, the split plan, no close"
eq "$(record smoke run)" "tab_id=$W"$'\n'"panes=$P1,$P2,$P3" "pane 2: record"
eq "$(phline "$REG" 2 "$W")" "$ph" "pane 2: no second Phase 2 line for the tab"
eq "$(cell j2 2),$(cell j3 2)" "$P2,$P3" "pane 2: rows"
# pane 3 — reuse: j2 validated → split right from j2's pane, then close it, in that order; the new pane takes its place; new Phase 3 line for the same tab
run row smoke j2 state validated
setstate "AGENTS=$(ag "j1=$P1=working" "j2=$P2=idle" "j3=$P3=working")"; run pane smoke P3 work j4; tc
eq "$RC" 0 "pane 3: exit"; P4=$(kv panes)
eq "$(cut -f2 "$TMP/do.log" | grep -E '^(tab_create|pane_split|pane_close)$' | paste -sd, -),$(args pane_split '[.pane, .direction, .cwd] | join(" ")' | tr -d '"'),$(args pane_close .pane | tr -d '"')" \
  "pane_split,pane_close,$P2 right $TMP/cwd,$P2" "pane 3: split from j2's pane, then close it"
eq "$(record smoke run)" "tab_id=$W"$'\n'"panes=$P1,$P4,$P3" "pane 3: three panes, the new one in j2's place"
eq "$(closedpanes smoke)" "$P2" "pane 3: the old pane in closed.panes"
ph3=$(phline "$REG" 3 "$W"); jr=$(grep -n '^| j4 |' "$REG" | cut -d: -f1)
assert "$(t test -n "$ph3" -a "$ph3" -lt "$jr" -a "$jr" -lt "$(dline "$REG")")" "pane 3: a Phase 3 line names the same tab, j4's row under it"
assert "$(t grep -qF "pane: j4 → $P4 (replaced $P2)" "$REG")" "pane 3: registry_log"
# pane 4 — idle is kept: j3 idle with row reported (settled) → the next job splits a fourth pane (root down); nothing closed
run row smoke j3 state reported
setstate "AGENTS=$(ag "j1=$P1=working" "j3=$P3=idle" "j4=$P4=working")"; run pane smoke P3 work j5; tc
P5=$(kv panes)
eq "$RC,$(splits),$(cnt pane_close)" "0,$P1 down,0" "pane 4: root split down, j3's pane not closed"
eq "$(record smoke run)" "tab_id=$W"$'\n'"panes=$P1,$P4,$P3,$P5" "pane 4: four panes"
# pane 5 — cap: four panes, none finished or free (j5 reserved, not started), five jobs need a fifth free slot → tab_full, no effect; once j3 is accepted one job replaces j3's pane
A5="AGENTS=$(ag "j1=$P1=working" "j3=$P3=idle" "j4=$P4=working")"
cp "$REG" "$TMP/reg.cap"; cp "$D/run.tab" "$TMP/run.cap"
setstate "$A5"; run pane smoke P3 work j6 x1 x2 x3 x4; tc
eq "$RC,$L1" "1,error=tab_full group=work tab_id=$W cap=8 need=5 panes=j1=busy,j4=busy,j3=settled,j5=busy" "pane 5: tab_full"
eq "$(cut -f2 "$TMP/do.log" | grep -cE '^(tab_create|pane_split|pane_close)$' || true)" 0 "pane 5: no tab create, split or close"
assert "$(t cmp -s "$REG" "$TMP/reg.cap")" "pane 5: registry byte-identical"; assert "$(t cmp -s "$D/run.tab" "$TMP/run.cap")" "pane 5: record byte-identical"
run row smoke j3 state accepted
setstate "$A5"; run pane smoke P3 work j6; tc
P6=$(kv panes)
eq "$RC,$(cut -f2 "$TMP/do.log" | grep -E '^(pane_split|pane_close)$' | paste -sd, -),$(args pane_split '[.pane, .direction, .cwd] | join(" ")' | tr -d '"'),$(args pane_close .pane | tr -d '"')" \
  "0,pane_split,pane_close,$P3 right $TMP/cwd,$P3" "pane 5: after accepted, j3's pane replaced"
eq "$(record smoke run)" "tab_id=$W"$'\n'"panes=$P1,$P4,$P6,$P5" "pane 5: record"
# pane 6 — one run tab: the review group joins the work jobs' tab (a fifth pane: the root split down); one tab create over the section so far
setstate; run pane smoke P3 review rv1; tc
RP1=$(kv panes)
eq "$RC,$(kv tab_id),$(cnt tab_create),$(splits)" "0,$W,0,$P1 down" "pane 6: review job in the run tab"
eq "$TC" 1 "pane 6: one tab create in the section"
eq "$(record smoke run),$(record smoke review)" "tab_id=$W"$'\n'"panes=$P1,$P4,$P6,$P5,$RP1,absent" "pane 6: run.tab, no review.tab"
eq "$(phline "$REG" 3 "$W")" "$ph3" "pane 6: no second Phase 3 line for the tab"
# pane 7 — single use (F3): one free pane (its row moved away) and one finished pane, two jobs → each taken once, free first
run row smoke j6 pane "$(pane_id 1 99)"; run row smoke j5 state stopped
setstate "AGENTS=$(ag "j1=$P1=working" "j4=$P4=working")"; run pane smoke P3 work j7 j8; tc
IFS=, read -r P7 P8 <<<"$(kv panes)"
eq "$RC,$(splits),$(args pane_close .pane | tr -d '"' | paste -sd, -)" "0,$P6 right,$P5 right,$P6,$P5" "pane 7: free, then finished pane replaced"
assert "$(t test -n "$P7" -a -n "$P8" -a "$P7" != "$P8")" "pane 7: distinct panes ($P7, $P8)"
eq "$(record smoke run)" "tab_id=$W"$'\n'"panes=$P1,$P4,$P7,$P8,$RP1" "pane 7: record"
# pane 8 — gone tab (F2/F6): the run tab closed outside crew (tab_not_found, its panes gone) → its panes in closed.panes, a new tab, the record rewritten
awk -v t="$W" '$2 != t' "$TMP/panes" >"$TMP/panes.tmp"; /bin/mv "$TMP/panes.tmp" "$TMP/panes"
setstate "GONE_TABS=$W"; run pane smoke P4 work j9
W2=$(kv tab_id) Q1=$(kv panes)
eq "$RC,$(cnt tab_create)" 0,1 "pane 8: a new tab"
assert "$(t test "$W2" != "$W")" "pane 8: another tab id"
eq "$(record smoke run)" "tab_id=$W2"$'\n'"panes=$Q1" "pane 8: record rewritten"
eq "$(closedpanes smoke)" "$P2,$P3,$P6,$P5,$P1,$P4,$P7,$P8,$RP1" "pane 8: the gone tab's panes recorded closed"
assert "$(t test -n "$(phline "$REG" 4 "$W2")")" "pane 8: Phase 4 line names the new tab"
# pane 9 — fail closed (F2): a tab get error other than tab_not_found, or a pane list error → no tab create, record and registry untouched
cp "$D/run.tab" "$TMP/run.f2"; cp "$REG" "$TMP/reg.f2"
for e in TABGET_ERR PANELIST_ERR; do
  setstate "$e=boom"; run pane smoke P4 work j10
  eq "$RC,$L1" "1,error=boom tab_id=$W2" "pane 9 ($e): fails"
  eq "$(cnt tab_create)" 0 "pane 9 ($e): no tab create"
  assert "$(t cmp -s "$D/run.tab" "$TMP/run.f2")" "pane 9 ($e): record untouched"; assert "$(t cmp -s "$REG" "$TMP/reg.f2")" "pane 9 ($e): registry untouched"
done
eq "$(cnt pane_list)" 1 "pane 9 (PANELIST_ERR): tab get, then pane list"
# the only recorded pane is now listed in another tab → not ours any more: a new tab, the moved pane not recorded closed, no tab close
sed "s|^$Q1 .*|$Q1 $(tab_id 1 99)|" "$TMP/panes" >"$TMP/panes.tmp"; /bin/mv "$TMP/panes.tmp" "$TMP/panes"
setstate; run pane smoke P4 work j10
W3=$(kv tab_id)
eq "$RC,$(cnt tab_create),$(cnt tab_close),$(cnt pane_close)" 0,1,0,0 "pane 9: a recorded pane in another tab → a new tab, nothing closed"
assert "$(t test -z "$(grep -x "$Q1" "$D/closed.panes" || true)")" "pane 9: a moved pane is not recorded closed"
# pane 10 — refusals: exit 2, no rex call, registry unchanged; the tab verb is gone
refuse "pane: bad group" pane smoke P4 other j11
refuse "pane: bad phase" pane smoke 4 work j11
refuse "pane: no job" pane smoke P4 work
refuse "pane: bad job name" pane smoke P4 work Bad
refuse "pane: job listed twice" pane smoke P4 work j11 j11
refuse "pane: nine jobs" pane smoke P4 work j11 j12 j13 j14 j15 j16 j17 j18 j19
refuse "pane: job with a registry row" pane smoke P4 work j11 j1
refuse "pane --cwd: relative" pane smoke P4 work j11 --cwd rel/dir
refuse "pane --cwd: missing directory" pane smoke P4 work j11 --cwd "$TMP/nope"
refuse "pane --cwd: whitespace" pane smoke P4 work j11 --cwd "$TMP/a b"
refuse "pane --cwd: no value" pane smoke P4 work j11 --cwd
refuse "pane --cwd: not last" pane smoke P4 work --cwd "$TMP/layer" j11
refuse "pane --cwd: unknown option" pane smoke P4 work j11 --dir "$TMP/layer"
refuse "the tab verb is removed" tab smoke P2 impl
assert "$(t grep -q '^usage:' "$TMP/stderr")" "the tab verb: usage"
# pane 11 — labels: 🔨 smoke through the four states; an old smoke·P2·impl label (a tab no record names) still relabels; COORD_TAB refused;
# a label with either marker, both, or none comes back with exactly TAB_MARKER_RUN and one icon
for st in working: 'decision-needed: !' 'validated: ✓' 'stopped: ✕'; do
  setstate 'TAB_LABEL=🔨 smoke ✓'; run label smoke "$W3" "${st%%:*}"
  eq "$RC,${OUT##* label=}" "0,${MR}🔨 smoke${st#*:}" "pane 11: label ${st%%:*}"
done
setstate 'TAB_LABEL=smoke'; run label smoke "$W3" working
eq "$RC,${OUT##* label=},$(args tab_rename)" "0,${MR}🔨 smoke,$(J '{tab: $t, label: $l}' --arg t "$W3" --arg l "${MR}🔨 smoke")" "pane 11: a label without marker and icon gets them"
setstate "TAB_LABEL=${MR}🔨 smoke"; run label smoke "$W3" working
eq "$RC,${OUT##* label=},$(cnt tab_rename)" "0,${MR}🔨 smoke,0" "pane 11: an unchanged label is not renamed"
setstate 'TAB_LABEL=smoke·P2·impl'; run label smoke "$(tab_id 1 5)" validated
eq "$RC,${OUT##* label=}" "0,${MR}🔨 smoke·P2·impl ✓" "pane 11: an old <run>·P<n>·<what> label relabels, marker and 🔨 added"
setstate 'TAB_LABEL=🔍 smoke·P2·review ✓'; run label smoke "$(tab_id 1 5)" working
eq "$RC,${OUT##* label=}" "0,${MR}🔍 smoke·P2·review" "pane 11: an old label keeps its icon, never two"
setstate "TAB_LABEL=${MC}${MR}🔍 ${MR}smoke·P2·review ✓"; run label smoke "$(tab_id 1 5)" decision-needed
eq "$RC,${OUT##* label=}" "0,${MR}🔍 smoke·P2·review !" "pane 11: stacked or wrong-level markers → one TAB_MARKER_RUN, one icon"
refuse "label: the coordinator tab" label smoke "$(tab_id 1 1)" validated
# a ✓ label goes back to working with the next crew pane (rename + Phase-line sync); a ! label stays
setstate 'TAB_LABEL=🔨 smoke ✓'; run pane smoke P4 work j11
eq "$RC,${OUT##* label=}" "0,${MR}🔨 smoke" "pane 11: ✓ cleared by crew pane"
assert "$(t grep -qxF "$(J '{tab: $t, label: $l}' --arg t "$W3" --arg l "${MR}🔨 smoke")" <(args tab_rename))" "pane 11: tab renamed back to working"
eq "$(grep '^## Phase' "$REG" | grep -F "($W3)" | grep -vcF "«${MR}🔨 smoke»" || true)" 0 "pane 11: Phase lines of the tab synced"
setstate "TAB_LABEL=${MR}🔨 smoke !"; run pane smoke P4 work j12
eq "$RC,${OUT##* label=},$(cnt tab_rename)" "0,${MR}🔨 smoke !,0" "pane 11: ! kept"
# pane 12 — nested run: own slug in the label, own record; the main run's tab untouched; a first call with two jobs (F3); its review job joins
# the same run tab; each sub-coordinator gets a tab of its own through crew sub, the only way to launch one
NREG=$TMP/nest.md; cp "$TMP/reg.pane" "$NREG"
setstate; run init nest --nested --registry "$NREG" --session-id sid-n --session-path /s/n.jsonl
eq "$RC" 0 "pane 12: init nest --nested"
cp "$D/run.tab" "$TMP/run.n"
setstate; run pane nest P1 work n1 n2
NR=$(kv tab_id); IFS=, read -r N1 N2 <<<"$(kv panes)"
eq "$RC,${OUT##* label=},$(cnt tab_create),$(cnt tab_rename),$(splits)" "0,${MR}🔨 nest,1,0,$N1 right" "pane 12: 🔨 nest created with the new root and one split, no tab renamed"
assert "$(t test -n "$N2" -a "$N1" != "$N2")" "pane 12: distinct panes"
setstate; run pane nest P1 review p1
eq "$RC,$(kv tab_id),$(cnt tab_create)" "0,$NR,0" "pane 12: the review job joins the run tab"
eq "$(record nest run),$(record nest review),$(record nest work)" "tab_id=$NR"$'\n'"panes=$N1,$N2,$(kv panes),absent,absent" "pane 12: nest/run.tab only"
cp "$CREWIT_HOME/nest/run.tab" "$TMP/nrun"
# crew sub: its own tab "╰ 🧑‍💼 <job>" (record default-<job>), then crew assign, crew start (role default) and crew send; one line job= pane= tab=
SBODY=$TMP/sub.body.md; printf 'TASK: coordinate layer x — acceptance: the layer lines\n' >"$SBODY"
setstate START_BUSY=0 AGENT_NAME=lay-x; waits working; run sub nest lay-x "$SBODY" --cwd "$TMP/layer"
NS=$(kv tab) NSP=$(kv pane)
eq "$RC,$(keys "$L1"),$(kv job),$(wc -l <<<"$OUT" | tr -d ' ')" "0,job pane tab,lay-x,1" "sub: one line job= pane= tab="
assert "$(t grep -qxF "$(J '{workspace: $w, cwd: $c, label: $l}' --arg w "$(workspace_id 1)" --arg c "$TMP/layer" --arg l "${MC}🧑‍💼 lay-x")" <(args tab_create))" "sub: tab create shape"
eq "$(cut -f2 "$TMP/do.log" | grep -E '^(tab_create|pane_split|pane_rename|agent_start|agent_prompt)$' | paste -sd, -),$(args pane_rename .pane),$(args agent_start .name),$(args agent_prompt .target)" \
  "tab_create,pane_rename,agent_start,agent_prompt,\"$NSP\",\"lay-x\",\"lay-x\"" "sub: the tab, then the start, then the assignment sent"
eq "$(args agent_start)" "$(J '{name: "lay-x", pane: $p, timeout: 60000, command: ($PRE + " omp --model @default --thinking high --worker")}' --arg p "$NSP")" "sub: started with role default"
eq "$(record nest default-lay-x)" "tab_id=$NS"$'\n'"panes=$NSP" "sub: nest/default-lay-x.tab"
eq "$(cells "$(grep '^| lay-x |' "$NREG")" | sed -n '2p;4p;7p' | paste -sd, -)" "$NSP,@default,working" "sub: row pane, role, state"
assert "$(t grep -q '^Mode: nested coordinator — you' <(head -n 1 "$CREWIT_HOME/nest/lay-x.assignment.md"))" "sub: the nested head assignment"
assert "$(t test "$NS" != "$NR" -a -n "$(phline "$NREG" 1 "$NS")")" "sub: its own tab and Phase line"
setstate START_BUSY=0 AGENT_NAME=lay-y; waits working; run sub nest lay-y "$SBODY"
NS2=$(kv tab)
eq "$RC,$(cnt tab_create),$(record nest default-lay-y)" "0,1,tab_id=$NS2"$'\n'"panes=$(kv pane)" "sub: a second sub-coordinator, a second tab of its own"
assert "$(t grep -qxF "$(J '{workspace: $w, cwd: $c, label: $l}' --arg w "$(workspace_id 1)" --arg c "$TMP/cwd" --arg l "${MC}🧑‍💼 lay-y")" <(args tab_create))" "sub: the second tab's label"
assert "$(t cmp -s "$CREWIT_HOME/nest/run.tab" "$TMP/nrun")" "pane 12: the run tab untouched"
assert "$(t cmp -s "$D/run.tab" "$TMP/run.n")" "pane 12: smoke/run.tab untouched"
# role default anywhere else → exit 2 naming crew sub, nothing done
for c in "pane nest P1 default lay-z" "assign nest lay-z $N1 default $SBODY" "start nest lay-z $N1 default" "assign nest lay-z $NSP default $SBODY" "start nest lay-z $NSP default"; do
  read -ra cs <<<"$c"; refuse "role default refused: $c" "${cs[@]}"
  assert "$(t grep -qF 'crew sub <run> <job> <body-file>' "$TMP/stderr")" "role default refused: $c: names crew sub"
done
refuse "sub: a job with a registry row" sub nest lay-x "$SBODY"
refuse "sub: no body file" sub nest lay-z "$TMP/nope.md"
refuse "sub: unknown option" sub nest lay-z "$SBODY" --tab x
refuse "sub: a value-less option" sub nest lay-z "$SBODY" --cwd
setstate; run assign nest lay-x "$NSP" default "$SBODY"
eq "$RC" 0 "assign default in its crew sub pane (an order to a running sub-coordinator)"
# an older run's shared sub-coordinator record default.tab: read only — its label, an order to its sub-coordinator, cleanup
printf '%s %s\n' "$(pane_id 1 70)" "$(tab_id 1 70)" >>"$TMP/panes"; printf '%s 70\n' "$(tab_id 1 70)" >>"$TMP/tabs"
printf 'tab_id=%s\npanes=%s\n' "$(tab_id 1 70)" "$(pane_id 1 70)" >"$CREWIT_HOME/nest/default.tab"
awk -v h="$HDR" -v t="$(tab_id 1 70)" -v p="$(pane_id 1 70)" '/^## Decisions/ { print "## Phase 1 — tab 70 «x» (" t ") · gate: approved"; print h; print "| lay-old | " p " | lay-old | @default |  |  | working |  |  |  |  |  |" } { print }' \
  "$NREG" >"$NREG.tmp"; /bin/mv "$NREG.tmp" "$NREG"
setstate "TAB_LABEL=${MR}🔨 x"; run label nest "$(tab_id 1 70)" working
eq "$RC,${OUT##* label=}" "0,${MC}🧑‍💼 lay-old" "old default.tab: TAB_MARKER_COORD 🧑‍💼 <first assigned job>"
setstate; run assign nest lay-old "$(pane_id 1 70)" default "$SBODY"
eq "$RC" 0 "old default.tab: an order to its sub-coordinator"
run row nest lay-old state stopped
setstate; run cleanup nest "$(tab_id 1 70)"
eq "$RC,$OUT,$(record nest default)" "0,closed=$(tab_id 1 70) gone= skipped= failed=,absent" "old default.tab: cleanup closes its tab, the record goes"
# the run tab's icon: every assigned pane review → 🔍; a plan pane among them → mixed → 🔨; a default role in a run tab is no shared icon → 🔨;
# a crew sub tab stays 🧑‍💼 <its job>
run row nest n1 role @review; run row nest n2 role @review
setstate 'TAB_LABEL=🔨 nest !'; run label nest "$NR" working
eq "$RC,${OUT##* label=}" "0,${MR}🔍 nest" "pane 12: all reviewers → 🔍 <run>"
run row nest p1 role @plan
setstate 'TAB_LABEL=🔍 nest'; run label nest "$NR" validated
eq "$RC,${OUT##* label=}" "0,${MR}🔨 nest ✓" "pane 12: mixed roles → 🔨 <run>"
run row nest n1 role @default; run row nest n2 role @default; run row nest p1 role @default
setstate 'TAB_LABEL=🔨 nest'; run label nest "$NR" working
eq "$RC,${OUT##* label=}" "0,${MR}🔨 nest" "pane 12: default in a run tab → 🔨 <run>"
setstate "TAB_LABEL=${MR}🔨 x"; run label nest "$NS2" decision-needed
eq "$RC,${OUT##* label=}" "0,${MC}🧑‍💼 lay-y !" "pane 12: a crew sub tab → TAB_MARKER_COORD 🧑‍💼 <its job>"
cp "$TMP/reg.pane" "$REG"; rm -f "$D/run.tab" "$D/closed.panes"   # the smoke run as before the section
# pane 13 — --cwd: the tab create, a split and a replace split start there; the run's CWD is not used
CWREG=$TMP/cw.md; cp "$TMP/reg.pane" "$CWREG"; setstate; run init cw --nested --registry "$CWREG" --session-id s --session-path p
setstate; run pane cw P1 work c1 c2 --cwd "$TMP/layer"
IFS=, read -r C1 _ <<<"$(kv panes)"
eq "$RC,$(args tab_create .cwd | grep -cxF "\"$TMP/layer\""),$(args pane_split .cwd | grep -cxF "\"$TMP/layer\"")" 0,1,1 \
  "pane 13: tab create and split carry --cwd"
run row cw c1 state stopped
setstate; run pane cw P1 work c3 --cwd "$TMP/layer"
eq "$RC,$(args pane_split '[.pane, .direction, .cwd] | join(" ")' | grep -cxF "\"$C1 right $TMP/layer\""),$(args pane_close .pane | grep -cxF "\"$C1\"")" 0,1,1 "pane 13: the replace split carries --cwd"
eq "$(grep -c -- "\"cwd\":\"$TMP/cwd\"" "$TMP/do.log" || true)" 0 "pane 13: the run's CWD is not used"
# pane 14 — replace rollback (F4): three busy panes and one finished; the old pane's close fails → only the new pane is closed, the record as it was
RBREG=$TMP/rb.md; cp "$TMP/reg.pane" "$RBREG"; setstate; run init rb --nested --registry "$RBREG" --session-id s --session-path p
setstate; run pane rb P1 work a1 a2 a3 a4; TB=$(kv tab_id); IFS=, read -r Q1 Q2 Q3 Q4 <<<"$(kv panes)"
run row rb a4 state stopped
AF="AGENTS=$(ag "a1=$Q1=working" "a2=$Q2=working" "a3=$Q3=working")"
cp "$CREWIT_HOME/rb/run.tab" "$TMP/run.rb"; cp "$RBREG" "$TMP/reg.rb"
setstate "$AF" CLOSE_ERR=boom "CLOSE_PANES=$Q4"; run pane rb P1 work a5; new=$(split_new)
eq "$RC,$L1" "1,error=boom tab_id=$TB step=close pane=$Q4 rolled_back=$new" "pane 14: close fails, rolled back"
eq "$(cut -f2 "$TMP/do.log" | grep -E '^(pane_split|pane_close)$' | paste -sd, -),$(splits),$(args pane_split .cwd),$(args pane_close .pane | tr -d '"' | paste -sd, -)" \
  "pane_split,pane_close,pane_close,$Q4 right,\"$TMP/cwd\",$Q4,$new" "pane 14: split, failed close, close of the new pane"
assert "$(t cmp -s "$CREWIT_HOME/rb/run.tab" "$TMP/run.rb")" "pane 14: record as it was"
assert "$(t cmp -s "$RBREG" "$TMP/reg.rb")" "pane 14: registry untouched"; eq "$(closedpanes rb)" "" "pane 14: nothing recorded closed"
# … and the rollback close fails too → both panes stay recorded, the new one as the orphan, the orphan reported, nothing allocated
setstate "$AF" CLOSE_ERR=boom; run pane rb P1 work a5; new=$(split_new)
eq "$RC,$L1" "1,error=boom tab_id=$TB step=close pane=$Q4 orphan=$new close_error=boom" "pane 14: rollback fails"
eq "$(record rb run)" "tab_id=$TB"$'\n'"panes=$Q1,$Q2,$Q3,$Q4,$new"$'\n'"orphan=$new" "pane 14: both panes recorded, the orphan marked"
assert "$(t cmp -s "$RBREG" "$TMP/reg.rb")" "pane 14: no reservation"
# recovery (F4): the next call first observes the orphan (pane list, agent list), then closes it; that close failing → recovery_required,
# nothing allocated, record and registry kept
cp "$CREWIT_HOME/rb/run.tab" "$TMP/run.rb2"
setstate "$AF" CLOSE_ERR=boom; run pane rb P1 work a5
eq "$RC,$L1" "1,error=recovery_required group=work tab_id=$TB orphan=$new" "pane 14: orphan close fails → recovery_required"
eq "$(acts),$(args pane_list .workspace),$(args pane_close .pane),$(hc)" "pane_list,agent_list,pane_close,\"$(workspace_id 1)\",\"$new\",3" "pane 14: only the orphan observed and closed, nothing allocated"
assert "$(t cmp -s "$CREWIT_HOME/rb/run.tab" "$TMP/run.rb2")" "pane 14: record kept"; assert "$(t cmp -s "$RBREG" "$TMP/reg.rb")" "pane 14: registry kept"
# … the orphan closes → cleared and recorded closed; the call then allocates as usual (a4's finished pane replaced)
setstate "$AF"; run pane rb P1 work a5; Q5=$(kv panes)
eq "$RC,$(cut -f2 "$TMP/do.log" | grep -E '^(tab_create|pane_split|pane_close)$' | paste -sd, -),$(args pane_close .pane | tr -d '"' | paste -sd, -),$(args pane_split '[.pane, .direction, .cwd] | join(" ")' | tr -d '"')" \
  "0,pane_close,pane_split,pane_close,$new,$Q4,$Q4 right $TMP/cwd" "pane 14: orphan closed, then the usual replace"
eq "$(record rb run),$(closedpanes rb)" "tab_id=$TB"$'\n'"panes=$Q1,$Q2,$Q3,$Q5,$new,$Q4" "pane 14: four panes, orphan cleared, both recorded closed"
# pane 15 — cleanup keeps a busy recorded tab (c1 working): only the finished pane (c4 validated) closes; the settled one (c3 idle, reported) stays
CLREG=$TMP/cl.md; cp "$TMP/reg.pane" "$CLREG"; setstate; run init cl --nested --registry "$CLREG" --session-id s --session-path p
setstate; run pane cl P1 work c1 c3 c4; T=$(kv tab_id); IFS=, read -r A B C <<<"$(kv panes)"
run row cl c1 state working; run row cl c3 state reported; run row cl c4 state validated
setstate "AGENTS=$(ag "c1=$A=working" "c3=$B=idle" "c4=$C=idle")"; run cleanup cl "$T"
eq "$RC,$OUT" "0,closed= gone= skipped=$T:c1=working failed= closed_panes=$C" "pane 15: cleanup output"
eq "$(cut -f2 "$TMP/do.log" | grep -E '^(pane|tab)_close$' | paste -sd, -),$(args pane_close .pane)" "pane_close,\"$C\"" "pane 15: only the finished pane closed, no tab close"
eq "$(record cl run),$(closedpanes cl)" "tab_id=$T"$'\n'"panes=$A,$B,$C" "pane 15: record without that pane, closed.panes"
assert "$(t test -z "$(grep -F "($T)" "$CLREG" | grep ' · closed$' || true)")" "pane 15: Phase line not closed"
# pane 16 — an unstarted reservation keeps its recorded tab (F1; here the sub-coordinator tab); once stopped, the tab closes
setstate; place cl P1 default r1; RT=$(kv tab_id) RR=$(kv panes)
setstate "AGENTS=$(ag "c1=$A=working" "c3=$B=idle")"; run cleanup cl "$RT"
eq "$RC,$OUT" "0,closed= gone= skipped=$RT:r1=busy failed=" "pane 16: reserved, not started → skipped"
eq "$(cut -f2 "$TMP/do.log" | grep -cE '^(pane|tab)_close$' || true),$(record cl default-r1)" "0,tab_id=$RT"$'\n'"panes=$RR" "pane 16: nothing closed, record kept"
run row cl r1 state stopped
setstate "AGENTS=$(ag "c1=$A=working" "c3=$B=idle")"; run cleanup cl "$RT"
eq "$RC,$OUT" "0,closed=$RT gone= skipped= failed=" "pane 16: stopped reservation → tab closed"
eq "$(record cl default-r1),$(closedpanes cl)" "absent,$C,$RR" "pane 16: record removed, its pane recorded closed"
# pane 17 — a pane close error: failed=<pane>:<code>, exit 1, the pane stays recorded
run row cl c3 state accepted
setstate "AGENTS=$(ag "c1=$A=working" "c3=$B=idle")" CLOSE_ERR=boom; run cleanup cl "$T"
eq "$RC,$OUT" "1,error=tab_close closed= gone= skipped=$T:c1=working failed=$B:boom" "pane 17: pane close error"
eq "$(record cl run)" "tab_id=$T"$'\n'"panes=$A,$B" "pane 17: the pane stays recorded"
# pane 18 — cleanup at run end, nothing blocking: the run tab and the sub-coordinator tab closed, Phase lines closed, panes in closed.panes, records gone
setstate; place cl P2 default r2; R2=$(kv tab_id) R2P=$(kv panes)
run row cl c1 state stopped; run row cl r2 state stopped
setstate "AGENTS=$(ag "c1=$A=idle" "c3=$B=idle")"; run cleanup cl
eq "$RC,$OUT" "0,closed=$(tab_id 1 5),$T,$R2 gone= skipped= failed=" "pane 18: run end"
for tb in "$T" "$R2"; do assert "$(t grep -q "^## Phase .*($tb) .* · closed\$" "$CLREG")" "pane 18: Phase line of $tb closed"; done
eq "$(record cl run),$(record cl default-r2),$(closedpanes cl)" "absent,absent,$C,$RR,$A,$B,$R2P" "pane 18: records gone, panes recorded closed"
# pane 19 — a recorded tab closed outside crew is gone (F6): its absent panes go to closed.panes, its record is removed; a pane list error
# (before the tab close, or after it found the tab gone) → failed=<tab>:<code>, exit 1, record and Phase line kept for the next cleanup
setstate; run pane cl P3 work g1; G=$(kv tab_id) GP=$(kv panes)
run row cl g1 state stopped
setstate "GONE_TABS=$G" PANELIST_ERR=boom; run cleanup cl "$G"
eq "$RC,$OUT" "1,error=tab_close closed= gone= skipped= failed=$G:boom" "pane 19: snapshot fails"
eq "$(record cl run),$(cnt tab_close)" "tab_id=$G"$'\n'"panes=$GP,0" "pane 19: snapshot fails → record kept, no tab close"
# shellcheck disable=SC2016   # the hook text is expanded by the stub, when tab_close runs
setstate "GONE_TABS=$G" 'HOOK_tab_close=awk -v t="$(jq -r .tab <<<"$args")" '\''$2 != t'\'' "$STUB/panes" >"$STUB/panes.tmp"; /bin/mv "$STUB/panes.tmp" "$STUB/panes"; echo PANELIST_ERR=boom >>"$STUB/state"'
run cleanup cl "$G"
eq "$RC,$OUT" "1,error=tab_close closed= gone= skipped= failed=$G:boom" "pane 19: gone tab, pane list fails"
eq "$(record cl run),$(closedpanes cl)" "tab_id=$G"$'\n'"panes=$GP,$C,$RR,$A,$B,$R2P" "pane 19: gone tab, pane list fails → record kept, nothing recorded closed"
assert "$(t test -z "$(grep -F "($G)" "$CLREG" | grep ' · closed$' || true)")" "pane 19: Phase line left open for a retry"
setstate "GONE_TABS=$G"; run cleanup cl "$G"
eq "$RC,$OUT" "0,closed= gone=$G skipped= failed=" "pane 19: gone"
eq "$(record cl run),$(closedpanes cl)" "absent,$C,$RR,$A,$B,$R2P,$GP" "pane 19: record removed, its pane recorded closed"
assert "$(t grep -q "^## Phase 3 .*($G) .* · closed\$" "$CLREG")" "pane 19: Phase line closed"
# pane 20 — moved panes (F2/F6): cleanup closes and records closed only panes still in its tab; one moved to another tab is only dropped from the record
MPREG=$TMP/mp.md; cp "$TMP/reg.pane" "$MPREG"; setstate; run init mp --nested --registry "$MPREG" --session-id s --session-path p
setstate; run pane mp P1 work m1 m2; MT=$(kv tab_id); IFS=, read -r M1 M2 <<<"$(kv panes)"
run row mp m1 state working; run row mp m2 state stopped
sed "s|^$M2 .*|$M2 $(tab_id 1 98)|" "$TMP/panes" >"$TMP/panes.tmp"; /bin/mv "$TMP/panes.tmp" "$TMP/panes"
setstate "AGENTS=$(ag "m1=$M1=working")"; run cleanup mp "$MT"
eq "$RC,$OUT" "0,closed= gone= skipped=$MT:m1=working failed=" "pane 20: busy tab, its finished pane moved away"
eq "$(cnt pane_close),$(record mp run),$(closedpanes mp)" "0,tab_id=$MT"$'\n'"panes=$M1," "pane 20: the moved pane not closed, dropped from the record, not recorded closed"
# … a whole-tab close (another run's run tab): the finished pane closes with its tab; the moved pane, working in another tab, is not recorded closed
MQREG=$TMP/mq.md; cp "$TMP/reg.pane" "$MQREG"; setstate; run init mq --nested --registry "$MQREG" --session-id s --session-path p
setstate; run pane mq P1 work m3 m4; MPT=$(kv tab_id); IFS=, read -r M3 M4 <<<"$(kv panes)"
run row mq m3 state stopped; run row mq m4 state working
sed "s|^$M4 .*|$M4 $(tab_id 1 98)|" "$TMP/panes" >"$TMP/panes.tmp"; /bin/mv "$TMP/panes.tmp" "$TMP/panes"
setstate "AGENTS=$(ag "m4=$M4=working")"; run cleanup mq "$MPT"
eq "$RC,$OUT" "0,closed=$MPT gone= skipped= failed=" "pane 20: tab closed"
eq "$(record mq run),$(closedpanes mq)" "absent,$M3" "pane 20: only the pane closed with the tab recorded closed"
assert "$(t grep -qxF "$M4 $(tab_id 1 98)" "$TMP/panes")" "pane 20: the moved pane still open"
# pane 21 — orphan recovery observes first (F2/F6): an orphan with an agent on it is never closed (recovery_required, nothing allocated);
# one moved to another tab is only dropped from the record (never closed, never in closed.panes) and the call goes on
run row rb a3 state stopped
setstate "AGENTS=$(ag "a1=$Q1=working" "a2=$Q2=working" "a5=$Q5=working")" CLOSE_ERR=boom; run pane rb P1 work a6; O=$(split_new)
eq "$RC,$(record rb run)" "1,tab_id=$TB"$'\n'"panes=$Q1,$Q2,$Q3,$Q5,$O"$'\n'"orphan=$O" "pane 21: an orphan recorded"
cp "$CREWIT_HOME/rb/run.tab" "$TMP/run.rb3"; cp "$RBREG" "$TMP/reg.rb3"
setstate "AGENTS=$(ag "a1=$Q1=working" "a2=$Q2=working" "a5=$Q5=working" "x=$O=working")"; run pane rb P1 work a6
eq "$RC,$L1" "1,error=recovery_required group=work tab_id=$TB orphan=$O" "pane 21: an agent on the orphan → recovery_required"
eq "$(cnt pane_close),$(cnt pane_split),$(cnt tab_create)" "0,0,0" "pane 21: occupied orphan not closed, nothing allocated"
assert "$(t cmp -s "$CREWIT_HOME/rb/run.tab" "$TMP/run.rb3")" "pane 21: record kept"; assert "$(t cmp -s "$RBREG" "$TMP/reg.rb3")" "pane 21: registry kept"
sed "s|^$O .*|$O $(tab_id 1 98)|" "$TMP/panes" >"$TMP/panes.tmp"; /bin/mv "$TMP/panes.tmp" "$TMP/panes"
setstate "AGENTS=$(ag "a1=$Q1=working" "a2=$Q2=working" "a5=$Q5=working" "x=$O=working")"; run pane rb P1 work a6; Q6=$(kv panes)
eq "$RC,$(cut -f2 "$TMP/do.log" | grep -E '^(tab_create|pane_split|pane_close)$' | paste -sd, -),$(args pane_split '[.pane, .direction, .cwd] | join(" ")' | tr -d '"'),$(args pane_close .pane | tr -d '"')" \
  "0,pane_split,pane_close,$Q3 right $TMP/cwd,$Q3" "pane 21: the moved orphan not closed, then the usual replace"
eq "$(record rb run)" "tab_id=$TB"$'\n'"panes=$Q1,$Q2,$Q6,$Q5" "pane 21: the moved orphan dropped from the record, orphan cleared"
assert "$(t test -z "$(grep -x "$O" "$CREWIT_HOME/rb/closed.panes" || true)")" "pane 21: the moved orphan not recorded closed"
assert "$(t grep -qxF "$O $(tab_id 1 98)" "$TMP/panes")" "pane 21: the moved orphan still open"
# pane 22 — a reservation moved into a recorded tab keeps it (F1): no whole-tab close; only the tab's recorded finished pane closes
MIREG=$TMP/mi.md; cp "$TMP/reg.pane" "$MIREG"; setstate; run init mi --nested --registry "$MIREG" --session-id s --session-path p
setstate; run pane mi P1 work n1; NT=$(kv tab_id) N1=$(kv panes)
setstate; place mi P1 default n2; NR=$(kv tab_id) N2=$(kv panes)
run row mi n1 state stopped
sed "s|^$N2 .*|$N2 $NT|" "$TMP/panes" >"$TMP/panes.tmp"; /bin/mv "$TMP/panes.tmp" "$TMP/panes"
setstate "AGENTS=$(ag)"; run cleanup mi "$NT"
eq "$RC,$OUT" "0,closed= gone= skipped=$NT:n2=busy failed= closed_panes=$N1" "pane 22: the moved-in reservation blocks the tab close"
eq "$(cnt tab_close),$(record mi run),$(record mi default-n2)" "0,tab_id=$NT"$'\n'"panes=,tab_id=$NR"$'\n'"panes=$N2" \
  "pane 22: no tab close; the run record without its closed pane, the sub-coordinator record untouched"
assert "$(t grep -qxF "$N2 $NT" "$TMP/panes")" "pane 22: the reserved pane still open"
# pane 23 — an in-flight run (review.tab and work.tab from before the run tab): crew pane keeps each group in its own old tab, its labels keep
# their old shape, cleanup closes them; an old tab gone → its record goes and the run tab takes that group's jobs
OLREG=$TMP/ol.md; cp "$TMP/reg.pane" "$OLREG"; setstate; run init ol --nested --registry "$OLREG" --session-id s --session-path p
OL=$CREWIT_HOME/ol
printf '%s %s\n' "$(pane_id 1 60)" "$(tab_id 1 60)" "$(pane_id 1 61)" "$(tab_id 1 61)" >>"$TMP/panes"; printf '%s %s\n' "$(tab_id 1 60)" 60 "$(tab_id 1 61)" 61 >>"$TMP/tabs"
printf 'tab_id=%s\npanes=%s\n' "$(tab_id 1 60)" "$(pane_id 1 60)" >"$OL/review.tab"; printf 'tab_id=%s\npanes=%s\n' "$(tab_id 1 61)" "$(pane_id 1 61)" >"$OL/work.tab"
run row ol ol-r pane "$(pane_id 1 60)" role @review state working; run row ol ol-w pane "$(pane_id 1 61)" role @implementation state validated
setstate "AGENTS=$(ag "ol-r=$(pane_id 1 60)=working")"; run pane ol P2 review ol-r2; OR2=$(kv panes)
eq "$RC,$(kv tab_id),$(cnt tab_create),$(splits)" "0,$(tab_id 1 60),0,$(pane_id 1 60) right" "pane 23: review job in the old review tab"
eq "$(record ol review),$(record ol run)" "tab_id=$(tab_id 1 60)"$'\n'"panes=$(pane_id 1 60),$OR2,absent" "pane 23: review.tab kept, no run.tab"
setstate "AGENTS=$(ag "ol-r=$(pane_id 1 60)=working")"; run pane ol P2 work ol-w2; OW2=$(kv panes)
eq "$RC,$(kv tab_id),$(cnt tab_create),$(cut -f2 "$TMP/do.log" | grep -E '^(pane_split|pane_close)$' | paste -sd, -),$(args pane_split .pane),$(args pane_close .pane)" \
  "0,$(tab_id 1 61),0,pane_split,pane_close,\"$(pane_id 1 61)\",\"$(pane_id 1 61)\"" "pane 23: work job in the old work tab, the finished pane replaced"
eq "$(record ol work)" "tab_id=$(tab_id 1 61)"$'\n'"panes=$OW2" "pane 23: work.tab kept"
setstate 'TAB_LABEL=🔍 ol·review'; run label ol "$(tab_id 1 60)" validated
eq "$RC,${OUT##* label=}" "0,${MR}🔍 ol·review ✓" "pane 23: the old review tab's label"
setstate 'TAB_LABEL=🔨 ol·work'; run label ol "$(tab_id 1 61)" stopped
eq "$RC,${OUT##* label=}" "0,${MR}🔨 ol·work ✕" "pane 23: the old work tab's label"
awk -v t="$(tab_id 1 61)" '$2 != t' "$TMP/panes" >"$TMP/panes.tmp"; /bin/mv "$TMP/panes.tmp" "$TMP/panes"
setstate "GONE_TABS=$(tab_id 1 61)"; run pane ol P3 work ol-w3; OT=$(kv tab_id)
eq "$RC,${OUT##* label=},$(cnt tab_create)" "0,${MR}🔨 ol,1" "pane 23: old work tab gone → a new run tab"
eq "$(record ol work),$(record ol run),$(closedpanes ol)" "absent,tab_id=$OT"$'\n'"panes=$(kv panes),$(pane_id 1 61),$OW2" "pane 23: work.tab removed, run.tab written, the gone panes recorded closed"
setstate; run pane ol P3 review ol-r3
eq "$RC,$(kv tab_id)" "0,$(tab_id 1 60)" "pane 23: review jobs stay in the old review tab while it lasts"
for j in ol-r ol-r2 ol-r3 ol-w3; do run row ol "$j" state stopped; done
setstate "GONE_TABS=$(tab_id 1 61)"; run cleanup ol
eq "$RC,$OUT" "0,closed=$(tab_id 1 5),$(tab_id 1 60),$OT gone=$(tab_id 1 61) skipped= failed=" "pane 23: cleanup closes the old tab and the run tab"
eq "$(record ol review),$(record ol run)" "absent,absent" "pane 23: records gone"

# fixtures for the sections below: IMPL = the run tab (j1 reserved in its root), REV = the sub-coordinator tab (rv1 reserved)
setstate; run pane smoke P2 work j1; IMPL=$(kv tab_id) IMPLN=$(kv number) IP=$(kv panes)
setstate; place smoke P3 default rv1; REV=$(kv tab_id)

# label — an old phase tab (tab_id 1 5, no record names it): its text kept, marker and 🔨 added, ≤28 chars after "<marker>🔨 "
setstate 'TAB_LABEL=verylongrunx·P2·averyverylongrolename'
before=$(row fix-auth)
run label smoke "$(tab_id 1 5)" validated
eq "$RC" 0 "label exit"
lab=${OUT#* label=}; txt=${lab#"${MR}🔨 "}
assert "$(t test "$txt" != "$lab" -a "${#txt}" -le 28)" "label: marker 🔨, then ≤28 chars ($lab)"
eq "${txt: -2}" " ✓" "label: validated suffix"
eq "${txt:0:16}" "verylongrunx·P2·" "label: run and phase intact"
assert "$(t grep -qxF "$(J '{tab: $t, label: $l}' --arg t "$(tab_id 1 5)" --arg l "$lab")" <(args tab_rename))" "label: tab renamed"
assert "$(t grep -qF "«${lab}» ($(tab_id 1 5))" "$REG")" "label: Phase line «label» synced"
eq "$(row fix-auth)" "$before" "label: task state untouched"
# label — not a crew label → refused, nothing renamed
setstate
run label smoke "$(tab_id 1 5)" validated
eq "$RC" 1 "label not-crew: exit"; eq "${L1%% *}" error=not_a_crew_label "label not-crew: error"
eq "$(cnt tab_rename)" 0 "label not-crew: no tab rename"

# row
before=$(row fix-auth)
run row smoke fix-auth state working watcher bg_9
eq "$OUT" "job=fix-auth changed=state,watcher" "row output"
eq "$(paste -d'|' <(cells "$before") <(cells "$(row fix-auth)") | awk -F'|' '$1 != $2 {print NR}' | paste -sd, -)" "7,12" "row: only state and watcher cells change"
eq "$(cell fix-auth 7),$(cell fix-auth 12)" "working,bg_9" "row: new values"
run row smoke fix-auth bogus x; eq "$RC" 2 "row: unknown key → exit 2"
before=$(row fix-auth)
run row smoke fix-auth watcher "" state reported
eq "$OUT" "job=fix-auth changed=watcher,state" "row empty value: output"
eq "$(paste -d'|' <(cells "$before") <(cells "$(row fix-auth)") | awk -F'|' '$1 != $2 {print NR}' | paste -sd, -)" "7,12" "row empty value: only state and watcher cells change"
eq "$(cell fix-auth 7),$(cell fix-auth 12)" "reported," "row empty value: watcher emptied, state set"

# assign
BODY=$TMP/j1.body.md
printf 'TASK: do the thing — acceptance: it is done\nOWNED PATHS (write only here): /x/a\nREAD-ONLY DEPS: none\nFORBIDDEN SHARED RESOURCES: none\nPROTECTED BASELINE (do not touch or revert): none\nRULES (binding — these override your defaults; a conflict is a BLOCKER): none\nGREEN CHECK (run last; you are the only writer; compile/lint only, never the test suite): bash -n /x/a\n' >"$BODY"
setstate
run assign smoke j1 "$(pane_id 1 2)" implementation "$BODY"
eq "$OUT" "assignment=$D/j1.assignment.md report=$RP model=prov/model-d" "assign output"
A=$D/j1.assignment.md
assert "$(t grep -q '^Mode: worker' "$A")" "assign: Mode: worker"
eq "$(grep -c 'EXECUTION SURFACE — \[A\]' "$A" || true)" 1 "assign: one [A] surface"
eq "$(grep -c 'EXECUTION SURFACE — \[B\]' "$A" || true)" 0 "assign: no [B] surface"
assert "$(t grep -qx 'INVIOLABLE RULES' "$A")" "assign: INVIOLABLE RULES"
while IFS= read -r l; do assert "$(t grep -qxF -- "$l" "$A")" "assign: body line: $l"; done <"$BODY"
assert "$(t grep -qF "absolute path): $RP. " "$A")" "assign: report path"
assert "$(t grep -qF "OMP session id sid-1, session path /s/sid-1.jsonl, role @default (prov/model-d), pane $(pane_id 1 1)." "$A")" "assign: coordinator slots"
assert "$(t grep -qF 'job j1, role @implementation (prov/model-d), plus' "$A")" "assign: worker slots"
assert "$(t grep -qF "identity line: $(workspace_id 1)/$(tab_id 1 2)/$(pane_id 1 2), agent name j1." "$A")" "assign: identity line"
assert "$(t grep -qF 'local://j1-provenance.md' "$A")" "assign: provenance slot"
eq "$(grep -cE '<(coordinator|verified|@alias|resolved model|job id|workspace|name|abs path|job)>?' "$A" || true)" 0 "assign: no unfilled slot"
# Drift (R2-2): every non-empty, slot-free wrapper line outside the [B] block appears verbatim in the assignment;
# for wrapper lines with <slots> (body fields excluded) every literal piece of ≥8 chars between slots appears too.
mapfile -t wrap < <(awk '/^Mode: worker — execute/{p=1} p{print} p&&/^3\. Task done = STOP/{exit}' "$SKILL" |
  awk '/^EXECUTION SURFACE — \[B\]/{b=1} b && /^$/{b=0} !b && NF' | awk '/^YOU \(/{print; s=1; next} /^Work ONLY/{s=0} !s')
assert "$(t test "${#wrap[@]}" -ge 20)" "drift: wrapper extracted from $SKILL"
for l in "${wrap[@]}"; do
  if [[ $l != *'<'* ]]; then assert "$(t grep -qxF -- "$l" "$A")" "drift: wrapper line missing from crew: $l"; continue; fi
  while IFS= read -r seg; do
    ((${#seg} < 8)) || assert "$(t grep -qF -- "$seg" "$A")" "drift: wrapper text missing from crew: $seg"
  done < <(awk '{ gsub(/<[^>]*>/, "\n"); print }' <<<"$l")
done
# assign — role default (nested coordinator, §4.3), in its crew sub pane (record default-lay-a): the nested head replaces the two Mode: worker lines;
# everything after it as for a worker
setstate; printf 'tab_id=%s\npanes=%s\n' "$(tab_id 1 2)" "$(pane_id 1 2)" >"$D/default-lay-a.tab"
run assign smoke lay-a "$(pane_id 1 2)" default "$BODY"; rm -f "$D/default-lay-a.tab"
eq "$OUT" "assignment=$D/lay-a.assignment.md report=$D/lay-a.report.md model=prov/model-d" "assign default: output"
NA=$D/lay-a.assignment.md
eq "$(grep -c '^Mode: worker' "$NA" || true),$(grep -c '^That also covers headless' "$NA" || true)" 0,0 "assign default: none of the two Mode: worker lines"
# Nested drift: crew fills no slot in the nested head, so every line of the SKILL §6 nested head appears verbatim, and the assignment opens with it.
mapfile -t nested < <(awk '/^Mode: nested coordinator — you coordinate ONE layer/{p=3} p && p--' "$SKILL")
eq "${#nested[@]}" 3 "nested drift: nested head extracted from $SKILL"
for l in "${nested[@]}"; do assert "$(t grep -qxF -- "$l" "$NA")" "nested drift: nested head line missing from crew: $l"; done
eq "$(head -n 3 "$NA")" "$(printf '%s\n' "${nested[@]}")" "assign default: the nested head opens the assignment"
assert "$(t grep -qF "OMP session id sid-1, session path /s/sid-1.jsonl, role @default (prov/model-d), pane $(pane_id 1 1)." "$NA")" "assign default: coordinator slots"
assert "$(t grep -qF 'job lay-a, role @default (prov/model-d), plus' "$NA")" "assign default: own slots"
eq "$(sed -n '/^PROTOCOL$/,$p' "$NA")" "$(sed -n '/^PROTOCOL$/,$p' "$A")" "assign default: PROTOCOL block and INVIOLABLE RULES unchanged"
eq "$(sed -n '/^Work ONLY/,$p' "$NA" | sed 's/lay-a/j1/g')" "$(sed -n '/^Work ONLY/,$p' "$A")" "assign default: work line, surface [A] and tail as for a worker"
refuse "assign: unknown role" assign smoke j1 "$(pane_id 1 2)" bogus "$BODY"
assert "$(t grep -qF 'unknown role: bogus (implementation|research|review|plan|merge|default)' "$TMP/stderr")" "assign: unknown role names default"
# assign — the role decides the run tab's icon (j1 reserves IMPL's root IP): review|plan|merge|research → its icon; implementation → 🔨, kept
cp "$REG" "$TMP/reg.icon"; cp "$A" "$TMP/j1.assignment.save"
for rl in 'review:🔍 smoke' 'plan:📐 smoke' 'merge:🔀 smoke' 'research:🔭 smoke'; do
  setstate 'TAB_LABEL=🔨 smoke'; run assign smoke j1 "$IP" "${rl%%:*}" "$BODY" --model m
  eq "$RC,$(args tab_rename)" "0,$(J '{tab: $t, label: $l}' --arg t "$IMPL" --arg l "${MR}${rl#*:}")" "assign ${rl%%:*}: the run tab's icon"
done
assert "$(t grep -qF "«${MR}🔭 smoke» ($IMPL)" "$REG")" "assign: Phase line «label» synced"
setstate 'TAB_LABEL=🔭 smoke !'; run assign smoke j1 "$IP" implementation "$BODY"
eq "$RC,$(args tab_rename)" "0,$(J '{tab: $t, label: $l}' --arg t "$IMPL" --arg l "${MR}🔨 smoke !")" "assign implementation: back to 🔨 <run>, state kept"
setstate "TAB_LABEL=${MR}🔨 smoke"; run assign smoke j1 "$IP" implementation "$BODY"
eq "$RC,$(cnt tab_rename)" "0,0" "assign implementation: 🔨 kept, no rename"
cp "$TMP/reg.icon" "$REG"; cp "$TMP/j1.assignment.save" "$A"

# start
setstate
run start smoke j1 "$(pane_id 1 2)" implementation
eq "$RC" 0 "start exit"
eq "$(cnt agent_start)" 3 "start: 2 busy + 1 ok"
assert "$(t grep -qxF "$(J '{name: "j1", pane: $p, timeout: 60000, command: ($PRE + " omp --model @implementation --thinking high --worker")}' --arg p "$(pane_id 1 2)")" <(args agent_start))" "start: launch shape"
eq "$(cut -f2 "$TMP/do.log" | grep -E '^(pane_rename|agent_start)$' | head -n 2 | paste -sd, -),$(args pane_rename)" \
  "pane_rename,agent_start,$(J '{pane: $p, label: "j1"}' --arg p "$(pane_id 1 2)")" "start: one pane rename to the job name, before agent start"
eq "$(cnt pane_rename)" 1 "start: exactly one pane rename"
eq "$OUT" "job=j1 pane=$(pane_id 1 2) status=idle model=prov/model-d" "start output"
eq "$(cat "$D/j1.thinking")" high "start: the launch thinking level recorded for crew resume"
eq "$(cell j1 2),$(cell j1 4),$(cell j1 5),$(cell j1 7)" "$(pane_id 1 2),@implementation,prov/model-d,provisioned" "start: row cells"
jr=$(grep -n '^| j1 |' "$REG" | cut -d: -f1); ph=$(phline "$REG" 2 "$IMPL")
assert "$(t test "$(grep -c '^| j1 |' "$REG")" = 1 -a "$ph" -lt "$jr" -a "$jr" -lt "$(dline "$REG")")" "start: j1's crew pane reservation row updated in place under its Phase 2 line"
# start — role default in its crew sub pane: the nested coordinator's launch shape; registry restored afterwards
cp "$REG" "$TMP/reg.start"; setstate START_BUSY=0; printf 'tab_id=%s\npanes=%s\n' "$(tab_id 1 2)" "$(pane_id 1 2)" >"$D/default-lay-a.tab"
run start smoke lay-a "$(pane_id 1 2)" default; rm -f "$D/default-lay-a.tab"
eq "$RC" 0 "start default: exit"
assert "$(t grep -qxF "$(J '{name: "lay-a", pane: $p, timeout: 60000, command: ($PRE + " omp --model @default --thinking high --worker")}' --arg p "$(pane_id 1 2)")" <(args agent_start))" "start default: launch shape"
eq "$(cell lay-a 4),$(cell lay-a 5)" "@default,prov/model-d" "start default: row role and model"
lp=$(grep -n '^## Phase' "$REG" | tail -n 1 | cut -d: -f1); jr=$(grep -n '^| lay-a |' "$REG" | cut -d: -f1)
assert "$(t test "$lp" -lt "$jr" -a "$jr" -lt "$(dline "$REG")")" "start default: a job without a row is upserted under the last ## Phase table"
cp "$TMP/reg.start" "$REG"
# start — the registry role decides the run tab's icon (j1 moves to IMPL's root IP); registry restored afterwards
setstate START_BUSY=0 'TAB_LABEL=🔨 smoke'
run start smoke j1 "$IP" review
eq "$RC,$(args tab_rename)" "0,$(J '{tab: $t, label: $l}' --arg t "$IMPL" --arg l "${MR}🔍 smoke")" "start review: the run tab → 🔍 <run>"
cp "$TMP/reg.start" "$REG"
# start — pane rename fails → error=pane_rename, the error JSON on stderr, no agent start, registry untouched
setstate RENAME_ERR=pane_not_found; before=$(cat "$REG")
run start smoke j2 "$(pane_id 1 7)" implementation
eq "$RC" 1 "start rename-fail: exit"; eq "${L1%% *}" error=pane_rename "start rename-fail: error"
assert "$(t grep -qxF "$(errj pane_not_found)" "$TMP/stderr")" "start rename-fail: the error JSON on stderr"
eq "$(cnt agent_start)" 0 "start rename-fail: no agent start"; eq "$(cat "$REG")" "$before" "start rename-fail: registry untouched"

clean() { rm -f "$D/j1.sending" "$D/j1.sent" "$RP"; }
# send 1 — empty file
setstate; clean; : >"$TMP/empty"
run send smoke j1 "$TMP/empty"
eq "$RC" 2 "send 1: exit"; eq "$(cnt agent_prompt)" 0 "send 1: no prompt"
# send 2 — target working (R4)
setstate AGENT_STATUS=working; clean
run send smoke j1
eq "$RC" 1 "send 2: exit"; eq "${L1%% *}" error=agent_not_idle "send 2: error"
eq "$(cnt agent_prompt)" 0 "send 2: no prompt"; assert "$(t test ! -e "$D/j1.sending")" "send 2: no .sending"
# send 3 — wait → working
setstate; clean; waits working
run send smoke j1
eq "$RC" 0 "send 3: exit"; eq "$OUT" "job=j1 submitted=yes status=working enter=0 report=missing" "send 3: output"
assert "$(t test -f "$D/j1.sent" -a ! -e "$D/j1.sending")" "send 3: .sent exists, .sending gone"
eq "$(cell j1 7),$(cell j1 11)" "working,$RP" "send 3: row state + report"
# send 4 — wait → blocked (R4)
setstate; clean; waits blocked
run send smoke j1
eq "$RC" 1 "send 4: exit"; eq "${L1%% status=*}" "error=agent_blocked submitted=yes" "send 4: error"
eq "$(( $(grep -cxF -- "--autostart=false send-key -b $(pane_id 1 2) enter" "$TMP/calls.log" || true) - $(cnt agent_prompt) ))" 0 "send 4: no send-keys"; assert "$(t test -f "$D/j1.sent")" "send 4: .sent exists"
# send 5 — timeout, idle, seq unchanged → one Enter → working
setstate; clean; waits timeout working
run send smoke j1
eq "$RC" 0 "send 5: exit"; eq "$OUT" "job=j1 submitted=yes status=working enter=1 report=missing" "send 5: output"
eq "$(( $(grep -cxF -- "--autostart=false send-key -b $(pane_id 1 2) enter" "$TMP/calls.log" || true) - $(cnt agent_prompt) ))" 1 "send 5: exactly one Enter"
# send 6 — timeout, Enter, timeout → not submitted; older .sent untouched
setstate; clean; waits timeout timeout
touch -t 202001010000 "$D/j1.sent"; m0=$(stat -f %m "$D/j1.sent")
run send smoke j1
eq "$RC" 1 "send 6: exit"; eq "${L1%% status=*}" "error=not_submitted submitted=no" "send 6: error"
eq "$(( $(grep -cxF -- "--autostart=false send-key -b $(pane_id 1 2) enter" "$TMP/calls.log" || true) - $(cnt agent_prompt) ))" 1 "send 6: exactly one send-keys"
assert "$(t test ! -e "$D/j1.sending")" "send 6: .sending removed"; eq "$(stat -f %m "$D/j1.sent")" "$m0" "send 6: older .sent untouched"
# send 7 — timeout, idle, seq grew before any Enter: no proof (a fresh agent's seq still moves) → one Enter → working
setstate "PROMPT_HOOK=echo AGENT_SEQ=6 >>$TMP/state"; clean; waits timeout working
run send smoke j1
eq "$RC" 0 "send 7: exit"; eq "$OUT" "job=j1 submitted=yes status=working enter=1 report=missing" "send 7: output"
eq "$(( $(grep -cxF -- "--autostart=false send-key -b $(pane_id 1 2) enter" "$TMP/calls.log" || true) - $(cnt agent_prompt) ))" 1 "send 7: the Enter pressed"
# send 7b — seq grew before the Enter, the agent never works, even after it → not submitted, one Enter
setstate "PROMPT_HOOK=echo AGENT_SEQ=6 >>$TMP/state"; clean; waits timeout timeout
run send smoke j1
eq "$RC,${L1%% status=*},$(( $(grep -cxF -- "--autostart=false send-key -b $(pane_id 1 2) enter" "$TMP/calls.log" || true) - $(cnt agent_prompt) ))" "1,error=not_submitted submitted=no,1" "send 7b: not submitted after one Enter"
assert "$(t test ! -e "$D/j1.sending" -a ! -e "$D/j1.sent")" "send 7b: no .sending, no .sent"
# send 7c — the agent works and goes idle within the wait window (its report written, seq grew) → no Enter
setstate "PROMPT_HOOK=echo AGENT_SEQ=6 >>$TMP/state; echo DONE >$RP"; clean; waits timeout
run send smoke j1
eq "$RC,$OUT,$(( $(grep -cxF -- "--autostart=false send-key -b $(pane_id 1 2) enter" "$TMP/calls.log" || true) - $(cnt agent_prompt) ))" "0,job=j1 submitted=yes status=idle enter=0 report=fresh,0" "send 7c: worked and idle again → submitted, no Enter"
# send 7d — after the Enter the agent works and goes idle within the window: seq past the value read just before the Enter is proof
setstate 'HOOK_agent_wait=[[ $(grep -c " send-key " "$STUB/calls.log") -lt 2 ]] || echo AGENT_SEQ=7 >>"$STUB/state"'; clean; waits timeout timeout
run send smoke j1
eq "$RC,$OUT" "0,job=j1 submitted=yes status=idle enter=1 report=missing" "send 7d: seq moved after the Enter → submitted"
# send 8 — report written by the turn, timeout, seq unchanged (R2-5/R2-6)
setstate "PROMPT_HOOK=echo DONE >$RP"; clean; waits timeout
run send smoke j1
eq "$RC" 0 "send 8: exit"; eq "$OUT" "job=j1 submitted=yes status=idle enter=0 report=fresh" "send 8: output"
eq "$(( $(grep -cxF -- "--autostart=false send-key -b $(pane_id 1 2) enter" "$TMP/calls.log" || true) - $(cnt agent_prompt) ))" 0 "send 8: no send-keys"
run report smoke j1; assert "$(t grep -q ' report=fresh ' <<<"$L1")" "send 8: crew report says fresh"
# send 9 — report written mid-turn, wait → working (R3-2)
setstate "PROMPT_HOOK=echo DONE >$RP"; clean; waits working
run send smoke j1
eq "$RC" 0 "send 9: exit"; eq "$OUT" "job=j1 submitted=yes status=working enter=0 report=fresh" "send 9: output"
eq "$(( $(grep -cxF -- "--autostart=false send-key -b $(pane_id 1 2) enter" "$TMP/calls.log" || true) - $(cnt agent_prompt) ))" 0 "send 9: no send-keys"; assert "$(t test -f "$D/j1.sent")" "send 9: .sent exists"
run report smoke j1; assert "$(t grep -q ' report=fresh ' <<<"$L1")" "send 9: crew report says fresh"
# send 10 — non-timeout rex error during confirmation: its JSON reaches stderr unchanged (§4.1)
setstate; clean; waits err:agent_not_found
run send smoke j1
eq "$RC" 1 "send 10: exit"; eq "${L1%% status=*}" "error=agent_not_found submitted=no" "send 10: error"
assert "$(t grep -qxF "$(errj agent_not_found)" "$TMP/stderr")" "send 10: the error JSON on stderr"
assert "$(t test ! -e "$D/j1.sending")" "send 10: .sending removed"
# send 11 — agent gone at the snapshot: refused, the error JSON on stderr, nothing sent
setstate AGENT_NAME=other; clean
run send smoke j1
eq "$RC" 1 "send 11: exit"; eq "$L1" "error=agent_not_idle submitted=no status=gone enter=0 report=missing" "send 11: output"
assert "$(t grep -qxF "$(errj agent_not_found)" "$TMP/stderr")" "send 11: the error JSON on stderr"
eq "$(cnt agent_prompt)" 0 "send 11: no prompt"
# enter 1 — crew enter: a prompt left unsent, the agent idle → one Enter, then working → .sent, row working + report, enter=1
setstate; clean; waits working; cp "$REG" "$TMP/reg.enter"
run enter smoke j1
eq "$RC,$OUT" "0,job=j1 submitted=yes status=working enter=1 report=missing" "enter 1: output"
eq "$(grep -oE 'send-key|agent_prompt|agent_wait' "$TMP/calls.log" | paste -sd, -),$(args agent_wait .target)" "send-key,agent_wait,\"j1\"" "enter 1: one Enter, then the confirm wait; no prompt"
assert "$(t test -f "$D/j1.sent" -a ! -e "$D/j1.sending")" "enter 1: .sent exists, .sending gone"
eq "$(cell j1 7),$(cell j1 11)" "working,$RP" "enter 1: row state + report"
# enter 2 — the Enter changes nothing: not submitted, no .sent
setstate; clean; waits timeout
run enter smoke j1
eq "$RC,${L1%% status=*},$(( $(grep -cxF -- "--autostart=false send-key -b $(pane_id 1 2) enter" "$TMP/calls.log" || true) - $(cnt agent_prompt) ))" "1,error=not_submitted submitted=no,1" "enter 2: not submitted"
assert "$(t test ! -e "$D/j1.sent" -a ! -e "$D/j1.sending")" "enter 2: no .sent, no .sending"
# enter 3 — the agent working: refused, no Enter
setstate AGENT_STATUS=working; clean
run enter smoke j1
eq "$RC,$L1,$(grep -cF ' send-key ' "$TMP/calls.log" || true)" "1,error=agent_not_idle submitted=no status=working enter=0 report=missing,0" "enter 3: refused while working"
refuse "enter: no job" enter smoke
cp "$TMP/reg.enter" "$REG"

# watch 1 — settled, fresh report; wake line 1 also lands in <job>.watch
setstate; clean; touch -t 202001010000 "$D/j1.sent"; echo REPORT-LINE-1 >"$RP"
run watch smoke j1
eq "$RC" 0 "watch 1: exit"
eq "$(cnt agent_wait)" 1 "watch 1: one agent wait"; eq "$(args agent_wait .states)" '["idle","done","blocked"]' "watch 1: no --until"
eq "$L1" "job=j1 status=idle watch=settled error=- report=fresh path=$RP" "watch 1: line 1"
assert "$(t grep -qx REPORT-LINE-1 <<<"$OUT")" "watch 1: report head"
eq "$(cat "$D/j1.watch")" "$L1" "watch 1: .watch holds the wake line"
watch_keys=$(keys "$L1")
# watch 2 — transition, report missing
setstate; clean; waits working idle
run watch smoke j1 --transition
eq "$RC" 0 "watch 2: exit"
eq "$(args agent_wait '[.target, .states, .timeout]' | paste -sd, -)" '["j1",["working"],3600000],["j1",["idle","done","blocked"],3600000]' "watch 2: waits"
eq "$L1" "job=j1 status=idle watch=transition error=- report=missing path=$RP" "watch 2: line 1"
assert "$(t grep -qx -- '--- agent read 120 ---' <<<"$OUT")" "watch 2: agent read marker"
# watch 3 — timeout: stdout and exit 1 unchanged, .watch records the timeout
setstate AGENT_STATUS=working; clean; waits timeout
run watch smoke j1
eq "$RC" 1 "watch 3: exit"
eq "$L1" "error=timeout job=j1 status=working watch=timeout error=timeout report=missing path=$RP" "watch 3: line 1"
eq "$(cat "$D/j1.watch")" "job=j1 status=working watch=timeout error=timeout report=missing path=$RP" "watch 3: .watch on the fail path"
# watch 4 — report older than .sent (R2-4)
setstate; clean; echo OLD-REPORT-TEXT >"$RP"; touch -t 202001010000 "$RP"; touch "$D/j1.sent"
run watch smoke j1
eq "$L1" "job=j1 status=idle watch=settled error=- report=stale path=$RP" "watch 4: line 1"
assert "$(t grep -qx -- '--- agent read 120 ---' <<<"$OUT")" "watch 4: agent read marker"
assert "$(t grep -qx AGENT-READ-TEXT <<<"$OUT")" "watch 4: agent read text"
assert "$(t test -z "$(grep OLD-REPORT-TEXT <<<"$OUT" || true)")" "watch 4: old report not printed"
# report_state seen (§4.3): a report a watcher delivered reads seen until it is rewritten; .seen never turns stale into seen
setstate; clean; rm -f "$D/j1.seen"
touch -t 202001010000 "$D/j1.sent"; echo SEEN-REPORT >"$RP"; touch -t 202101010000 "$RP"; touch -t 202201010000 "$D/j1.seen"
run report smoke j1
eq "$(kv report)" seen "report_state: delivered report → seen"
assert "$(t grep -qx -- '--- agent read 120 ---' <<<"$OUT")" "report_state seen: agent read, not the report head"
touch -t 202201010000 "$RP"; run report smoke j1; eq "$(kv report)" seen "report_state: report as old as .seen → seen"
touch -t 202301010000 "$RP"; run report smoke j1; eq "$(kv report)" fresh "report_state: rewritten after .seen → fresh again"
touch -t 202001010000 "$RP"; touch -t 202101010000 "$D/j1.sent"; run report smoke j1; eq "$(kv report)" stale "report_state: older than .sent → stale, .seen or not"
# watch 5 — --until report, fresh: watch=report report=fresh, the head, .seen written, no wait
setstate; clean; rm -f "$D/j1.seen"; touch -t 202001010000 "$D/j1.sent"; echo REPORT-LINE-1 >"$RP"
run watch smoke j1 --until report
eq "$RC" 0 "watch 5: exit"
eq "$L1" "job=j1 status=idle watch=report error=- report=fresh path=$RP" "watch 5: line 1"
assert "$(t grep -qx REPORT-LINE-1 <<<"$OUT")" "watch 5: report head"
eq "$(cnt agent_wait)" 0 "watch 5: no agent wait"
assert "$(t test -f "$D/j1.seen" -a ! -e "$D/j1.seen.tmp")" "watch 5: .seen written, no .seen.tmp left"
eq "$(cat "$D/j1.watch")" "$L1" "watch 5: .watch holds the wake line"
run report smoke j1; eq "$(kv report)" seen "watch 5: the delivered report reads seen"
# watch 6 — the delivered report, deadline → report=seen, never fresh again
setstate
run watch smoke j1 --until report --timeout 0
eq "$RC" 1 "watch 6: exit"
eq "$L1" "error=timeout job=j1 status=idle watch=timeout error=timeout report=seen path=$RP" "watch 6: line 1"
eq "$(cnt agent_wait)" 0 "watch 6: deadline before any wait"
# watch 7 — blocked at entry: no return while the wait queue says blocked, return after it leaves (here: a new blocked turn)
# shellcheck disable=SC2016  # expanded by the stub's eval, not here
STATUS_HOOK='w0=$(head -n 1 "$STUB/waits"); [[ -z $w0 || $w0 == timeout ]] || echo "AGENT_STATUS=$w0" >>"$STUB/state"'   # the wait outcome becomes the agent's status
setstate AGENT_STATUS=blocked "HOOK_agent_wait=$STATUS_HOOK"; clean; rm -f "$D/j1.seen"; waits blocked timeout idle blocked
run watch smoke j1 --until report
eq "$RC" 0 "watch 7: exit"
eq "$L1" "job=j1 status=blocked watch=report error=- report=missing path=$RP" "watch 7: line 1"
wl='["j1",["working","idle"],5000]'
eq "$(args agent_wait '[.target, .states, .timeout]' | paste -sd, -)" "$wl,$wl,$wl,[\"j1\",[\"blocked\"],5000]" "watch 7: waits for the dialog to end, then for a new blocked"
# watch 8 — a turn into blocked → status=blocked
setstate AGENT_STATUS=working "HOOK_agent_wait=$STATUS_HOOK"; clean; waits blocked
run watch smoke j1 --until report
eq "$RC" 0 "watch 8: exit"
eq "$L1" "job=j1 status=blocked watch=report error=- report=missing path=$RP" "watch 8: line 1"
eq "$(args agent_wait '[.target, .states, .timeout]' | paste -sd, -)" '["j1",["blocked"],5000]' "watch 8: one wait --until blocked"
eq "$(cat "$D/j1.watch")" "$L1" "watch 8: .watch holds the wake line"
# watch 9 — gone → the watch=error path
setstate AGENT_NAME=other; clean
run watch smoke j1 --until report
eq "$RC" 1 "watch 9: exit"
eq "$L1" "error=agent_not_found job=j1 status=gone watch=error error=agent_not_found report=missing path=$RP" "watch 9: line 1"
eq "$(cnt agent_wait)" 0 "watch 9: no agent wait"
# watch 10 — deadline → the watch=timeout path
setstate AGENT_STATUS=working; clean
run watch smoke j1 --until report --timeout 0
eq "$RC" 1 "watch 10: exit"
eq "$L1" "error=timeout job=j1 status=working watch=timeout error=timeout report=missing path=$RP" "watch 10: line 1"
eq "$(cnt agent_wait)" 0 "watch 10: no agent wait"
# watch 11 — an agent that stays idle, and one that stays working, with no fresh report: one wait per pass, watch=timeout only at the deadline
for st in idle working; do
  setstate AGENT_STATUS=$st 'HOOK_agent_wait=sleep 0.2'; clean; waits timeout timeout
  t0=${EPOCHREALTIME//[!0-9]/}
  run watch smoke j1 --until report --timeout 1000
  ms=$(((${EPOCHREALTIME//[!0-9]/} - t0) / 1000))
  eq "$RC,$L1" "1,error=timeout job=j1 status=$st watch=timeout error=timeout report=missing path=$RP" "watch 11 ($st): watch=timeout"
  assert "$(t test "$ms" -ge 1000)" "watch 11 ($st): only at the deadline (${ms} ms)"
  assert "$(t test "$(cnt agent_wait)" -ge 2)" "watch 11 ($st): more than one pass"
  eq "$(args agent_wait '[.target, .states, .timeout]' | sort -u)" '["j1",["blocked"],5000]' "watch 11 ($st): every wait --until blocked"
  eq "$(cnt agent_wait)" "$(($(cnt agent_get) - 3))" "watch 11 ($st): one wait per pass (agent gets: entry, one per pass, the wake)"
done
rm -f "$D/j1.seen"

# report
setstate
run report smoke j1
eq "$(keys "$L1")" "$watch_keys" "report: line 1 keys = watch keys"
assert "$(t grep -q ' watch=none ' <<<"$L1")" "report: watch=none"

# status — agent tab ids come from agent list, tab numbers from tab list
setstate "AGENTS={\"result\":{\"agents\":[{\"name\":\"j1\",\"pane_id\":\"$(pane_id 1 2)\",\"tab_id\":\"$IMPL\",\"agent_status\":\"working\"}]}}"
run status smoke
eq "$(sed -n 1p <<<"$OUT")" $'job\tpane\ttab\ttab_number\tagent_status\ttask_state' "status: header"
eq "$(grep '^fix-auth' <<<"$OUT")" "fix-auth"$'\t'"$(pane_id 1 9)"$'\t-\t-\tgone\treported' "status: absent agent → gone"
eq "$(grep '^j1' <<<"$OUT")" "j1"$'\t'"$(pane_id 1 2)"$'\t'"$IMPL"$'\t'"$IMPLN"$'\t'"working"$'\t'"working" "status: live agent row"

# cleanup — j1 working in the impl tab's root (its row names another pane: blocks), fix-auth idle in tab 5, rv1's reservation stopped in the rev tab
run row smoke rv1 state stopped
setstate "AGENTS={\"result\":{\"agents\":[{\"name\":\"j1\",\"pane_id\":\"$IP\",\"tab_id\":\"$IMPL\",\"agent_status\":\"working\"},{\"name\":\"fix-auth\",\"pane_id\":\"$(pane_id 1 9)\",\"tab_id\":\"$(tab_id 1 5)\",\"agent_status\":\"idle\"}]}}"
cp "$REG" "$TMP/reg.before"   # C1 tests below replay against this pre-cleanup registry
run cleanup smoke
eq "$OUT" "closed=$(tab_id 1 5),$REV gone= skipped=$IMPL:j1=working failed=" "cleanup output"
eq "$(args tab_close .tab | tr -d '"' | paste -sd, -)" "$(tab_id 1 5),$REV" "cleanup: only the settled tabs closed, never the coordinator tab"
assert "$(t grep -q "cleanup: closed $(tab_id 1 5)\$" "$REG")" "cleanup: registry log"
assert "$(t grep -q "^## Phase 1 — .*($(tab_id 1 5)) .* · closed\$" "$REG")" "cleanup: Phase 1 line marked closed"
assert "$(t test -z "$(grep "($IMPL)" "$REG" | grep ' · closed$' || true)")" "cleanup: busy tab's Phase line not marked"
# cleanup with tab ids (C1) — same agents; replayed against the registry as it was before the default cleanup above, then restored
CLEANUP_AGENTS="{\"result\":{\"agents\":[{\"name\":\"j1\",\"pane_id\":\"$IP\",\"tab_id\":\"$IMPL\",\"agent_status\":\"working\"},{\"name\":\"fix-auth\",\"pane_id\":\"$(pane_id 1 9)\",\"tab_id\":\"$(tab_id 1 5)\",\"agent_status\":\"idle\"}]}}"
cp "$REG" "$TMP/reg.after"; cp "$TMP/reg.before" "$REG"
setstate "AGENTS=$CLEANUP_AGENTS"; run cleanup smoke "$(tab_id 1 5)"
eq "$OUT" "closed=$(tab_id 1 5) gone= skipped= failed=" "cleanup tab 5: output"
eq "$(args tab_close .tab | tr -d '"' | paste -sd, -)" "$(tab_id 1 5)" "cleanup tab 5: only the selected tab closed (settled \$REV untouched)"
assert "$(t grep -q "^## Phase 1 — .*($(tab_id 1 5)) .* · closed\$" "$REG")" "cleanup tab 5: Phase 1 line marked closed"
assert "$(t test -z "$(grep "($REV)" "$REG" | grep ' · closed$' || true)")" "cleanup tab 5: \$REV's Phase line not marked"
setstate "AGENTS=$CLEANUP_AGENTS"; run cleanup smoke "$IMPL"
eq "$OUT" "closed= gone= skipped=$IMPL:j1=working failed=" "cleanup \$IMPL: busy selection skipped, never forced"
eq "$(cnt tab_close)" 0 "cleanup \$IMPL: no tab close"
cleanrefused() { # $1=what, rest = tab ids → exit 2, zero stub calls, registry byte-identical
  local what=$1 before; shift; before=$(cat "$REG"); setstate "AGENTS=$CLEANUP_AGENTS" ${CR_STATE:+"$CR_STATE"}; run cleanup smoke "$@"
  eq "$RC" 2 "$what: exit 2"; eq "$(cnt agent_list),$(cnt tab_close)" 0,0 "$what: no agent list, no tab close"; nocall "$what"
  eq "$(cat "$REG")" "$before" "$what: registry unchanged"; }
cleanrefused "cleanup of the coordinator tab" "$(tab_id 1 1)"
cleanrefused "cleanup of an unknown tab" "$(tab_id 1 99)"
cleanrefused "cleanup with one bad id among good ones" "$REV" "$(tab_id 1 99)"
cleanrefused "cleanup of an empty id" ""
cleanrefused "cleanup of a tab whose Phase line is closed" "$(tab_id 1 5)"
cleanrefused "cleanup with two adjacent open ids joined in one argument" "$IMPL $REV"
cleanrefused "cleanup with an eligible tab, then two adjacent ids joined in one argument" "$REV" "$IMPL $REV"
# close 25 — a bad target with a pending close record (crew close; below): the same refusal, no multiplexer call, the close record untouched
for c in "$(tab_id 1 1)" "$(tab_id 1 99)" "$REV $(tab_id 1 99)"; do
  read -ra cs <<<"$c"
  cleanrefused "close 25 ($c), no close record" "${cs[@]}"; e0=$(cat "$TMP/stderr")
  printf 'id=1-1 run=nx pane=%s at=2026-01-01T00:00:00+0000\n' "$(pane_id 1 97)" >"$D/fix-auth.closed"   # its pane (pane_id 1 97) is in no tab: gone
  CR_STATE="GONE_PANES=$(pane_id 1 97)" cleanrefused "close 25 ($c), a pending close record" "${cs[@]}"
  eq "$(jq -cn --arg pane "$(pane_id 1 97)" '{$pane}' | "$TMP/bin/rex" --autostart=false 'do' pane_get --args - | jq -r .error.code)" pane_not_found "close 25 ($c): the recorded pane is gone to the stub"
  eq "$(cat "$TMP/stderr")"$'\n'"$(cat "$D/fix-auth.closed")" "$e0"$'\n'"id=1-1 run=nx pane=$(pane_id 1 97) at=2026-01-01T00:00:00+0000" \
    "close 25 ($c): the same stderr line, the close record unchanged"
  rm -f "$D/fix-auth.closed"
done
cp "$TMP/reg.before" "$REG"
setstate "AGENTS=$CLEANUP_AGENTS"; run cleanup smoke "$(tab_id 1 5)" "$(tab_id 1 5)"
eq "$(args tab_close .tab | tr -d '"' | paste -sd, -)" "$(tab_id 1 5)" "cleanup tab 5 twice: deduplicated, one close"
cp "$TMP/reg.after" "$REG"

# incident
setstate
run incident smoke j1 board pane lost
eq "$OUT" "job=j1 logged=1" "incident output"
assert "$(t grep -q -- '- .* j1: INCIDENT board pane lost$' "$REG")" "incident: logged under Decisions & incidents"
refuse "incident: no text" incident smoke j1
refuse "incident: bad job" incident smoke Bad x

# ── smoke: Main-owned isolated omp on a Phase 9 pane of the run tab, reserved by crew pane (run.tab reset per section) ──
CFG=$TMP/smoke.yml SDIR=$TMP/sessions; : >"$CFG"
rm -f "$D/run.tab"; setstate; run pane smoke P9 work sj; T9=$(kv tab_id) P9=$(kv panes)
START=(start sj --tab "$T9" --pane "$P9" --session-dir "$SDIR" --config "$CFG")
nosmoke() { assert "$(t test ! -e "$D/$1.smoke")" "$2: no $1.smoke"; }
refuse "smoke: no job" smoke smoke start
refuse "smoke: unknown subcommand" smoke smoke bogus sj
refuse "smoke start: value-less flag" smoke smoke start sj --tab
refuse "smoke start: duplicate flag" smoke smoke "${START[@]}" --tab "$T9"
refuse "smoke start: unknown flag" smoke smoke "${START[@]}" --worker x
refuse "smoke start: missing --config" smoke smoke start sj --tab "$T9" --pane "$P9" --session-dir "$SDIR"
refuse "smoke start: relative --session-dir" smoke smoke start sj --tab "$T9" --pane "$P9" --session-dir rel --config "$CFG"
refuse "smoke start: absent --config" smoke smoke start sj --tab "$T9" --pane "$P9" --session-dir "$SDIR" --config "$TMP/nope.yml"
refuse "smoke start: pane not in the tab's record" smoke smoke start sj --tab "$T9" --pane "$(pane_id 1 99)" --session-dir "$SDIR" --config "$CFG"
assert "$(t grep -qF "pane $(pane_id 1 99) is not in the panes= of a" "$TMP/stderr")" "smoke start: pane not in the tab's record: reason"
refuse "smoke start: COORD_PANE" smoke smoke start sj --tab "$T9" --pane "$(pane_id 1 1)" --session-dir "$SDIR" --config "$CFG"
refuse "smoke start: COORD_TAB" smoke smoke start sj --tab "$(tab_id 1 1)" --pane "$P9" --session-dir "$SDIR" --config "$CFG"
printf 'tab_id=%s\npanes=%s\n' "$IMPL" "$IP" >"$D/review.tab"
refuse "smoke start: tab not on a ## Phase 9 line" smoke smoke start sj --tab "$IMPL" --pane "$IP" --session-dir "$SDIR" --config "$CFG"
assert "$(t grep -qF "is not on a ## Phase 9 line" "$TMP/stderr")" "smoke start: tab not on a ## Phase 9 line: reason"
rm -f "$D/review.tab"
setstate; run pane smoke P9 review sx other; T9B=$(kv tab_id); IFS=, read -r P9B1 P9B2 <<<"$(kv panes)"
refuse "smoke start: pane reserved by another job" smoke smoke start sq --tab "$T9B" --pane "$P9B2" --session-dir "$SDIR" --config "$CFG"
assert "$(t grep -qF "only this job's crew pane reservation" "$TMP/stderr")" "smoke start: pane reserved by another job: reason"
refuse "smoke start: own reservation of another pane" smoke smoke start sj --tab "$T9B" --pane "$P9B1" --session-dir "$SDIR" --config "$CFG"
run row smoke sx state working
refuse "smoke start: own row is no longer a reservation" smoke smoke start sx --tab "$T9B" --pane "$P9B1" --session-dir "$SDIR" --config "$CFG"
REX_BLOCK='' refuse "smoke start: empty REX_BLOCK" smoke smoke "${START[@]}"
nosmoke sj "smoke start refusals"
# valid start: association and row first, then rename, then one agent start with fixed arguments
setstate START_BUSY=0 AGENT_NAME=sj "HOOK_pane_rename=[[ -f $D/sj.smoke ]] && grep -q '^| sj | $P9 |' $REG && echo yes >$TMP/order"
run smoke smoke "${START[@]}"
eq "$RC,$OUT" "0,job=sj pane=$P9 tab=$T9 status=idle" "smoke start: output"
eq "$(cat "$TMP/order" 2>/dev/null)" yes "smoke start: <job>.smoke and the registry row exist before rename/start"
eq "$(cut -f2 "$TMP/do.log" | grep -E '^(pane_rename|agent_start)$' | paste -sd, -)" "pane_rename,agent_start" "smoke start: rename then start"
eq "$(args agent_start)" "$(J '{name: "sj", pane: $p, timeout: 60000, command: ($PRE + " omp --session-dir " + $s + " --config " + $c)}' --arg p "$P9" --arg s "$SDIR" --arg c "$CFG")" \
  "smoke start: fixed launch, no --worker"
eq "$(cell sj 2),$(cell sj 3),$(cell sj 4),$(cell sj 5),$(cell sj 7),$(cell sj 8)" "$P9,sj,@default,prov/model-d,provisioned,smoke (Main-owned)" "smoke start: row cells"
eq "$(cat "$D/sj.smoke")" "$(printf 'tab_id=%s\npane_id=%s\nphase=P9\nworkspace=%s\nfeature_run=-' "$T9" "$P9" "$(workspace_id 1)")" "smoke start: association"
refuse "smoke start: name never reused" smoke smoke "${START[@]}"
# type
setstate; run smoke smoke type sj "hello wor"
eq "$RC,$OUT" "0,action=type" "smoke type: output"; eq "$(acts),$(args pane_send_text),$(hc)" "pane_send_text,$(J '{pane: $p, text: "hello wor"}' --arg p "$P9"),1" "smoke type: literal text to the smoke pane"
refuse "smoke type: no text" smoke smoke type sj
refuse "smoke type: extra word" smoke smoke type sj a b
refuse "smoke type: job without <job>.smoke" smoke smoke type fix-auth x
# observe the smoke pane
setstate; run smoke smoke observe sj
eq "$RC,$L1" "0,job=sj pane=$P9" "smoke observe: output"
eq "$(acts),$(args pane_get .pane),$(args pane_layout .pane),$(args pane_read | paste -sd'|' -),$(hc)" \
  "pane_get,pane_layout,pane_read,pane_read,\"$P9\",\"$P9\",$(J '{pane: $p, source: "visible"}' --arg p "$P9")|$(J '{pane: $p, source: "recent", lines: 120}' --arg p "$P9"),4" "smoke observe: reads only the smoke pane"
refuse "smoke observe: extra word" smoke smoke observe sj x
# association drift: row pane or scope changed → every subcommand refused
run row smoke sj pane "$(pane_id 1 77)"
for c in "type sj x" "observe sj"; do read -ra cs <<<"$c"; refuse "smoke $c: row pane mismatch" smoke smoke "${cs[@]}"; done
run row smoke sj pane "$P9" scope other
for c in "type sj x" "observe sj"; do read -ra cs <<<"$c"; refuse "smoke $c: row scope mismatch" smoke smoke "${cs[@]}"; done
run row smoke sj scope "smoke (Main-owned)"
for c in "type sj x" "observe sj"; do read -ra cs <<<"$c"; REX_BLOCK='' refuse "smoke ${cs[0]} with empty REX_BLOCK" smoke smoke "${cs[@]}"; done
# smoke start failure (agent_not_ready, generic): intent kept, association kept, logged, never stopped/relaunched
for e in agent_not_ready boom; do
  job=sk-$e; job=${job//_/-}
  rm -f "$D/run.tab"; setstate; run pane smoke P9 work "$job"; tb=$(kv tab_id) pn=$(kv panes)
  setstate START_BUSY=0 "START_ERR=$e" "AGENT_NAME=$job" AGENT_STATUS=blocked
  run smoke smoke start "$job" --tab "$tb" --pane "$pn" --session-dir "$SDIR" --config "$CFG"
  eq "$RC,$L1" "1,error=$e job=$job pane=$pn status=blocked" "smoke start $e: report"
  eq "$(cnt agent_start),$(cnt pane_rename)" 1,1 "smoke start $e: one start, one rename"
  eq "$(cell "$job" 7)" intent "smoke start $e: row stays intent"
  assert "$(t test -f "$D/$job.smoke")" "smoke start $e: association kept"
  assert "$(t grep -qF "$job: smoke start error=$e (agent presence unknown; not stopped)" "$REG")" "smoke start $e: logged"
done
refuse "smoke start failure: no relaunch of the same name" smoke smoke start sk-boom --tab "$tb" --pane "$pn" --session-dir "$SDIR" --config "$CFG"
setstate "AGENTS={\"result\":{\"agents\":[{\"name\":\"sk-boom\",\"pane_id\":\"$pn\",\"tab_id\":\"$tb\",\"agent_status\":\"blocked\"}]}}"
run cleanup smoke
eq "$(args tab_close .tab | grep -cxF "\"$tb\"" || true)" 0 "smoke start failure: cleanup does not treat the row as finished"
assert "$(t grep -qF "$tb:sk-boom=blocked" <<<"$OUT")" "smoke start failure: cleanup skips the tab"

# ── WRAP-1: feature smoke start + intent, feature_intent_check, keys, rebind ──
mkdir -p "$HOME/.omp/agent"; : >"$HOME/.omp/agent/opencode-prefix-shortcuts.ts"   # stub presence (temp HOME)
rm -f "$D/run.tab"; setstate; run pane smoke P9 work fj; TF=$(kv tab_id) PF=$(kv panes)
INTENT=$CREWIT_HOME/smoke-intent/$PF FDIR=$CREWIT_HOME/featrun
FSTART=(start fj --tab "$TF" --pane "$PF" --session-dir "$SDIR" --config "$CFG")
FS=("${FSTART[@]}" --allowlist feature --feature-run featrun)
nofeature() { assert "$(t test ! -e "$D/fj.smoke" -a ! -e "$INTENT")" "$1: no fj.smoke, no intent"; }
for c in "--allowlist feature" "--feature-run featrun" "--allowlist geometry --feature-run featrun" \
         "--allowlist feature --feature-run featrun --allowlist feature" "--allowlist other" "--allowlist feature --feature-run Bad_run" "--allowlist feature --feature-run"; do
  read -ra cs <<<"$c"; refuse "feature start ($c)" smoke smoke "${FSTART[@]}" "${cs[@]}"; nofeature "feature start ($c)"
done
mkdir "$FDIR"; refuse "feature start: feature run already exists" smoke smoke "${FS[@]}"; nofeature "feature run exists"; rmdir "$FDIR"
mkdir -p "$CREWIT_HOME/smoke-intent"; echo foreign >"$INTENT"
refuse "feature start: pane already carries an intent" smoke smoke "${FS[@]}"; eq "$(cat "$INTENT")" foreign "feature start: existing intent untouched"
assert "$(t test ! -e "$D/fj.smoke")" "feature start: existing intent, no fj.smoke"; rm -f "$INTENT"
mv "$HOME/.omp/agent/opencode-prefix-shortcuts.ts" "$TMP/opencode-prefix-shortcuts.off"
refuse "feature start: feature module absent" smoke smoke "${FS[@]}"; nofeature "feature module absent"
assert "$(t grep -qF "error=program_missing file=$HOME/.omp/agent/opencode-prefix-shortcuts.ts" "$TMP/stderr")" "feature module absent: program_missing names the file"
mv "$TMP/opencode-prefix-shortcuts.off" "$HOME/.omp/agent/opencode-prefix-shortcuts.ts"
# a late .smoke / intent (appearing after the checks) fails create-only: no overwrite, no rename/start, no registry row
for late in smoke intent; do
  if [[ $late == smoke ]]; then printf 'echo foreign >%q\n' "$D/fj.smoke" >"$TMP/mkdir.hook"; f=$D/fj.smoke
  else printf 'mkdir -p %q; echo foreign >%q\n' "$CREWIT_HOME/smoke-intent" "$INTENT" >"$TMP/mkdir.hook"; f=$INTENT; fi
  before=$(cat "$REG"); setstate START_BUSY=0; run smoke smoke "${FS[@]}"
  eq "$RC,${L1%% *}" "1,error=$([[ $late == smoke ]] && echo smoke_write || echo smoke_intent_write)" "feature start late $late: write failure"
  eq "$(cat "$f"),$(cnt pane_rename),$(cnt agent_start)" "foreign,0,0" "feature start late $late: kept, no rename/start"
  eq "$(cat "$REG")" "$before" "feature start late $late: registry unchanged"
  [[ $late == intent ]] || rm -f "$D/fj.smoke"
done
assert "$(t grep -qx feature_run=featrun "$D/fj.smoke")" "feature start late intent: create-only .smoke written first"
refuse "feature start: retry after a partial write" smoke smoke "${FS[@]}"
rm -f "$D/fj.smoke" "$INTENT"
# valid feature start: .smoke and intent before rename/start; exactly the one trusted extension
setstate START_BUSY=0 AGENT_NAME=fj "HOOK_pane_rename=[[ -f $D/fj.smoke && -f $INTENT ]] && echo yes >$TMP/forder"
run smoke smoke "${FS[@]}"
eq "$RC,$L1" "0,job=fj pane=$PF tab=$TF status=idle" "feature start: output"
eq "$(cat "$TMP/forder" 2>/dev/null)" yes "feature start: .smoke and intent exist before rename/start"
eq "$(args agent_start)" "$(J '{name: "fj", pane: $p, timeout: 60000, command: ($PRE + " omp --session-dir " + $s + " --config " + $c + " --trusted-extension " + $h + "/.omp/agent/opencode-prefix-shortcuts.ts")}' \
  --arg p "$PF" --arg s "$SDIR" --arg c "$CFG" --arg h "$HOME")" "feature start: exactly the one trusted extension"
eq "$(sed -n 5p "$D/fj.smoke")" feature_run=featrun "feature start: association field"
eq "$(cat "$INTENT")" "$(printf 'parent_run=smoke\njob=fj\nfeature_run=featrun\nworkspace=%s' "$(workspace_id 1)")" "feature start: intent"
# feature_intent_check (cmd_init, before pane current and any write)
FREG=$TMP/featrun-registry.md FSESS=$TMP/fsid-1.jsonl
printf '%s\n' '# featrun' "## Phase 1 — tab 90 «featrun·P1·w» ($(tab_id 1 90)) · gate: approved" "$HDR" "| fw | $(pane_id 1 88) |  |  |  |  |  |  |  |  |  |  |" '## Decisions & incidents' >"$FREG"
printf '%s\n' '{"type":"session","version":3,"id":"fsid-1","timestamp":"2026-11-02T00:00:00Z","cwd":"/x"}' '{"type":"message"}' >"$FSESS"
FINIT=(--registry "$FREG" --session-id fsid-1 --session-path "$FSESS")
initrefused() { # $1=what $2=run → refused from the feature pane: exit ≠ 0, no rex call (pane current never called), no run dir, registry unchanged
  local before dir_before; before=$(cat "$FREG"); dir_before=$(ls -A "$CREWIT_HOME/$2" 2>&1 || true); setstate
  REX_BLOCK=$PF run init "$2" "${FINIT[@]}"
  assert "$(t test "$RC" -ne 0)" "$1: refused"; nocall "$1"
  eq "$(ls -A "$CREWIT_HOME/$2" 2>&1 || true)" "$dir_before" "$1: run dir unchanged (absent stays absent)"; eq "$(cat "$FREG")" "$before" "$1: registry unchanged"; }
initrefused "init other from a feature pane" other
# V1: an empty or unset REX_BLOCK never bypasses the intent check — refused at the gate (not_in_rex), before pane current, no run dir
setstate; REX_BLOCK='' run init featrun "${FINIT[@]}"
eq "$RC,$L1" "1,error=not_in_rex" "init with empty REX_BLOCK: refused"; nocall "init with empty REX_BLOCK"; assert "$(t test ! -e "$FDIR")" "init with empty REX_BLOCK: no run dir"
setstate; RC=0; OUT=$(env -u REX_BLOCK "$CREW" init featrun "${FINIT[@]}" 2>"$TMP/stderr") || RC=$?; L1=${OUT%%$'\n'*}
eq "$RC,$L1" "1,error=not_in_rex" "init with unset REX_BLOCK: refused"; nocall "init with unset REX_BLOCK"; assert "$(t test ! -e "$FDIR")" "init with unset REX_BLOCK: no run dir"
cp "$INTENT" "$TMP/intent.save"
rm -f "$INTENT"; mkdir "$INTENT"; initrefused "intent directory" featrun; rmdir "$INTENT"
ln -s "$TMP/intent.save" "$INTENT"; initrefused "intent symlink" featrun; rm -f "$INTENT"
: >"$INTENT"; initrefused "intent empty" featrun
sed -n 1,3p "$TMP/intent.save" >"$INTENT"; initrefused "intent partial" featrun
{ cat "$TMP/intent.save"; echo job=fj; } >"$INTENT"; initrefused "intent duplicate line" featrun
cp "$TMP/intent.save" "$INTENT"
sed "s/^workspace=.*/workspace=$(workspace_id 9)/" "$TMP/intent.save" >"$INTENT"; initrefused "intent workspace differs from the caller's" featrun; cp "$TMP/intent.save" "$INTENT"
cp "$D/fj.smoke" "$TMP/fj.smoke.save"
for r in "s/^pane_id=.*/pane_id=$(pane_id 1 77)/" "s/^feature_run=.*/feature_run=other/" "s/^workspace=.*/workspace=$(workspace_id 9)/"; do
  sed "$r" "$TMP/fj.smoke.save" >"$D/fj.smoke"; initrefused "intent orphaned ($r)" featrun
done
rm -f "$D/fj.smoke"; initrefused "intent orphaned (no .smoke)" featrun; cp "$TMP/fj.smoke.save" "$D/fj.smoke"
mkdir "$FDIR"; initrefused "feature run appeared since smoke start" featrun; rmdir "$FDIR"
# A2: stop is an interrupt, not pane closure — the intent stays and still guards init
setstate AGENT_NAME=fj; run stop smoke fj   # agent send-keys looks the agent up by name first (agent_get)
eq "$RC" 0 "feature stop: exit"; assert "$(t cmp -s "$INTENT" "$TMP/intent.save")" "feature stop: intent byte-identical"
initrefused "after stop: init other still refused" other
# valid feature init from the smoke pane
setstate; REX_BLOCK=$PF run init featrun "${FINIT[@]}"
eq "$RC" 0 "feature init: exit"; assert "$(t grep -qx "COORD_PANE=$PF" "$FDIR/crew.env")" "feature init: coordinator pane is the smoke pane"
# keys: every §9.3 route passes and sends exactly once to the right pane
for c in enter alt+x ctrl+alt+x ctrl+o h m c t "down enter" esc "[ ]"; do
  read -ra cs <<<"$c"; setstate; run smoke smoke keys fj "${cs[@]}"
  eq "$RC,$L1" "0,action=keys target=$PF keys=${#cs[@]}" "keys $c"; eq "$(grep -v ' block inspect ' "$TMP/calls.log")|$(acts)" "--autostart=false send-key -b $PF $c|" "keys $c: one send"
done
for c in ctrl+x ≈ alt+h "" "a a a a a a a a a" "--foo a" "--board a"; do
  read -ra cs <<<"$c"; refuse "keys refused ($c)" smoke smoke keys fj "${cs[@]}"
done
# E3: the 18.15 fixed-width title slot may precede the header (line 2); nothing later ever identifies a session
TITLE='{"type":"title","v":1,"title":"t","source":"auto","updatedAt":"2026-11-02T00:00:00.000Z","pad":""}'
hdr() { printf '{"type":"session","version":3,"id":"%s","timestamp":"2026-11-02T00:00:00Z","cwd":"/tmp"}' "$1"; }
titled() { # $1=shape $2=header id → session file lines
  case $1 in
    ok)       printf '%s\n' "$TITLE" "$(hdr "$2")";;
    mismatch) printf '%s\n' "$TITLE" "$(hdr other)";;
    dupline)  printf '%s\n' "$TITLE" "$(hdr "$2") $(hdr other)";;
    dupslot)  printf '%s\n' "$TITLE" "$TITLE" "$(hdr "$2")";;
    nov)      printf '%s\n' '{"type":"title","title":"t"}' "$(hdr "$2")";;
    pad)      printf '%s\n' '{"type":"title","v":1,"title":"t","pad":1}' "$(hdr "$2")";;
    alone)    printf '%s\n' "$TITLE";;
    empty)    printf '%s\n' "$TITLE" "" "$(hdr "$2")";;
  esac; }
# rebind (parent run; coordinator pane_id 1 1; crew.env holds sid-1 /s/sid-1.jsonl)
ENV=$D/crew.env; cp "$ENV" "$TMP/env.save"
NSESS=$TMP/nsid.jsonl N2SESS=$TMP/n2.jsonl S1SESS=$TMP/sid1.jsonl
printf '%s\n' '{"type":"session","id":"nsid"}' >"$NSESS"; printf '%s\n' '{"type":"session","id":"n2"}' >"$N2SESS"; printf '%s\n' '{"type":"session","id":"sid-1"}' >"$S1SESS"
RB=(rebind smoke --session-id nsid --session-path "$NSESS" --previous-session-id sid-1 --previous-session-path /s/sid-1.jsonl)
rbrefused() { # $1=what, rest = crew args → exit ≠ 0, crew.env byte-identical, registry unchanged
  local what=$1 before; shift; before=$(cat "$REG"); cp "$ENV" "$TMP/env.want"; setstate; run "$@"
  assert "$(t test "$RC" -ne 0)" "$what: refused"; assert "$(t cmp -s "$ENV" "$TMP/env.want")" "$what: crew.env byte-identical"
  eq "$(cat "$REG")" "$before" "$what: registry unchanged"; }
REX_BLOCK=$(pane_id 1 55) rbrefused "rebind by a foreign pane" "${RB[@]}"
rbrefused "rebind missing option" "${RB[@]:0:8}"
rbrefused "rebind duplicate option" rebind smoke --session-id nsid --session-path "$NSESS" --previous-session-id sid-1 --session-id nsid
rbrefused "rebind header id mismatch" rebind smoke --session-id other --session-path "$NSESS" --previous-session-id sid-1 --previous-session-path /s/sid-1.jsonl
printf '%s\n' '{"type":"session","id":"other"} {"type":"session","id":"nsid"}' >"$TMP/nsid-2v.jsonl"
rbrefused "rebind session first line with two JSON values" rebind smoke --session-id nsid --session-path "$TMP/nsid-2v.jsonl" --previous-session-id sid-1 --previous-session-path /s/sid-1.jsonl
for v in mismatch dupline dupslot nov pad alone empty; do
  titled "$v" nsid >"$TMP/t-$v.jsonl"
  rbrefused "rebind titled session ($v)" rebind smoke --session-id nsid --session-path "$TMP/t-$v.jsonl" --previous-session-id sid-1 --previous-session-path /s/sid-1.jsonl
  nocall "rebind titled session ($v)"
done
rbrefused "rebind id equals previous" rebind smoke --session-id sid-1 --session-path "$S1SESS" --previous-session-id sid-1 --previous-session-path /s/sid-1.jsonl
rbrefused "rebind stale previous pair" rebind smoke --session-id nsid --session-path "$NSESS" --previous-session-id sid-0 --previous-session-path /s/sid-1.jsonl
eq "${L1%% *}" error=stale_previous_session "rebind stale previous pair: error"
echo 'COORD_SESSION_ID=sid-1' >>"$ENV"; rbrefused "rebind duplicate identity lines" "${RB[@]}"
eq "${L1%% *}" error=env_identity_lines "rebind duplicate identity lines: error"; cp "$TMP/env.save" "$ENV"
mkdir "$D/rebind.lock"; rbrefused "rebind with rebind.lock held" "${RB[@]}"
eq "$L1" "error=rebind_busy lock=$D/rebind.lock" "rebind with rebind.lock held: error"; rmdir "$D/rebind.lock"
mkdir "$D/crew.env.tmp"; rbrefused "rebind tmp-write failure" "${RB[@]}"; eq "${L1%% *}" error=rebind_write "rebind tmp-write failure: error"; rmdir "$D/crew.env.tmp"
touch "$TMP/mv.fail"; rbrefused "rebind mv failure" "${RB[@]}"; eq "${L1%% *}" error=rebind_write "rebind mv failure: error"
# W1-F1: a directory replacing crew.env right before the commit mv (mv returns 0) is not a commit
logs=$(grep -c 'rebind: coordinator session' "$REG" || true)
setstate; printf 'rm -f %q; mkdir %q\n' "$ENV" "$ENV" >"$TMP/mv.hook"; run "${RB[@]}"
eq "$RC,$L1" "1,error=rebind_write write_error=destination_exists file=$ENV" "rebind into a late directory: not committed"
assert "$(t test -z "$(grep 'committed=1' <<<"$OUT" || true)")" "rebind into a late directory: no committed=1"
eq "$(grep -c 'rebind: coordinator session' "$REG" || true)" "$logs" "rebind into a late directory: no rebind log"
assert "$(t test -d "$ENV")" "rebind into a late directory: conflicting path kept as found"
rm -rf "$ENV"; cp "$TMP/env.save" "$ENV"
setstate; run "${RB[@]}"
eq "$RC,$L1" "0,committed=1 run=smoke session_id=nsid" "rebind: success"
eq "$(diff "$TMP/env.save" "$ENV" | grep -c '^[<>]' || true)" 4 "rebind: exactly two lines changed"
eq "$(grep '^COORD_SESSION_' "$ENV" | paste -sd, -)" "COORD_SESSION_ID=nsid,COORD_SESSION_PATH=$(printf %q "$NSESS")" "rebind: the new pair (%q)"
eq "$(grep -v '^COORD_SESSION_' "$ENV")" "$(grep -v '^COORD_SESSION_' "$TMP/env.save")" "rebind: every other line byte-identical"
eq "$(grep -c 'rebind: coordinator session sid-1 → nsid$' "$REG")" 1 "rebind: one registry_log line"
rbrefused "rebind again with the same old pair" rebind smoke --session-id n2 --session-path "$N2SESS" --previous-session-id sid-1 --previous-session-path /s/sid-1.jsonl
eq "${L1%% *}" error=stale_previous_session "rebind again with the same old pair: stale"
mv "$REG" "$REG.off"; mkdir "$REG"
setstate; run rebind smoke --session-id n2 --session-path "$N2SESS" --previous-session-id nsid --previous-session-path "$NSESS"
rmdir "$REG"; mv "$REG.off" "$REG"
assert "$(t test "$RC" -ne 0)" "rebind registry_log failure: non-zero exit"
assert "$(t grep -q '^committed=1 error=registry_log ' <<<"$L1")" "rebind registry_log failure: committed=1 error=registry_log"
assert "$(t grep -qx 'COORD_SESSION_ID=n2' "$ENV")" "rebind registry_log failure: crew.env holds the new pair"
# E3 success, titled: the same two-line commit as with the untitled $NSESS
titled ok nsid >"$TMP/t-ok.jsonl"; cp "$ENV" "$TMP/env.n2"
setstate; run rebind smoke --session-id nsid --session-path "$TMP/t-ok.jsonl" --previous-session-id n2 --previous-session-path "$N2SESS"
eq "$RC,$L1" "0,committed=1 run=smoke session_id=nsid" "rebind titled session: success"
eq "$(diff "$TMP/env.n2" "$ENV" | grep -c '^[<>]' || true)" 4 "rebind titled session: exactly two lines changed"
eq "$(grep '^COORD_SESSION_' "$ENV" | paste -sd, -)" "COORD_SESSION_ID=nsid,COORD_SESSION_PATH=$(printf %q "$TMP/t-ok.jsonl")" "rebind titled session: the new pair (%q)"
eq "$(grep -c 'rebind: coordinator session n2 → nsid$' "$REG")" 1 "rebind titled session: one registry_log line"
# rebind --pane (chef recover): the coordinator resumed in pane pane_id 1 70; the old board pane (a board.pane the removed dock left) goes first, crew.env last
BST=$D/board.pane
forge() { printf 'pane_id=%s\ntarget=%s\nprog=%s\nassoc=%s\nstate=%s\n' "$2" "$3" "$4" "$5" "$6" >"$1"; }   # $1=file, then the five fields
cp "$ENV" "$TMP/penv.save"; rm -f "$BST"
RBP=(rebind smoke --pane "$(pane_id 1 70)" --previous-pane "$(pane_id 1 1)") GONE='' PERR=''
prefused() { # $1=what $2=caller pane, rest = crew args → exit ≠ 0, crew.env and board.pane byte-identical, registry unchanged
  local what=$1 caller=$2 bp before; shift 2; cp "$ENV" "$TMP/env.want"; bp=$(cat "$BST" 2>/dev/null || echo absent); before=$(cat "$REG")
  setstate GONE_PANES="$GONE" CLOSE_ERR="$PERR"; REX_BLOCK=$caller run "$@"
  assert "$(t test "$RC" -ne 0)" "$what: refused"; assert "$(t cmp -s "$ENV" "$TMP/env.want")" "$what: crew.env byte-identical"
  eq "$(cat "$BST" 2>/dev/null || echo absent)" "$bp" "$what: board.pane unchanged"; eq "$(cat "$REG")" "$before" "$what: registry unchanged"; }
prefused "rebind --pane: previous pane still live" "$(pane_id 1 70)" "${RBP[@]}"; eq "$L1" "error=previous_pane_live pane=$(pane_id 1 1)" "rebind --pane, previous pane live: error"
GONE=$(pane_id 1 1)
prefused "rebind --pane by a foreign pane" "$(pane_id 1 71)" "${RBP[@]}"; eq "$RC" 2 "rebind --pane by a foreign pane: exit 2"; nocall "rebind --pane by a foreign pane"
prefused "rebind --pane: missing option" "$(pane_id 1 70)" rebind smoke --pane "$(pane_id 1 70)" --previous-pane; eq "$RC" 2 "rebind --pane missing option: exit 2"
prefused "rebind --pane: stale --previous-pane" "$(pane_id 1 70)" rebind smoke --pane "$(pane_id 1 70)" --previous-pane "$(pane_id 1 5)"
eq "$L1" "error=stale_previous_pane current_pane=$(pane_id 1 1)" "rebind --pane stale previous: error"; nocall "rebind --pane stale previous"
printf 'pane_id=%s\nextra=1\n' "$(pane_id 1 45)" >"$BST"; prefused "rebind --pane: malformed board.pane" "$(pane_id 1 70)" "${RBP[@]}"; rm -f "$BST"
eq "$L1" "error=board_state_malformed file=$BST" "rebind --pane malformed board.pane: error"; eq "$(cnt pane_close)" 0 "rebind --pane malformed board.pane: no pane close"
forge "$BST" "$(pane_id 1 45)" "$(pane_id 1 9)" dock coord open; prefused "rebind --pane: board.pane of another target" "$(pane_id 1 70)" "${RBP[@]}"; eq "$RC" 2 "rebind --pane board.pane of another target: exit 2"
forge "$BST" "$(pane_id 1 45)" "$(pane_id 1 1)" dock coord open; PERR=busy
prefused "rebind --pane: board close fails" "$(pane_id 1 70)" "${RBP[@]}"; eq "$L1" "error=board_close code=busy pane=$(pane_id 1 45)" "rebind --pane board close fails: error"
PERR=''
setstate "GONE_PANES=$(pane_id 1 1)"; REX_BLOCK=$(pane_id 1 70) run "${RBP[@]}"
eq "$RC,$L1" "0,committed=1 run=smoke pane=$(pane_id 1 70) board=cleared" "rebind --pane: retried, success"
eq "$(args pane_close .pane)" "\"$(pane_id 1 45)\"" "rebind --pane: the old board pane closed"
assert "$(t test ! -e "$BST")" "rebind --pane: board.pane removed"
eq "$(grep -E '^(WORKSPACE|COORD_TAB|COORD_PANE)=' "$ENV" | paste -sd, -)" "WORKSPACE=$(workspace_id 1),COORD_TAB=$(tab_id 1 2),COORD_PANE=$(pane_id 1 70)" "rebind --pane: the three keys rewritten"
eq "$(grep -vE '^(WORKSPACE|COORD_TAB|COORD_PANE)=' "$ENV")" "$(grep -vE '^(WORKSPACE|COORD_TAB|COORD_PANE)=' "$TMP/penv.save")" "rebind --pane: every other line byte-identical"
eq "$(grep -c "rebind: coordinator pane $(pane_id 1 1) → $(pane_id 1 70)\$" "$REG")" 1 "rebind --pane: one registry_log line"
forge "$BST" "$(pane_id 1 46)" "$(pane_id 1 70)" dock coord open
setstate "GONE_PANES=$(pane_id 1 70)" CLOSE_ERR=pane_not_found; REX_BLOCK=$(pane_id 1 72) run rebind smoke --pane "$(pane_id 1 72)" --previous-pane "$(pane_id 1 70)"
eq "$RC,$L1" "0,committed=1 run=smoke pane=$(pane_id 1 72) board=cleared" "rebind --pane: a board whose pane is gone is cleared"
assert "$(t test ! -e "$BST")" "rebind --pane, board pane gone: board.pane removed"
cp "$TMP/penv.save" "$ENV"

# ── close: a sub-coordinator closes itself (crew close, from its own pane); the main coordinator writes it into its registry (crew reconcile).
#    The plan's section 4. A fixture: parent run P, its sub-coordinator J (crew sub: pane SP, tab ST), J's nested run N (crew init --nested from SP) ──
ISO='[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{2}:?[0-9]{2}'   # ISO-8601 local time
waitfor()  { local i; for ((i = 0; i < 400; i++)); do if eval "$1"; then return 0; fi; sleep 0.05; done; echo "FAIL: timed out waiting for: $1"; last; exit 1; }
gate()     { printf 'touch "$STUB/at.%s"; until [[ -e "$STUB/go.%s" ]]; do sleep 0.05; done' "$1" "$1"; }   # hook text: the call stops at gate $1 until the test opens it
gatefor()  { printf '[[ $(jq -r .target <<<"$args") != "$C_SP" ]] || { %s; }' "$(gate "$1")"; }   # … only a call whose target is the sub-coordinator's pane
atgate()   { waitfor "test -e '$TMP/at.$1'"; }
opengate() { touch "$TMP/go.$1"; }
cst()      { setstate PANEGET_LIVE=1 LASTPANE_CLOSES_TAB=1 "C_SP=$SP" "C_ST=$ST" "$@"; }   # the stub as Rex behaves; C_SP, C_ST for the hooks
cat >"$TMP/holdlock" <<'EOF'
#!/usr/bin/env bash
# $1=lock file $2=ready file $3=release file → holds an exclusive flock on $1 from the creation of $2 until $3 exists
exec perl -MFcntl=:flock -e 'open(my $f, ">>", $ARGV[0]) or die "open: $!\n"; flock($f, LOCK_EX) or die "flock: $!\n"; open(my $r, ">", $ARGV[1]) or die "ready: $!\n"; close $r; select(undef, undef, undef, 0.05) until -e $ARGV[2];' "$@"
EOF
chmod +x "$TMP/holdlock"
hold()     { rm -f "$TMP/held" "$TMP/release"; "$TMP/holdlock" "$1/teardown.lock" "$TMP/held" "$TMP/release" & HOLDER=$!; waitfor "test -e '$TMP/held'"; }   # $1=run dir: the test holds its teardown lock
release()  { touch "$TMP/release"; wait "$HOLDER"; }
lockfree() { perl -MFcntl=:flock -e 'open(my $f, ">>", $ARGV[0]) or exit 2; exit(flock($f, LOCK_EX | LOCK_NB) ? 0 : 1)' "$1/teardown.lock"; }   # $1=run dir → 0 when nobody holds its teardown lock
mkpar()    { # $1=parent run → P PD PREG: crew init --nested of a parent run whose registry has no phase yet
  P=$1 PD=$CREWIT_HOME/$1 PREG=$TMP/$1.md; printf '# %s\n\n## Decisions & incidents\n' "$1" >"$PREG"
  setstate; run init "$P" --nested --registry "$PREG" --session-id sp --session-path /s/sp.jsonl; eq "$RC" 0 "close fixture: crew init $P"; }
mksub()    { # $1=nested run $2=job [$3=the nested run's CWD] → N ND NREG J SP ST: crew sub $2 in P, then crew init $1 --nested from its pane; an old RESULT older than <job>.sent
  N=$1 ND=$CREWIT_HOME/$1 NREG=$TMP/$1.md J=$2; printf '# %s\n\n## Decisions & incidents\n' "$1" >"$NREG"
  setstate START_BUSY=0 "AGENT_NAME=$J"; waits working; run sub "$P" "$J" "$SBODY"; eq "$RC" 0 "close fixture: crew sub $P $J"
  SP=$(kv pane) ST=$(kv tab)
  setstate; RC=0; OUT=$(cd "${3:-$TMP/cwd}" && REX_BLOCK=$SP "$CREW" init "$N" --nested --registry "$NREG" --session-id sn --session-path /s/sn.jsonl 2>"$TMP/stderr") || RC=$?
  eq "$RC" 0 "close fixture: crew init $N --nested from $SP"
  printf 'OLD RESULT %s\nsecond line\n' "$J" >"$PD/$J.report.md"; touch -t 202001010000 "$PD/$J.report.md"; touch -t 202101010000 "$PD/$J.sent"; }
mkclose()  { mkpar "$1"; mksub "$2" lay "${3:-}"; }
ntab()     { # $1=job → NT NP: a run tab of the nested run, its job stopped (crew cleanup closes the tab)
  setstate; run pane "$N" P1 work "$1"; eq "$RC" 0 "close fixture: crew pane $N $1"; NT=$(kv tab_id) NP=$(kv panes); run row "$N" "$1" state stopped; }
cl()       { REX_BLOCK=$SP run close "$N" "$P" "$J" "$@"; }   # crew close from the sub-coordinator's pane
clbg()     { # $1=name, rest = more crew close args → cl in the background: $TMP/$1.out, and $TMP/$1.rc once it ended; BG
  local n=$1; shift
  ( rc=0; REX_BLOCK=$SP "$CREW" close "$N" "$P" "$J" "$@" >"$TMP/$n.out" 2>"$TMP/$n.err" || rc=$?; echo "$rc" >"$TMP/$n.rc" ) & BG=$!; }
marker()   { # $1=attempt [$2=pid, default this test's own: live] → ID: a close marker <job>.closing.<ID>, as crew close step 5 writes it
  ID=$(date +%s)-$1; printf 'pid=%s run=%s at=%s\n' "${2:-$$}" "$N" "$(date +%Y-%m-%dT%H:%M:%S%z)" >"$PD/$J.closing.$ID"; }
dclose()   { # [env words] → the detached run of attempt ID in the foreground (CREW_CLOSE_SCHEDULED), from the sub-coordinator's pane, its output to close.log as its launch line sends it
  RC=0; env "$@" CREW_CLOSE_SCHEDULED="$ID" REX_BLOCK="$SP" "$CREW" close "$N" "$P" "$J" </dev/null >>"$ND/close.log" 2>&1 || RC=$?; }
dbg()      { # $1=name [env words] → dclose in the background: $TMP/$1.rc once it ended; BG
  local n=$1; shift
  ( rc=0; env "$@" CREW_CLOSE_SCHEDULED="$ID" REX_BLOCK="$SP" "$CREW" close "$N" "$P" "$J" </dev/null >>"$ND/close.log" 2>&1 || rc=$?
    echo "$rc" >"$TMP/$n.rc" ) & BG=$!; }
scheduled(){ MK=$(find "$PD" -maxdepth 1 -name "$J.closing.*"); ID=${MK##*.closing.}; DP=$(sed -nE 's/^pid=([0-9]+) .*/\1/p' "$MK" 2>/dev/null || true); }   # after close=scheduled → MK ID DP (the marker's pid)
closelog() { sed -n "s/^- [^ ]* close $1: //p" "$ND/close.log" 2>/dev/null || true; }   # $1=attempt id → the texts of its close.log lines
markers()  { find "$PD" -maxdepth 1 -name "$J.closing.*" | wc -l | tr -d ' '; }
detached() { pgrep -f "bin/crew close $N $P $J" || true; }   # pids of a running crew close of this job
calls()    { cut -f3 "$TMP/do.log" | jq -r '.target // .pane // .tab // ""' | paste -d' ' <(cut -f2 "$TMP/do.log") - | paste -sd, -; }   # "<action> <its target, pane or tab>" per rex do since setstate
w600()     { J '{target: $p, workspace: $w, states: ["idle", "done"], timeout: 600000}' --arg p "$SP" --arg w "$(workspace_id 1)"; }   # D1's wait, CREW_CLOSE_WAIT_S at its default
pstate()   { cells "$(grep "^| $1 |" "$PREG")" | sed -n 7p; }   # $1=job → its task state in P's registry
phclosed() { grep "^## Phase .*($1) " "$PREG" | grep -c ' · closed$' || true; }   # $1=tab → 1 when its Phase line in P's registry ends " · closed"
dropf()    { awk -v p="$1" '$1 != p' "$TMP/panes" >"$TMP/panes.tmp"; /bin/mv "$TMP/panes.tmp" "$TMP/panes"; }   # $1=pane: gone, closed outside crew
snap()     { find "$PD" "$ND" "$PREG" "$NREG" -type f -exec shasum {} + | LC_ALL=C sort | shasum; }
oldreport(){ eq "$(cat "$PD/$J.report.md")" "OLD RESULT $J"$'\n'"second line" "$1: the report unchanged"; }
record_ok(){ # $1=attempt id $2=what → the close record holds its one line
  eq "$(grep -c . "$PD/$J.closed" 2>/dev/null || true)" 1 "$2: one close record line"
  assert "$(t grep -qxE -- "id=$1 run=$N pane=$SP at=$ISO" "$PD/$J.closed")" "$2: close record: $(cat "$PD/$J.closed" 2>/dev/null)"; }
notice()   { # $1=what $2=tab text $3=worktree text → the report opens with the close notice, the old RESULT under its separator
  local rp=$PD/$J.report.md re
  re="^closed: sub-coordinator $J \\(run $N\\) closed itself on the user's word in its own pane · $ISO · pane $SP · tab $2 · worktree $3\$"
  eq "$(sed -n 1,2p "$rp")" "layer: state=closed order=none tree=clean registry=$NREG"$'\n'"needs: none" "$1: notice lines 1-2"
  assert "$(t grep -qE -- "$re" <(sed -n 3p "$rp"))" "$1: notice line 3: $(sed -n 3p "$rp")"
  eq "$(sed -n '4,$p' "$rp")" "--- previous RESULT ---"$'\n'"OLD RESULT $J"$'\n'"second line" "$1: the old RESULT under the separator"; }
crefuse()  { # $1=what, rest = crew close args; caller CALLER, default the sub-coordinator's pane → exit 2, no multiplexer call, nothing written
  local what=$1 before; shift; before=$(snap); setstate
  RC=0; OUT=$(REX_BLOCK=${CALLER:-$SP} "$CREW" close "$@" 2>"$TMP/stderr") || RC=$?; L1=${OUT%%$'\n'*}
  eq "$RC" 2 "$what: exit 2"; nocall "$what"; eq "$(snap)" "$before" "$what: nothing written"; }
oneline()  { eq "$(grep -c '' "$TMP/stderr" || true)" 1 "$1: one stderr line"; }

# close 1 — wrong argument count: crew's usage list on stderr, exit 2, no multiplexer call, nothing written (fixture pa/na, through close 8)
mkclose pa na; ntab k1
for c in "" "$N" "$N $P" "$N $P $J x" "$N $P --cancel $J" "$N $P $J --cancel x"; do
  read -ra cs <<<"$c"; crefuse "close 1 ($c)" "${cs[@]}"
  eq "$(head -n 1 "$TMP/stderr")" usage: "close 1 ($c): the usage list"
  assert "$(t grep -qF '  crew close <run> <parent run> <job> [--cancel]' "$TMP/stderr")" "close 1 ($c): the usage list names crew close <run> <parent run> <job> [--cancel]"
done
# close 2 — each refusal of steps 2–4: exit 2, one stderr line, nothing written
CALLER=$(pane_id 1 1) crefuse "close 2: a caller that is not the nested run's coordinator pane" "$N" "$P" "$J"; oneline "close 2: caller"
crefuse "close 2: no parent run" "$N" nope "$J"; oneline "close 2: no parent run"
crefuse "close 2: the parent run is the run itself" "$N" "$N" "$J"; oneline "close 2: parent run = run"
cp "$PD/default-$J.tab" "$TMP/rec.save"; printf 'tab_id=%s\npanes=%s\n' "$ST" "$(pane_id 1 zz)" >"$PD/default-$J.tab"
crefuse "close 2: no default-<job> or default record of the parent lists the pane" "$N" "$P" "$J"; oneline "close 2: no record"
cp "$TMP/rec.save" "$PD/default-$J.tab"
run row "$P" "$J" pane "$(pane_id 1 zz)"
crefuse "close 2: the parent's row for the job names another pane" "$N" "$P" "$J"; oneline "close 2: another pane"
run row "$P" "$J" pane "$SP"
# close 3 — a working job of the nested run blocks: close_blocked with crew cleanup's keys; no marker, nothing detached
run row "$N" k1 state working
setstate "AGENTS=$(ag "k1=$NP=working")"; cl
eq "$RC,$L1" "1,error=close_blocked run=$N closed= gone= skipped=$NT:k1=working failed=" "close 3: close_blocked"
eq "$(markers),$(t test -e "$PD/$J.closed"),$(detached)" "0,," "close 3: no marker, no close record, nothing detached"
# close 4 — the nested cleanup's tab close fails: crew cleanup's own line and exit code; no marker
run row "$N" k1 state stopped
setstate TABCLOSE_ERR=boom; cl
eq "$RC,$L1" "1,error=tab_close closed= gone= skipped= failed=$NT:boom" "close 4: crew cleanup's line, unchanged"
eq "$(markers),$(detached)" "0," "close 4: no marker, nothing detached"
# close 5 — scheduled: the nested run tab closed; the result line; one marker whose pid is the detached run's; the nested registry's log line;
#   the detached run waits for the turn to end without holding the parent's teardown lock
cst "PANE_AGENTS=$SP=idle" "HOOK_agent_wait=$(gatefor c5)"; cl
eq "$RC,$L1" "0,run=$N job=$J parent=$P close=scheduled worktree=none" "close 5: scheduled"
eq "$(args tab_close .tab | grep -cxF "\"$NT\""),$(record "$N" run)" "1,absent" "close 5: the nested run tab closed, its record gone"
eq "$(markers)" 1 "close 5: one close marker"; scheduled
assert "$(t grep -qxE '[0-9]+-[0-9]+' <<<"$ID")" "close 5: attempt id <epoch seconds>-<pid>: $ID"
assert "$(t grep -qxE "pid=[0-9]+ run=$N at=$ISO" "$MK")" "close 5: marker line: $(cat "$MK")"
assert "$(t grep -qF "bin/crew close $N $P $J" <<<"$(ps -o command= -p "$DP" || true)")" "close 5: the marker's pid=$DP is the running detached run"
assert "$(t grep -qxE -- "- $ISO close: scheduled by its coordinator \\(pane $SP\\); it runs once that agent is idle" "$NREG")" "close 5: the nested registry logs the schedule"
atgate c5
eq "$(args agent_wait | grep -cxF "$(w600)")" 1 "close 5: the detached run waits for the turn to end, by pane id"
assert "$(t lockfree "$PD")" "close 5: the detached run does not hold the parent's teardown lock while it waits"
# close 6 — pending and cancel, while that detached run still waits
cl; eq "$RC,$L1" "1,error=close_pending run=$N job=$J" "close 6: a second call → close_pending"
cl --cancel; eq "$RC,$L1" "0,run=$N job=$J parent=$P close=cancelled" "close 6: --cancel → close=cancelled"
eq "$(markers),$(grep -c 'close: cancelled by its coordinator$' "$NREG" || true)" "0,1" "close 6: no marker left; the nested registry logs the cancel"
cl --cancel; eq "$RC,$L1" "0,run=$N job=$J parent=$P close=none" "close 6: --cancel again → close=none"
eq "$(grep -c 'close: cancelled by its coordinator$' "$NREG" || true)" 1 "close 6: a --cancel that removed nothing logs nothing"
opengate c5; waitfor "! kill -0 $DP 2>/dev/null"
eq "$(closelog "$ID")" cancelled "close 6: the detached run finds its marker gone: cancelled"
eq "$(cnt agent_get),$(cnt pane_close),$(t test -e "$PD/$J.closed")" "0,0," "close 6: no agent get, no pane close, no close record"
# close 7 — the parent's teardown lock held by the test: teardown_busy; no multiplexer call, no file written, the nested tabs untouched
ntab k2; hold "$PD"; before=$(snap); setstate
CREW_TEARDOWN_WAIT_S=1 cl
eq "$RC,$L1" "1,error=teardown_busy run=$P" "close 7: the parent's teardown lock busy"
nocall "close 7"; eq "$(snap)" "$before" "close 7: nothing written, the nested run's tabs untouched"
release
# close 8 — a --cancel while the scheduling call is in its nested cleanup (paused at that cleanup's agent list): the call ends cancelled, nothing detached
ntab k3
cst "PANE_AGENTS=$SP=idle" "HOOK_agent_list=$(gate c8)" "HOOK_agent_wait=$(gatefor c8w)"
clbg c8; B8=$BG; atgate c8
cl --cancel; eq "$RC,$L1" "0,run=$N job=$J parent=$P close=cancelled" "close 8: --cancel during the hand-off"
opengate c8; wait "$B8"
eq "$(cat "$TMP/c8.rc"),$(cat "$TMP/c8.out")" "0,run=$N job=$J parent=$P close=cancelled worktree=none" "close 8: the scheduling call ends close=cancelled"
sleep 0.3; d8=$(detached); opengate c8w
eq "$(markers),$(cnt agent_wait),$d8" "0,0," "close 8: no marker, no detached run started"
# close 5 (worktree) — the nested run's CWD differs from the parent's: worktree=kept:<its CWD>, in the notice too
mkclose pk nk "$TMP/layer"
cst "PANE_AGENTS=$SP=idle" "HOOK_agent_wait=$(gatefor c5k)"; cl
eq "$RC,$L1" "0,run=$N job=$J parent=$P close=scheduled worktree=kept:$TMP/layer" "close 5: worktree=kept:<the nested run's CWD>"
scheduled; opengate c5k; waitfor "! kill -0 ${DP:-0} 2>/dev/null"
eq "$(closelog "$ID")" "closed pane $SP (tab closed)" "close 5 (worktree): the detached run closed the pane"
notice "close 5 (worktree)" closed "kept: $TMP/layer"

# close 9 — the detached run (CREW_CLOSE_SCHEDULED, its marker written by the test), its own tab
mkclose p9 n9; cst "PANE_AGENTS=$SP=idle"; marker 9; tabs0=$(cat "$PD"/*.tab); reg0=$(cat "$PREG")
dclose
eq "$RC,$(calls),$(args agent_wait)" "0,agent_wait $SP,agent_get $SP,pane_close $SP,tab_get $ST,$(w600)" "close 9: one wait, one agent get, one pane close by pane id, the tab observed; no tab close"
record_ok "$ID" "close 9"; notice "close 9" closed none
eq "$(markers),$(closelog "$ID")" "0,closed pane $SP (tab closed)" "close 9: marker gone; close.log"
eq "$(cat "$PREG")" "$reg0" "close 9: the parent registry byte-identical"; eq "$(cat "$PD"/*.tab)" "$tabs0" "close 9: every tab record byte-identical"
# close 22 — after close 9: crew reconcile writes it into the parent registry; run again, nothing changes
cst; run reconcile "$P"
eq "$RC,$L1" "0,closed=$J dropped=" "close 22: crew reconcile"
eq "$(pstate "$J"),$(record "$P" "default-$J"),$(phclosed "$ST")" "stopped,absent,1" "close 22: row stopped, the tab record gone, the Phase line closed"
assert "$(t grep -qxF "$SP" "$PD/closed.panes")" "close 22: the pane in closed.panes"
eq "$(grep -c "close: sub-coordinator $J closed itself (run $N, pane $SP)\$" "$PREG" || true),$(t test -e "$PD/$J.closed")" "1," "close 22: logged; the close record gone"
reg1=$(cat "$PREG") cp1=$(cat "$PD/closed.panes"); cst; run reconcile "$P"
eq "$RC,$L1" "0,closed= dropped=" "close 22: run again"
eq "$(cat "$PREG")"$'\n'"$(cat "$PD/closed.panes")" "$reg1"$'\n'"$cp1" "close 22: run again, nothing changes"
# close 10 — resumed: agent get says working → no close call, no record, the report unchanged
mkclose p10 n10; cst "PANE_AGENTS=$SP=working"; waits idle; marker 10; dclose
eq "$RC,$(calls),$(args agent_wait)" "1,agent_wait $SP,agent_get $SP,$(w600)" "close 10: no close call"
eq "$(markers),$(t test -e "$PD/$J.closed"),$(closelog "$ID")" "0,,cancelled, coordinator resumed (working)" "close 10: marker gone, no record; close.log"
oldreport "close 10"
# close 11 — gave up: the wait answers timeout (CREW_CLOSE_WAIT_S=1)
mkclose p11 n11; cst "PANE_AGENTS=$SP=working"; waits timeout; marker 11; dclose CREW_CLOSE_WAIT_S=1
eq "$RC,$(calls),$(args agent_wait)" "1,agent_wait $SP,$(J '{target: $p, workspace: $w, states: ["idle", "done"], timeout: 1000}' --arg p "$SP" --arg w "$(workspace_id 1)")" "close 11: one wait of CREW_CLOSE_WAIT_S, nothing else"
eq "$(markers),$(t test -e "$PD/$J.closed"),$(closelog "$ID")" "0,,gave up, coordinator still working" "close 11: marker gone, no record; close.log"
oldreport "close 11"
# close 12 — cancelled before the decision: the marker removed while the wait runs
mkclose p12 n12; marker 12; cst "PANE_AGENTS=$SP=idle" "HOOK_agent_wait=rm -f $(printf %q "$PD/$J.closing.$ID")"; dclose
eq "$RC,$(calls),$(args agent_wait)" "0,agent_wait $SP,$(w600)" "close 12: no agent get, no close call"
eq "$(t test -e "$PD/$J.closed"),$(closelog "$ID")" ",cancelled" "close 12: no record; cancelled"
oldreport "close 12"
# close 13 — attempt identity: A scheduled and cancelled, B scheduled; A's wait answers timeout while B is paused at its pane close, its record written
mkclose p13 n13
cst "PANE_AGENTS=$SP=idle" "HOOK_agent_wait=[[ \${STUB_TAG:-} != a ]] || { $(gate c13a); err timeout; }" "HOOK_pane_close=[[ \${STUB_TAG:-} != b ]] || { $(gate c13b); }"
marker 131; IA=$ID; dbg c13a STUB_TAG=a; BA=$BG; atgate c13a
cl --cancel; eq "$RC,$L1" "0,run=$N job=$J parent=$P close=cancelled" "close 13: attempt A cancelled"
marker 132; IB=$ID; dbg c13b STUB_TAG=b; BB=$BG; atgate c13b
record_ok "$IB" "close 13: B paused at its pane close"
opengate c13a; wait "$BA"
eq "$(cat "$TMP/c13a.rc"),$(closelog "$IA")" "1,gave up, coordinator still working" "close 13: A's wait answers timeout"
assert "$(t test -e "$PD/$J.closing.$IB")" "close 13: B's marker still there after A ended"
record_ok "$IB" "close 13: B's record still there after A ended"
opengate c13b; wait "$BB"
eq "$(cat "$TMP/c13b.rc"),$(closelog "$IB"),$(cnt pane_close)" "0,closed pane $SP (tab closed),1" "close 13: B finishes; one pane close in total"
# close 14 — lost reply: pane close removes the pane, then answers an error → one pane get; the notice written, the record kept
mkclose p14 n14; cst "PANE_AGENTS=$SP=idle" CLOSE_LOST=boom; marker 14; dclose
eq "$RC,$(calls),$(args agent_wait)" "0,agent_wait $SP,agent_get $SP,pane_close $SP,pane_get $SP,tab_get $ST,$(w600)" "close 14: a lost pane close reply → one pane get, then the tab"
record_ok "$ID" "close 14"; notice "close 14" closed none
eq "$(markers),$(closelog "$ID")" "0,closed pane $SP (tab closed)" "close 14: marker gone; close.log"
run row "$P" "$J" state accepted; cst; run reconcile "$P"
eq "$RC,$L1,$(pstate "$J")" "0,closed=$J dropped=,accepted" "close 22: an accepted row stays accepted"
# close 15 — close refused: pane close fails and the pane is still listed → no notice, the record kept; reconcile drops it
mkclose p15 n15; cst "PANE_AGENTS=$SP=idle" CLOSE_ERR=boom; marker 15; dclose
eq "$RC,$(calls),$(args agent_wait)" "1,agent_wait $SP,agent_get $SP,pane_close $SP,pane_get $SP,$(w600)" "close 15: pane close refused, the pane still listed"
record_ok "$ID" "close 15: the record kept"; oldreport "close 15"
eq "$(markers),$(closelog "$ID")" "0,failed pane_close=boom, record kept" "close 15: marker gone; close.log"
assert "$(t lockfree "$PD")" "close 15: the teardown lock is free afterwards"
cst; run reconcile "$P"
eq "$RC,$L1" "0,closed= dropped=$J" "close 15: crew reconcile drops the record"
eq "$(t test -e "$PD/$J.closed"),$(grep -c "close: record of $J dropped, its pane is still open\$" "$PREG" || true)" ",1" "close 15: the record removed, logged"
eq "$(record "$P" "default-$J"),$(pstate "$J"),$(phclosed "$ST")" "tab_id=$ST"$'\n'"panes=$SP,working,0" "close 15: the tab record, the row and the Phase line unchanged"
# close 16 — outcome unknown: pane close removes the pane and fails, the pane get after it fails too; the tab holds a foreign pane
mkclose p16 n16; echo "$(pane_id 1 f16) $ST" >>"$TMP/panes"
cst "PANE_AGENTS=$SP=idle" CLOSE_LOST=boom PANEGET_ERR=bad; marker 16; dclose
eq "$RC,$(calls),$(args agent_wait)" "1,agent_wait $SP,agent_get $SP,pane_close $SP,pane_get $SP,$(w600)" "close 16: the reply lost and pane get failing: outcome unknown"
record_ok "$ID" "close 16: the record kept"; oldreport "close 16"
eq "$(markers),$(closelog "$ID")" "0,failed pane_close=boom, record kept" "close 16: marker gone; close.log"
cst; run cleanup "$P"
eq "$RC,$L1" "0,closed= gone= skipped= failed=" "close 16: crew cleanup applies the record before it selects"
eq "$(cnt tab_close),$(cnt pane_close),$(t grep -qxF "$(pane_id 1 f16) $ST" "$TMP/panes")" "0,0,y" "close 16: no tab close, the foreign pane still listed"
eq "$(t test -e "$PD/$J.closed"),$(record "$P" "default-$J"),$(phclosed "$ST"),$(pstate "$J")" ",absent,1,stopped" "close 16: the record applied"
# close 17 — a --cancel against a committed close (the detached run paused at its pane close): nothing printed meanwhile, then close=none
mkclose p17 n17; cst "PANE_AGENTS=$SP=idle" "HOOK_pane_close=$(gate c17)"; marker 17; dbg c17d; BD=$BG; atgate c17
clbg c17c --cancel; BC=$BG; sleep 0.5
eq "$(cat "$TMP/c17c.out"),$(t test -e "$TMP/c17c.rc")" "," "close 17: --cancel has printed nothing while the committed close is paused"
opengate c17; wait "$BD"; wait "$BC"
eq "$(cat "$TMP/c17d.rc"),$(closelog "$ID")" "0,closed pane $SP (tab closed)" "close 17: the committed close finishes"
eq "$(cat "$TMP/c17c.rc"),$(cat "$TMP/c17c.out")" "0,run=$N job=$J parent=$P close=none" "close 17: then --cancel answers close=none, never close=cancelled"
# close 18 — the pane (and its tab) already gone at D4: no close call; record and notice written
mkclose p18 n18; dropf "$SP"; cst PANE_AGENTS= "GONE_TABS=$ST"; marker 18; dclose
eq "$RC,$(calls),$(args agent_wait)" "0,agent_wait $SP,agent_get $SP,pane_get $SP,tab_get $ST,$(w600)" "close 18: the pane already gone: no close call"
record_ok "$ID" "close 18"; notice "close 18" closed none
eq "$(markers),$(closelog "$ID")" "0,closed pane $SP (tab closed)" "close 18: marker gone; close.log"
# close 19 — the parent's teardown lock stays busy (CREW_TEARDOWN_WAIT_S=1, held by the test)
mkclose p19 n19; cst "PANE_AGENTS=$SP=idle"; marker 19; hold "$PD"; dclose CREW_TEARDOWN_WAIT_S=1; release
eq "$RC,$(calls),$(args agent_wait)" "1,agent_wait $SP,$(w600)" "close 19: the lock busy: no agent get, no close call"
eq "$(markers),$(t test -e "$PD/$J.closed"),$(closelog "$ID")" "0,,gave up, teardown lock busy" "close 19: marker gone, no record; close.log"
oldreport "close 19"
# close 20 — a foreign pane enters the tab after the last observation (a hook on agent get adds it)
mkclose p20 n20; cst "PANE_AGENTS=$SP=idle" 'HOOK_agent_get=[[ $(jq -r .target <<<"$args") != "$C_SP" ]] || grep -q "^'"$(pane_id 1 f20)"' " "$STUB/panes" || echo "'"$(pane_id 1 f20)"' $C_ST" >>"$STUB/panes"'
marker 20; dclose
eq "$RC,$(calls),$(args agent_wait)" "0,agent_wait $SP,agent_get $SP,pane_close $SP,tab_get $ST,$(w600)" "close 20: one pane close, no tab close"
eq "$(t grep -qxF "$(pane_id 1 f20) $ST" "$TMP/panes"),$(closelog "$ID")" "y,closed pane $SP (tab kept: $ST)" "close 20: the foreign pane still listed; close.log"
notice "close 20" "kept: $ST" none
# close 24 — after close 20: crew cleanup closes neither that tab nor the foreign pane
cst; run cleanup "$P"
eq "$RC,$L1,$(cnt tab_close),$(cnt pane_close)" "0,closed= gone= skipped= failed=,0,0" "close 24: no tab close, no pane close"
eq "$(t grep -qxF "$(pane_id 1 f20) $ST" "$TMP/panes"),$(phclosed "$ST")" "y,1" "close 24: the foreign pane still listed, the Phase line closed"
# close 21 — the coordinator's pane moves to another tab after the last observation (same hook)
mkclose p21 n21; printf '%s %s\n' "$(pane_id 1 f21)" "$ST" "$(pane_id 1 f21b)" "$(tab_id 1 f21)" >>"$TMP/panes"
cst "PANE_AGENTS=$SP=idle" 'HOOK_agent_get=[[ $(jq -r .target <<<"$args") != "$C_SP" ]] || { sed "s|^$C_SP .*|$C_SP '"$(tab_id 1 f21)"'|" "$STUB/panes" >"$STUB/panes.h"; /bin/mv "$STUB/panes.h" "$STUB/panes"; }'
marker 21; dclose
eq "$RC,$(cut -f2 "$TMP/do.log" | grep -E '^(pane|tab)_close$' | paste -sd, -),$(args pane_close .pane)" "0,pane_close,\"$SP\"" "close 21: the same one pane close"
eq "$(t grep -qxF "$(pane_id 1 f21) $ST" "$TMP/panes"),$(t grep -qxF "$(pane_id 1 f21b) $(tab_id 1 f21)" "$TMP/panes")" "y,y" "close 21: no other pane of either tab closed"

# close 23 — an interrupted apply: crew reconcile ends right after it wrote the Phase line (the stubbed mv of the registry ends the process)
mkclose p23 n23; echo "$(pane_id 1 f23) $ST" >>"$TMP/panes"; cst "PANE_AGENTS=$SP=idle"; marker 23; dclose; eq "$RC" 0 "close 23: the self close"
printf 'if [[ ${!#} == %q ]]; then /bin/mv "$@"; kill -9 "$PPID"; exit 0; fi; printf %%s "$h" >"$STUB/mv.hook"\n' "$PREG" >"$TMP/mv.hook"
cst; run reconcile "$P"; rm -f "$TMP/mv.hook"
eq "$RC,$(phclosed "$ST")" "137,1" "close 23: reconcile ended right after it wrote the Phase line"
eq "$(record "$P" "default-$J")" "tab_id=$ST"$'\n'"panes=$SP" "close 23: the tab record still there"; record_ok "$ID" "close 23: the close record still there"
cst; run cleanup "$P"
eq "$RC,$L1,$(cnt tab_close)" "0,closed= gone= skipped= failed=,0" "close 23: crew cleanup applies the record again, no tab close"
eq "$(t grep -qxF "$(pane_id 1 f23) $ST" "$TMP/panes"),$(record "$P" "default-$J"),$(t test -e "$PD/$J.closed")" "y,absent," "close 23: the foreign pane listed; tab record and close record gone"
# close 26 — a requested tab that the reconcile step retires is passed over; the other requested tab is processed as today
mkclose p26 n26; echo "$(pane_id 1 f26) $ST" >>"$TMP/panes"; cst "PANE_AGENTS=$SP=idle"; marker 26; dclose; eq "$RC" 0 "close 26: the self close"
setstate; run pane "$P" P1 work w2; OT=$(kv tab_id); run row "$P" w2 state stopped
cst; run cleanup "$P" "$ST" "$OT"
eq "$RC,$L1" "0,closed=$OT gone= skipped= failed=" "close 26: the other tab closed; the retired tab in none of the lists"
eq "$(args tab_close .tab | grep -cxF "\"$ST\"" || true),$(args tab_close .tab | grep -cxF "\"$OT\"" || true)" "0,1" "close 26: no tab close of the retired tab"
# close 27 — pane get fails with another code: reconcile and cleanup leave the record, error=closed_left, no close call
mkclose p27 n27; printf 'id=%s run=%s pane=%s at=%s\n' "$(date +%s)-27" "$N" "$SP" "$(date +%Y-%m-%dT%H:%M:%S%z)" >"$PD/$J.closed"; rec0=$(cat "$PD/$J.closed")
cst PANEGET_ERR=bad; run reconcile "$P"
eq "$RC,$L1,$(cat "$PD/$J.closed")" "1,error=closed_left closed= dropped= left=$J:bad,$rec0" "close 27: crew reconcile leaves the record"
cst PANEGET_ERR=bad; run cleanup "$P"
eq "$RC,$L1,$(cut -f2 "$TMP/do.log" | grep -cE '^(tab|pane)_close$' || true)" "1,error=closed_left closed= dropped= left=$J:bad,0" "close 27: crew cleanup: the same line, no close call"
# close 28 — the legacy shared record default with two sub-coordinator panes
mkpar p28
printf '%s %s\n' "$(pane_id 1 l1)" "$(tab_id 1 l28)" "$(pane_id 1 l2)" "$(tab_id 1 l28)" >>"$TMP/panes"; printf '%s 28\n' "$(tab_id 1 l28)" >>"$TMP/tabs"
printf 'tab_id=%s\npanes=%s,%s\n' "$(tab_id 1 l28)" "$(pane_id 1 l1)" "$(pane_id 1 l2)" >"$PD/default.tab"
awk -v h="$HDR" -v t="$(tab_id 1 l28)" -v a="$(pane_id 1 l1)" -v b="$(pane_id 1 l2)" '/^## Decisions/ { print "## Phase 1 — tab 28 «x» (" t ") · gate: approved"; print h
  print "| la | " a " | la | @default |  |  | working |  |  |  |  |  |"; print "| lb | " b " | lb | @default |  |  | working |  |  |  |  |  |"; print "" } { print }' "$PREG" >"$PREG.tmp"
/bin/mv "$PREG.tmp" "$PREG"
printf 'id=1-28 run=nla pane=%s at=2026-01-01T00:00:00+0000\n' "$(pane_id 1 l1)" >"$PD/la.closed"; dropf "$(pane_id 1 l1)"
cst; run reconcile "$P"
eq "$RC,$L1" "0,closed=la dropped=" "close 28: the first sub-coordinator of the shared record"
eq "$(record "$P" default),$(phclosed "$(tab_id 1 l28)"),$(pstate la),$(pstate lb)" "tab_id=$(tab_id 1 l28)"$'\n'"panes=$(pane_id 1 l2),0,stopped,working" "close 28: the record keeps the other pane, the Phase line stays open"
printf 'id=2-28 run=nlb pane=%s at=2026-01-01T00:00:00+0000\n' "$(pane_id 1 l2)" >"$PD/lb.closed"; dropf "$(pane_id 1 l2)"
cst; run reconcile "$P"
eq "$RC,$L1" "0,closed=lb dropped=" "close 28: the second"
eq "$(record "$P" default),$(phclosed "$(tab_id 1 l28)"),$(pstate lb),$(closedpanes "$P")" "absent,1,stopped,$(pane_id 1 l1),$(pane_id 1 l2)" "close 28: the Phase line closed, the record removed"
# close 29 — crew status: closed for a row with no agent whose report opens with layer: state=closed; gone with only a close record; gone with neither
mkpar p29
awk -v h="$HDR" -v t="$(tab_id 1 f29)" -v a="$(pane_id 1 s1)" -v b="$(pane_id 1 s2)" -v c="$(pane_id 1 s3)" '/^## Decisions/ { print "## Phase 1 — tab 29 «x» (" t ") · gate: approved"; print h
  print "| sa | " a " | sa | @default |  |  | working |  |  |  |  |  |"; print "| sb | " b " | sb | @default |  |  | working |  |  |  |  |  |"
  print "| sc | " c " | sc | @default |  |  | working |  |  |  |  |  |"; print "" } { print }' "$PREG" >"$PREG.tmp"
/bin/mv "$PREG.tmp" "$PREG"
printf 'layer: state=closed order=none tree=clean registry=/x\nneeds: none\n' >"$PD/sa.report.md"
printf 'id=1-29 run=nx pane=%s at=2026-01-01T00:00:00+0000\n' "$(pane_id 1 s2)" >"$PD/sb.closed"
setstate; run status "$P"
eq "$(grep '^s[abc]'$'\t' <<<"$OUT" || true)" "$(printf 'sa\t%s\t-\t-\tclosed\tworking\nsb\t%s\t-\t-\tgone\tworking\nsc\t%s\t-\t-\tgone\tworking' "$(pane_id 1 s1)" "$(pane_id 1 s2)" "$(pane_id 1 s3)")" "close 29: closed, gone, gone"
# close 30 — cleanup first: crew cleanup paused at its agent list; a self close started meanwhile waits for it, then finishes D3–D9
mkclose p30 n30; cst "PANE_AGENTS=$SP=idle" "HOOK_agent_list=$(gate c30)"
( rc=0; "$CREW" cleanup "$P" >"$TMP/c30c.out" 2>"$TMP/c30c.err" || rc=$?; echo "$rc" >"$TMP/c30c.rc" ) & BC=$!; atgate c30
marker 30; dbg c30d; BD=$BG; waitfor "args agent_wait | grep -qxF '$(w600)'"; sleep 0.5
eq "$(cnt agent_get),$(cnt pane_close),$(t test -e "$PD/$J.closed")" "0,0," "close 30: while cleanup runs, the self close makes no agent get, no pane close, no record"
opengate c30; wait "$BC"; wait "$BD"
eq "$(cat "$TMP/c30c.rc"),$(cat "$TMP/c30d.rc"),$(closelog "$ID")" "0,0,closed pane $SP (tab closed)" "close 30: after cleanup ended, the self close finishes"
record_ok "$ID" "close 30"
# close 31 — self close first: the detached run paused at its pane close; crew cleanup started meanwhile makes no multiplexer call; then it applies the record
mkclose p31 n31; echo "$(pane_id 1 f31) $ST" >>"$TMP/panes"
cst "PANE_AGENTS=$SP=idle" "HOOK_pane_close=$(gate c31)"; marker 31; dbg c31d; BD=$BG; atgate c31; n0=$(hc)
( rc=0; "$CREW" cleanup "$P" >"$TMP/c31c.out" 2>"$TMP/c31c.err" || rc=$?; echo "$rc" >"$TMP/c31c.rc" ) & BC=$!; sleep 0.5
eq "$(hc)" "$n0" "close 31: while the self close holds the lock, crew cleanup makes no multiplexer call"
opengate c31; wait "$BD"; wait "$BC"
eq "$(cat "$TMP/c31d.rc"),$(closelog "$ID")" "0,closed pane $SP (tab kept: $ST)" "close 31: the self close finishes; the tab kept"
eq "$(cat "$TMP/c31c.rc"),$(cat "$TMP/c31c.out"),$(cnt tab_close)" "0,closed= gone= skipped= failed=,0" "close 31: cleanup applies the record first, closes no tab the notice called kept"
eq "$(record "$P" "default-$J"),$(t test -e "$PD/$J.closed"),$(phclosed "$ST")" "absent,,1" "close 31: the record applied"
# close 32 — two sub-coordinators of one parent close at the same time; one crew reconcile
mkpar p32; mksub na32 la; SPA=$SP STA=$ST NDA=$ND; mksub nb32 lb; SPB=$SP STB=$ST
cst "PANE_AGENTS=$SPA=idle $SPB=idle"
J=la N=na32 ND=$NDA SP=$SPA ST=$STA; marker 321; dbg c32a; BA=$BG
J=lb N=nb32 ND=$CREWIT_HOME/nb32 SP=$SPB ST=$STB; marker 322; dbg c32b; BB=$BG
wait "$BA"; wait "$BB"
eq "$(cat "$TMP/c32a.rc"),$(cat "$TMP/c32b.rc"),$(t test -e "$PD/la.closed"),$(t test -e "$PD/lb.closed")" "0,0,y,y" "close 32: two self closes at once, two close records"
cst; run reconcile "$P"
eq "$RC,$L1" "0,closed=la,lb dropped=" "close 32: one crew reconcile"
eq "$(pstate la),$(pstate lb),$(phclosed "$STA"),$(phclosed "$STB")" "stopped,stopped,1,1" "close 32: both rows stopped, both Phase lines closed"
eq "$(grep -c "close: sub-coordinator la closed itself (run na32, pane $SPA)\$" "$PREG" || true),$(grep -c "close: sub-coordinator lb closed itself (run nb32, pane $SPB)\$" "$PREG" || true)" "1,1" "close 32: both logged"

# close 33–37 — the real crew watch <parent run> <job> --until report, while a self close is under way
wbg()   { ( rc=0; "$CREW" watch "$P" "$J" --until report --timeout 20000 >"$TMP/$1.out" 2>"$TMP/$1.err" || rc=$?; echo "$rc" >"$TMP/$1.rc" ) & BW=$!; }   # $1=name: a watcher in the background
wdone() { # $1=name $2=what → the watcher ended with the close notice
  wait "$BW"
  eq "$(cat "$TMP/$1.rc"),$(head -n 1 "$TMP/$1.out")" "0,job=$J status=gone watch=report error=- report=fresh path=$PD/$J.report.md" "$2: exit 0, report=fresh"
  eq "$(sed -n 2p "$TMP/$1.out")" "layer: state=closed order=none tree=clean registry=$NREG" "$2: the head shows layer: state=closed"
  assert "$(t test -f "$PD/$J.seen")" "$2: <job>.seen written"; }
# close 33 — the agent gone at entry, a live marker: the watcher still runs; the notice written and the marker removed end it
mkclose p33 n33; cst "PANE_AGENTS=$SP=idle" AGENT_NAME=other; marker 33
wbg w33; sleep 1.5
assert "$(t kill -0 "$BW")" "close 33: the watcher still runs while the close marker is live"
dclose; eq "$RC" 0 "close 33: the self close"; wdone w33 "close 33"
# close 34 — a live agent disappears during the wait (agent_not_found from then on), a live marker: no watch=error
mkclose p34 n34; cst "PANE_AGENTS=$SP=idle" "AGENT_NAME=$J" 'HOOK_agent_wait=[[ $(jq -r .target <<<"$args") != lay ]] || { echo AGENT_NAME=other >>"$STUB/state"; err agent_not_found; }'; marker 34
wbg w34; waitfor "args agent_wait .target | grep -qx '\"lay\"'"; sleep 1.2
assert "$(t kill -0 "$BW")" "close 34: the agent gone during the wait, a live marker: the watcher still runs"
dclose; eq "$RC" 0 "close 34: the self close"; wdone w34 "close 34"
# close 35 — as close 34, the wait answering another error code while the status read says gone
mkclose p35 n35; cst "PANE_AGENTS=$SP=idle" "AGENT_NAME=$J" 'HOOK_agent_wait=[[ $(jq -r .target <<<"$args") != lay ]] || { echo AGENT_NAME=other >>"$STUB/state"; err boom; }'; marker 35
wbg w35; waitfor "args agent_wait .target | grep -qx '\"lay\"'"; sleep 1.2
assert "$(t kill -0 "$BW")" "close 35: the wait failing with another code, the agent gone, a live marker: the watcher still runs"
dclose; eq "$RC" 0 "close 35: the self close"; wdone w35 "close 35"
# close 36 — a marker whose pid is not running, the agent gone, no fresh report → watch=error at once
mkclose p36 n36; sleep 0 & dead=$!; wait "$dead"
cst AGENT_NAME=other; marker 36 "$dead"; t0=${EPOCHREALTIME//[!0-9]/}
run watch "$P" "$J" --until report --timeout 20000; ms=$(((${EPOCHREALTIME//[!0-9]/} - t0) / 1000))
eq "$RC,$L1" "1,error=agent_not_found job=$J status=gone watch=error error=agent_not_found report=stale path=$PD/$J.report.md" "close 36: a marker whose pid is not running"
assert "$(t test "$ms" -lt 1000)" "close 36: at once (${ms} ms)"
# close 37 — regressions: no marker, agent gone, no fresh report → watch=error; agent gone, a fresh report → report=fresh; the wait failing while the agent lives → watch=error
rm -f "$PD/$J".closing.*
cst AGENT_NAME=other; run watch "$P" "$J" --until report --timeout 20000
eq "$RC,$L1" "1,error=agent_not_found job=$J status=gone watch=error error=agent_not_found report=stale path=$PD/$J.report.md" "close 37: agent gone, no marker, no fresh report → watch=error"
touch "$PD/$J.report.md"; cst AGENT_NAME=other; run watch "$P" "$J" --until report --timeout 20000
eq "$RC,$L1" "0,job=$J status=gone watch=report error=- report=fresh path=$PD/$J.report.md" "close 37: agent gone, no marker, a fresh report → report=fresh"
touch -t 202001010000 "$PD/$J.report.md"; rm -f "$PD/$J.seen"
cst "AGENT_NAME=$J" 'HOOK_agent_wait=[[ $(jq -r .target <<<"$args") != lay ]] || err boom'; run watch "$P" "$J" --until report --timeout 20000
eq "$RC,$L1" "1,error=boom job=$J status=idle watch=error error=boom report=stale path=$PD/$J.report.md" "close 37: the wait fails with a non-timeout code while the agent lives → watch=error"

# close 38 — a committed close whose closer dies before it retired its marker (review finding 1): a --cancel waiting on the lock answers close=none.
#   The closer dies before its pane close took effect (CLOSE_ERR: the orphaned call fails), so the caller's block is still live: only then does a --cancel retire a dead marker
mkclose p38 n38; cst "PANE_AGENTS=$SP=idle" "HOOK_pane_close=$(gate c38)" CLOSE_ERR=boom; marker 38; dbg c38d; BD=$BG; atgate c38
record_ok "$ID" "close 38: the close committed"
clbg c38c --cancel; BC=$BG; sleep 0.3
kid()   { # $1=pid [$2=pgrep -f pattern] → KID: the one child of $1 (matching $2) — a process this case launched, never one found by its command line alone
  KID=$(pgrep -P "$1" ${2:+-f "$2"} || true); eq "$(wc -w <<<"$KID" | tr -d ' ')" 1 "the one child of $1${2:+ matching $2}: $KID"; }
kid "$BD"; kill -9 "$KID"; wait "$BD"; opengate c38; wait "$BC"
eq "$(cat "$TMP/c38c.rc"),$(cat "$TMP/c38c.out")" "0,run=$N job=$J parent=$P close=none" "close 38: --cancel after a committed close whose closer died → close=none, never close=cancelled"
eq "$(markers),$(grep -c 'close: cancelled by its coordinator$' "$NREG" || true)" "0,0" "close 38: the dead marker retired; no cancel logged"
record_ok "$ID" "close 38: the record kept"
# close 39 — the detached run's re-entry check refuses (review finding 2; on Rex an inspection that failed leaves no caller pane): the marker retired, interrupted
mkclose p39 n39; marker 39; setstate
RC=0; env CREW_CLOSE_SCHEDULED="$ID" REX_BLOCK= "$CREW" close "$N" "$P" "$J" </dev/null >>"$ND/close.log" 2>&1 || RC=$?
eq "$RC,$(markers),$(closelog "$ID")" "2,0,interrupted" "close 39: the refused re-entry exits 2, its marker removed, close.log says interrupted"
nocall "close 39"; eq "$(t test -e "$PD/$J.closed")" "" "close 39: no close record"; oldreport "close 39"
# close 40 — the detached run's wait fails at once while the scheduling call is still in its hand-off (review finding 3): it waits for the hand-off first
mkclose p40 n40
printf '%s' 'if [[ ${!#} == */'"$J"'.closing.* && -e $STUB/c40.first ]]; then '"$(gate c40)"'; else [[ ${!#} != */'"$J"'.closing.* ]] || touch "$STUB/c40.first"; printf %s "$h" >"$STUB/mv.hook"; fi' >"$TMP/mv.hook"
cst "PANE_AGENTS=$SP=idle" 'HOOK_agent_wait=[[ $(jq -r .target <<<"$args") != "$C_SP" ]] || err boom'
clbg c40; B40=$BG; atgate c40; sleep 0.5
eq "$(cnt agent_wait),$(markers)" "0,1" "close 40: while the hand-off is paused, the detached run makes no agent wait; the marker is there"
opengate c40; wait "$B40"
eq "$(cat "$TMP/c40.rc"),$(cat "$TMP/c40.out")" "0,run=$N job=$J parent=$P close=scheduled worktree=none" "close 40: the scheduling call ends close=scheduled"
waitfor '[[ -z $(detached) ]]'
eq "$(markers),$(sed -n 's/^- [^ ]* close [0-9]*-[0-9]*: //p' "$ND/close.log")" "0,failed agent_wait=boom" "close 40: then the wait fails: the marker retired, one close.log ending"
# close 41 — crew close and crew cleanup make no Rex call before their argument checks and teardown lock (review finding 4; plan cases 1, 7, 31)
mkclose p41 n41; setstate
REX_BLOCK=$SP run close "$N" "$P"; eq "$RC,$(grep -c . "$TMP/calls.log" || true)" "2,0" "close 41: a wrong argument count, no Rex call"
hold "$PD"
CREW_TEARDOWN_WAIT_S=1 cl; eq "$RC,$L1,$(grep -c . "$TMP/calls.log" || true)" "1,error=teardown_busy run=$P,0" "close 41: crew close behind a busy lock, no Rex call"
CREW_TEARDOWN_WAIT_S=1 REX_BLOCK=$SP run cleanup "$P"; eq "$RC,$L1,$(grep -c . "$TMP/calls.log" || true)" "1,error=teardown_busy run=$P,0" "close 41: crew cleanup behind a busy lock, no Rex call"
release
# close 42 — reconcile first (review round 2, finding 1): a closer dies after its record while a --cancel, past its checks, waits on the lock; crew reconcile
#   gets the lock first (the cancel's lock try is stopped with SIGSTOP), applies the record and retires that attempt's marker: the cancel then answers close=none
mkclose p42 n42; cst "PANE_AGENTS=$SP=idle" "HOOK_pane_close=$(gate c42)"; marker 42; dbg c42d; BD=$BG; atgate c42
record_ok "$ID" "close 42: the close committed"
kid "$BD"; kill -9 "$KID"; wait "$BD"; opengate c42; hold "$PD"
clbg c42c --cancel; BC=$BG; waitfor "pgrep -P $BC >/dev/null"; kid "$BC"; C42=$KID
waitfor "pgrep -P $C42 -x perl >/dev/null"; kid "$C42" perl; L42=$KID; kill -STOP "$L42"   # the cancel waits on the lock, past its checks
release; cst; run reconcile "$P"
eq "$RC,$L1,$(markers)" "0,closed=$J dropped=,0" "close 42: crew reconcile applies the record and retires the dead attempt's marker"
kill -CONT "$L42"; wait "$BC"
eq "$(cat "$TMP/c42c.rc"),$(cat "$TMP/c42c.out"),$(grep -c 'close: cancelled by its coordinator$' "$NREG" || true)" "0,run=$N job=$J parent=$P close=none,0" \
  "close 42: the waiting --cancel, after reconcile, answers close=none; nothing logged"
# close 43 — the detached run is terminated during the hand-off (review round 2, finding 3): its EXIT trap waits for the hand-off before it retires the marker
mkclose p43 n43
printf '%s' 'if [[ ${!#} == */'"$J"'.closing.* && -e $STUB/c43.first ]]; then '"$(gate c43)"'; else [[ ${!#} != */'"$J"'.closing.* ]] || touch "$STUB/c43.first"; printf %s "$h" >"$STUB/mv.hook"; fi' >"$TMP/mv.hook"
cst "PANE_AGENTS=$SP=idle" "HOOK_agent_wait=$(gatefor c43w)"
clbg c43; B43=$BG; atgate c43
kid "$B43"; S43=$KID; kid "$S43" '/bin/crew close '; C43=$KID   # the scheduling call, then the detached run it started
waitfor "pgrep -P $C43 -x sleep >/dev/null"   # it is in its hand-off wait (bash, its EXIT trap set), not still perl
kill -TERM "$C43"; sleep 0.5
eq "$(markers),$(cnt agent_wait)" "1,0" "close 43: the terminated detached run leaves the marker to the hand-off; no agent wait"
opengate c43; wait "$B43"
eq "$(cat "$TMP/c43.rc"),$(cat "$TMP/c43.out")" "0,run=$N job=$J parent=$P close=scheduled worktree=none" "close 43: the scheduling call ends close=scheduled"
waitfor "! kill -0 $C43 2>/dev/null"; opengate c43w
eq "$(markers),$(sed -n 's/^- [^ ]* close [0-9]*-[0-9]*: //p' "$ND/close.log")" "0,interrupted" "close 43: after the hand-off the marker is retired, close.log says interrupted"
# close 44 — a stale REX_BLOCK that matches the registry (review round 2, finding 4): after the lock, before any change, crew close inspects the
#   caller once and refuses; no marker, the nested run's tab untouched, --cancel refused too
mkclose p44 n44; ntab k44
setstate "GONE_PANES=$SP"; cl
eq "$RC,$(markers),$(cat "$TMP/calls.log")" "2,0,--autostart=false block inspect $SP --json" "close 44: a stale caller block → exit 2 after one inspection, no marker"
oneline "close 44"; assert "$(t test "$(record "$N" run)" != absent)" "close 44: the nested run's tab record untouched"
marker 44; setstate "GONE_PANES=$SP"; cl --cancel
eq "$RC,$(markers),$(grep -c . "$TMP/calls.log" || true)" "2,1,1" "close 44: --cancel from a stale caller block refused, the marker kept"
rm -f "$PD/$J".closing.*

# close 45 — (review round 3, finding 1; plan case 17): a --cancel waits on the lock behind its committed close; by the unlock the caller's pane is
#   gone, a live-caller check would refuse — nothing is left to cancel, so it answers close=none
mkclose p45 n45; cst "PANE_AGENTS=$SP=idle" "HOOK_pane_close=$(gate c45)"; marker 45; dbg c45d; BD=$BG; atgate c45
clbg c45c --cancel; BC=$BG   # the caller's block is live while $STUB/panes lists it (cst: PANEGET_LIVE)
sleep 0.5; eq "$(t test -e "$TMP/c45c.rc")" "" "close 45: the --cancel waits on the lock behind the committed close"
opengate c45; wait "$BD"; wait "$BC"
eq "$(t grep -q "^$SP " "$TMP/panes"),$(closelog "$ID")" ",closed pane $SP (tab closed)" "close 45: the committed close closed the caller's pane"
eq "$(cat "$TMP/c45c.rc"),$(cat "$TMP/c45c.out")" "0,run=$N job=$J parent=$P close=none" "close 45: then the --cancel answers close=none, not a refusal"
# close 46 — the scheduling call dies between the launch and its marker rewrite (review round 3, finding 2): the hand-off never published the detached
#   run's pid, so it commits nothing — no wait, no record, no pane close — and retires the marker (interrupted)
mkclose p46 n46
printf '%s' 'if [[ ${!#} == */'"$J"'.closing.* && -e $STUB/c46.first ]]; then '"$(gate c46)"'; else [[ ${!#} != */'"$J"'.closing.* ]] || touch "$STUB/c46.first"; printf %s "$h" >"$STUB/mv.hook"; fi' >"$TMP/mv.hook"
cst "PANE_AGENTS=$SP=idle"
clbg c46; B46=$BG; atgate c46
kid "$B46"; S46=$KID; kid "$S46" '/bin/crew close '; C46=$KID; kid "$S46" '/bin/mv '; M46=$KID   # the scheduling call, its detached run, its paused rename
waitfor "pgrep -P $C46 -x sleep >/dev/null"   # the detached run is in its hand-off wait
kill -9 "$M46" "$S46"; wait "$B46"; waitfor "! kill -0 $C46 2>/dev/null"
eq "$(markers),$(t test -e "$PD/$J.closed"),$(cut -f2 "$TMP/do.log" | grep -cE '^(agent_wait|agent_get|pane_close)$' || true),$(sed -n 's/^- [^ ]* close [0-9]*-[0-9]*: //p' "$ND/close.log")" \
  "0,,0,interrupted" "close 46: the scheduler gone before the hand-off: no marker, no record, no wait or close; close.log says interrupted"
assert "$(t grep -q "^$SP " "$TMP/panes")" "close 46: the sub-coordinator's pane still open"
# close 47 — the scheduling call dies while its marker rename is in flight, and that rename lands after (review round 4, finding 2): the detached run's
#   interruption cleanup waits for it (the rename holds the teardown lock's descriptor), so the marker is gone at the end, not restored with a dead pid
mkclose p47 n47
printf '%s' 'if [[ ${!#} == */'"$J"'.closing.* && -e $STUB/c47.first ]]; then '"$(gate c47)"'; else [[ ${!#} != */'"$J"'.closing.* ]] || touch "$STUB/c47.first"; printf %s "$h" >"$STUB/mv.hook"; fi' >"$TMP/mv.hook"
cst "PANE_AGENTS=$SP=idle"
clbg c47; B47=$BG; atgate c47
kid "$B47"; S47=$KID; kid "$S47" '/bin/crew close '; C47=$KID   # the scheduling call, its detached run; its rename stays paused at gate c47
waitfor "pgrep -P $C47 -x sleep >/dev/null"   # the detached run is in its hand-off wait
kill -9 "$S47"; wait "$B47"; sleep 0.5
eq "$(t kill -0 "$C47"),$(markers),$(sed -n 's/^- [^ ]* close [0-9]*-[0-9]*: //p' "$ND/close.log")" "y,1," \
  "close 47: while the dead scheduler's rename is in flight, the detached run has not retired the marker yet"
opengate c47; waitfor "! kill -0 $C47 2>/dev/null"
eq "$(markers),$(t test -e "$PD/$J.closed"),$(cut -f2 "$TMP/do.log" | grep -cE '^(agent_wait|agent_get|pane_close)$' || true),$(sed -n 's/^- [^ ]* close [0-9]*-[0-9]*: //p' "$ND/close.log")" \
  "0,,0,interrupted" "close 47: after the rename landed: no marker, no record, no wait or close; close.log says interrupted"
# close 48 — as close 47, but the dead scheduler's rename stays in flight past a short CREW_TEARDOWN_WAIT_S (review round 5): the detached run gives up
#   waiting for the lock and retires the marker; the rename, let run afterwards, must not bring it back, and the next crew close is not close_pending
mkclose p48 n48
printf '%s' 'if [[ ${!#} == */'"$J"'.closing.* && -e $STUB/c48.first ]]; then '"$(gate c48)"'; else [[ ${!#} != */'"$J"'.closing.* ]] || touch "$STUB/c48.first"; printf %s "$h" >"$STUB/mv.hook"; fi' >"$TMP/mv.hook"
cst "PANE_AGENTS=$SP=idle" "HOOK_agent_wait=$(gatefor c48w)"
CREW_TEARDOWN_WAIT_S=1 clbg c48; B48=$BG; atgate c48
kid "$B48"; S48=$KID; kid "$S48" '/bin/crew close '; C48=$KID; kid "$S48" '/bin/mv '; M48=$KID   # the scheduling call, its detached run, its paused rename
waitfor "pgrep -P $C48 -x sleep >/dev/null"   # the detached run is in its hand-off wait
kill -9 "$S48"; wait "$B48"; waitfor "! kill -0 $C48 2>/dev/null"   # it waits CREW_TEARDOWN_WAIT_S=1 for the lock the rename holds, then ends
eq "$(t kill -0 "$M48"),$(markers),$(sed -n 's/^- [^ ]* close [0-9]*-[0-9]*: //p' "$ND/close.log")" "y,0,interrupted" \
  "close 48: the detached run gave up on the lock and retired the marker while the rename is still in flight"
opengate c48; waitfor "! kill -0 $M48 2>/dev/null"
eq "$(markers)" 0 "close 48: the rename, let run afterwards, does not bring the marker back"
cl; eq "$RC,$L1" "0,run=$N job=$J parent=$P close=scheduled worktree=none" "close 48: the next crew close is scheduled, not refused as close_pending"
scheduled; cl --cancel; eq "$RC,$L1" "0,run=$N job=$J parent=$P close=cancelled" "close 48: that close cancelled again"
opengate c48w; waitfor "! kill -0 ${DP:-0} 2>/dev/null"

# resume — crew resume: a surviving shell block reused in place, a missing block → a new pane, a missing run tab → recreated, a launch error retried
#   in the reserved block, rollover past PANE_CAP, and its refusals (nothing started or allocated)
cd "$TMP/cwd"; REX_BLOCK=$(pane_id 1 1); NOAG='AGENTS={"result":{"agents":[]}}'
REG=$TMP/reg.resume; cp "$TMP/reg.start" "$REG"; D=$CREWIT_HOME/recovery
setstate; run init recovery --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC" 0 "resume: fixture init"
SD=$HOME/.omp/agent/sessions/-tmp-cwd; mkdir -p "$SD"
sess() { # $1=id in the file name $2=header id → creates that session file, prints its path
  local f="$SD/2026-01-01T00-00-00-000Z_$1.jsonl"
  jq -cn --arg id "$2" --arg cwd "$PWD" '{type: "session", id: $id, cwd: $cwd}' >"$f"; printf '%s\n' "$f"; }
nolaunch() { eq "$RC,$(cnt agent_start),$(cnt tab_create),$(cnt pane_split),$(cnt pane_close)" 1,0,0,0,0 "$1: refused, nothing started or allocated"; }
SF=$(sess 00000000-0000-4000-8000-000000000001 00000000-0000-4000-8000-000000000001)
RT=$(tab_id 1 40) P41=$(pane_id 1 41) P42=$(pane_id 1 42)
printf '%s %s\n' "$P41" "$RT" "$P42" "$RT" >"$TMP/panes"
printf 'tab_id=%s\npanes=%s,%s\n' "$RT" "$P41" "$P42" >"$D/run.tab"
setstate; run row recovery j1 pane "$P41" state accepted session "$SF" model prov/model-d
eq "$RC" 0 "resume: fixture row"
setstate START_BUSY=0 "$NOAG"; run resume recovery j1
eq "$L1" "error=resume_thinking job=j1" "resume legacy row: no recorded thinking level and no --thinking"; nolaunch "resume legacy row"
setstate START_BUSY=0 "$NOAG"; run resume recovery j1 --thinking xhigh --session "${SF%.jsonl}0.jsonl"
eq "$L1" "error=resume_session_conflict job=j1" "resume: a --session other than the row's verified one"; nolaunch "resume conflict"
setstate "AGENTS={\"result\":{\"agents\":[{\"name\":\"j1\",\"pane_id\":\"$P42\",\"agent_status\":\"idle\"}]}}"; run resume recovery j1 --thinking xhigh
eq "$L1" "error=resume_agent_exists job=j1" "resume: an omp under the job's name in another pane"; nolaunch "resume live omp by name"
exec {SFD}<"$SF"; setstate START_BUSY=0 "$NOAG"; run resume recovery j1 --thinking xhigh; exec {SFD}<&-
eq "$L1" "error=session_in_use job=j1" "resume: the session JSONL is held open"; nolaunch "resume open JSONL"
# a failed or interrupted lsof scan is no proof the session is free: a diagnostic, or an exit other than 1, fails closed (the stub lsof shadows the real one)
for v in "echo 'lsof: WARNING: can''t stat() nfs file system /n' >&2; exit 1:1" "exit 130:130"; do
  printf '#!/bin/sh\n%s\n' "${v%:*}" >"$TMP/bin/lsof"; chmod +x "$TMP/bin/lsof"
  setstate START_BUSY=0 "$NOAG"; run resume recovery j1 --thinking xhigh; rm -f "$TMP/bin/lsof"
  eq "$L1" "error=resume_lsof_failed job=j1 rc=${v##*:}" "resume: lsof probe failure (rc ${v##*:})"; nolaunch "resume lsof failure rc ${v##*:}"
done
printf '%s %s\n' "$P41" "$(tab_id 1 43)" "$P42" "$RT" >"$TMP/panes"
setstate START_BUSY=0 "$NOAG"; run resume recovery j1 --thinking xhigh
eq "$L1" "error=resume_foreign_pane job=j1 pane=$P41 tab_id=$(tab_id 1 43)" "resume: the block moved out of its run tab"; nolaunch "resume moved block"
printf '%s %s\n' "$P41" "$RT" "$P42" "$RT" >"$TMP/panes"
# a surviving pane another row also records (a stale row after reassignment): neither row owns it, refused before any launch
setstate; run row recovery j9 pane "$P41" state accepted
setstate START_BUSY=0 "$NOAG" "PANE_AGENTS=$P41=idle"; run resume recovery j1 --thinking xhigh
eq "$L1" "error=resume_pane_shared job=j1 pane=$P41 with=j9" "resume: a surviving pane two rows record"; nolaunch "resume shared pane"
setstate; run row recovery j9 pane "$(pane_id 1 49)"
setstate START_BUSY=0 "$NOAG" "PANE_AGENTS=$P41=idle"; run resume recovery j1 --thinking xhigh
eq "$RC,$OUT" "0,run=recovery job=j1 pane=$P41 tab_id=$RT pane_changed=no status=idle session=$SF model=prov/model-d thinking=xhigh" "resume in place: output"
eq "$(args agent_start)" "$(J '{name: "j1", pane: $p, timeout: 60000, command: ($PRE + " omp --restore " + $f + " --model prov/model-d --thinking xhigh --worker")}' --arg p "$P41" --arg f "$SF")" \
  "resume in place: one launch with the exact session, the row's model and the given thinking"
eq "$(cnt agent_start),$(cnt tab_create),$(cnt pane_split),$(cnt pane_close),$(cnt pane_rename),$(cnt agent_prompt)" 1,0,0,0,0,0 "resume in place: no allocation, close, rename or prompt"
eq "$(cell j1 2),$(cell j1 3),$(cell j1 6),$(cell j1 7),$(grep -c '^| j1 |' "$REG"),$(cat "$D/j1.thinking")" "$P41,j1,$SF,accepted,1,xhigh" \
  "resume in place: one row, task state untouched, thinking recorded"
setstate; run row recovery j1 session "reported (unverified): $SF"
setstate START_BUSY=0 "$NOAG"; run resume recovery j1
eq "$L1" "error=resume_session_required job=j1" "resume: an unverified session cell without --session"; nolaunch "resume unverified"
SX=$(sess 00000000-0000-4000-8000-000000000002 00000000-0000-4000-8000-000000000003)
setstate START_BUSY=0 "$NOAG"; run resume recovery j1 --session "$SX"
eq "$L1" "error=resume_session_invalid job=j1" "resume: the header id differs from the file name's"; nolaunch "resume header mismatch"
cp "$SF" "$TMP/outside_00000000-0000-4000-8000-000000000001.jsonl"
setstate START_BUSY=0 "$NOAG"; run resume recovery j1 --session "$TMP/outside_00000000-0000-4000-8000-000000000001.jsonl"
eq "$L1" "error=resume_session_invalid job=j1" "resume: a session outside ~/.omp/agent/sessions"; nolaunch "resume outside sessions"
setstate START_BUSY=0 "$NOAG" "PANE_AGENTS=$P41=idle"; run resume recovery j1 --session "$SF"
eq "$RC,$(kv pane_changed),$(kv thinking),$(cell j1 6)" "0,no,xhigh,$SF" "resume: an unverified row resumes with --session, the recorded thinking, and records the session"
setstate; run row recovery lay-b pane "$P42" agent lay-b role @default model prov/model-d session "$SF" state working
setstate START_BUSY=0 "$NOAG"; run resume recovery lay-b --thinking high
eq "$L1" "error=resume_nested job=lay-b" "resume: a nested coordinator's row"; nolaunch "resume nested coordinator"
# missing block: its run tab survives → one split from a surviving pane, the row moved under a Phase line of that tab
printf '%s %s\n' "$P42" "$RT" >"$TMP/panes"
setstate START_BUSY=0 "$NOAG"; run resume recovery j1
NP=$(split_new)
eq "$RC,$(kv pane),$(kv tab_id),$(kv pane_changed)" "0,$NP,$RT,yes" "resume missing block: a new pane in the run tab"
eq "$(splits),$(cnt tab_create),$(cnt pane_close),$(cnt agent_start)" "$P42 right,0,0,1" "resume missing block: one split, nothing closed"
eq "$(sed -n 's/^panes=//p' "$D/run.tab"),$(cell j1 2),$(grep -c '^| j1 |' "$REG")" "$P42,$NP,$NP,1" "resume missing block: the run record and the row hold the new pane"
assert "$(t grep -qxF "$P41" "$D/closed.panes")" "resume missing block: the gone block recorded in closed.panes"
ph=$(phline "$REG" 2 "$RT"); jr=$(grep -n '^| j1 |' "$REG" | cut -d: -f1)
assert "$(t test -n "$ph" -a "$jr" -gt "${ph:-0}" -a "$jr" -lt "$(dline "$REG")")" "resume missing block: the row under a new Phase 2 line of the run tab"
# missing run tab: recreated; a launch error leaves its root reserved in the row, and the retry reuses it
: >"$TMP/panes"
setstate START_BUSY=0 "$NOAG" START_ERR=timeout "GONE_TABS=$RT"; run resume recovery j1
TP=$(split_new); TT=$(tab_id 1 "$(cat "$TMP/ids")")
eq "$RC,$L1" "1,error=timeout step=resume job=j1 pane=$TP tab_id=$TT" "resume missing tab: the launch error"
eq "$(cnt tab_create),$(cnt pane_split),$(cnt pane_close),$(cell j1 2),$(args tab_create .label)" "1,0,0,$TP,\"${MR}🔨 recovery\"" \
  "resume missing tab: the run tab recreated, its root reserved in the row before the launch"
setstate START_BUSY=0 "$NOAG"; run resume recovery j1
eq "$RC,$(kv pane),$(kv tab_id),$(kv pane_changed),$(cnt tab_create),$(cnt pane_split)" "0,$TP,$TT,no,0,0" "resume retry: the reserved block, nothing allocated"
setstate "AGENTS={\"result\":{\"agents\":[{\"pane_id\":\"$TP\",\"agent_status\":\"working\"}]}}"; run resume recovery j1
eq "$L1" "error=resume_agent_exists job=j1" "resume: an omp on the job's pane"; nolaunch "resume live omp on the pane"
# rollover: 25 missing workers on an empty run → the run tab, then recovery tabs, 8 blocks each, nobody closed or replaced
REG=$TMP/reg.resume.cap; D=$CREWIT_HOME/rcap
printf '%s\n' "## Phase 1 — tab 9 «old» ($(tab_id 1 44)) · gate: approved" "$HDR" >"$REG"
: >"$TMP/panes"
setstate; run init rcap --registry "$REG" --session-id sid-1 --session-path /s/sid-1.jsonl
eq "$RC" 0 "resume cap: fixture init"
for ((i = 1; i <= 25; i++)); do
  printf -v id '00000000-0000-4000-8000-%012d' "$((i + 100))"; f=$(sess "$id" "$id")
  printf '| w%s | %s | w%s | @review | prov/model-r | %s | accepted | | | | | |\n' "$i" "$(pane_id 1 45)" "$i" "$f" >>"$REG"
done
setstate START_BUSY=0 "$NOAG"
for ((i = 1; i <= 25; i++)); do run resume rcap "w$i" --thinking xhigh; eq "$RC" 0 "resume cap w$i: placed and launched"; done
eq "$(awk '{print $2}' "$TMP/panes" | sort | uniq -c | awk '{print $1}' | sort -rn | paste -sd, -)" 8,8,8,1 "resume cap: 8/8/8/1 blocks per tab"
eq "$(cnt tab_create),$(cnt pane_split),$(cnt pane_close),$(cnt agent_start)" 4,21,0,25 "resume cap: new tabs and splits only, nothing closed or replaced"
eq "$(args tab_create .label | paste -sd, -)" "\"${MR}🔨 rcap\",\"${MR}🔨 rcap·restore 2\",\"${MR}🔨 rcap·restore 3\",\"${MR}🔨 rcap·restore 4\"" \
  "resume cap: the run tab, then recovery tabs restore 2..4"
eq "$(awk -F'|' '/^\| w[0-9]+ / {print $3}' "$REG" | sort -u | wc -l | tr -d ' '),$(grep -c '^## Phase 1 ' "$REG")" 25,5 "resume cap: 25 distinct panes, one Phase line per tab"

echo ok
