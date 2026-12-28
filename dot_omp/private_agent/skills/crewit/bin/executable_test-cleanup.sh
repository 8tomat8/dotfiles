#!/usr/bin/env bash
# Stub-rex check for `crew cleanup`. No live Rex, no real tab, no agent launch; the registry is a temp fixture.
set -euo pipefail
export LC_ALL=en_US.UTF-8
unset TERM_PROGRAM CREWIT_MULTIPLEXER REX_BLOCK REX_SERVER CREWIT_HOME CHEF_HOME XDG_CONFIG_HOME WORKSPACE PI_SESSION_FILE \
  HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_BIN_PATH   # never the caller's Rex server, block or real chef/crew state; crew runs on its default multiplexer
HERE=$(cd "$(dirname "$0")" && pwd)
CREW=$HERE/crew
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export STUB=$TMP
mkdir -p "$TMP/bin" "$TMP/home/smoke"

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
cnt()    { awk -F'\t' -v a="$1" '$2 == a { n++ } END { print n + 0 }' "$TMP/do.log"; }   # rex do <action> calls since setstate
args()   { awk -F'\t' -v a="$1" '$2 == a { sub(/^[^\t]*\t[^\t]*\t/, ""); print }' "$TMP/do.log" | jq -cS "${2:-.}"; }   # $1=action [$2=jq filter] → its arguments, one per call
run()    { RC=0; OUT=$("$CREW" "$@" 2>"$TMP/stderr") || RC=$?; }
closed() { awk -v t="($1)" '/^## Phase/ && index($0, t) && / · closed$/ { f = 1 } END { exit !f }' "$REG"; }   # $1 = tab_id → Phase line marked

# Live agents. tab 1 is the coordinator's tab (an idle agent there must still never close it).
AGENTS=$(tr -d ' \n' <<EOF
{"result":{"agents":[
 {"name":"coord","pane_id":"$(pane_id 1 1)","tab_id":"$(tab_id 1 1)","agent_status":"idle"},
 {"name":"fail-s","pane_id":"$(pane_id 1 2)","tab_id":"$(tab_id 1 2)","agent_status":"blocked"},
 {"name":"old-s","pane_id":"$(pane_id 1 3)","tab_id":"$(tab_id 1 3)","agent_status":"blocked"},
 {"name":"done-s","pane_id":"$(pane_id 1 4)","tab_id":"$(tab_id 1 4)","agent_status":"working"},
 {"name":"live-s","pane_id":"$(pane_id 1 5)","tab_id":"$(tab_id 1 4)","agent_status":"working"},
 {"name":"new-s","pane_id":"$(pane_id 1 6)","tab_id":"$(tab_id 1 5)","agent_status":"blocked"},
 {"name":"moved-s","pane_id":"$(pane_id 1 8)","tab_id":"$(tab_id 1 5)","agent_status":"blocked"},
 {"name":null,"pane_id":"$(pane_id 1 7)","tab_id":"$(tab_id 1 6)","agent_status":"unknown"},
 {"name":"idle-s","pane_id":"$(pane_id 1 10)","tab_id":"$(tab_id 1 a)","agent_status":"idle"}]}}
EOF
)
setstate() {  # stub state: defaults + KEY=VALUE overrides; CLOSE_ERR = space-separated "<tab_id>:<code>"; resets the call logs
  { printf '%s=%q\n' AGENTS "$AGENTS" CLOSE_ERR '' REX_DOWN ''; local kv; for kv; do printf '%s=%q\n' "${kv%%=*}" "${kv#*=}"; done; } >"$TMP/state"
  : >"$TMP/calls.log"; : >"$TMP/do.log"
}
# rex stub: logs "$*" to calls.log; every `do` also logs "<target>\t<action>\t<args JSON>" to do.log, runs HOOK_<action>, then answers.
# REX_DOWN: no server. A block's session is its own id (block: → session:, last group zeroed), its window tab 1 of its workspace.
cat >"$TMP/bin/rex" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STUB/calls.log"
# shellcheck source=/dev/null
source "$STUB/state"
[[ ${1:-} == --autostart=false ]] || { echo 'Error: stub: called without --autostart=false' >&2; exit 2; }
shift
[[ -z $REX_DOWN ]] || { echo 'Error: no Rex server is running' >&2; exit 4; }
rex_id()       { # $1=session|window|block $2=workspace name (≤ 4 characters) $3=tab or pane name (≤ 6 characters, "" for a session)
               #   → "$1:<hex of $2's bytes, left-padded with 0 to 8 digits>-0000-4000-8000-<hex of $3's bytes, padded to 12>"
  local w t
  w=$(printf '%s' "$2" | od -An -tx1 | tr -d ' \n'); t=$(printf '%s' "$3" | od -An -tx1 | tr -d ' \n')
  printf '%s:%s-0000-4000-8000-%s\n' "$1" "$(printf '%8s' "$w" | tr ' ' 0)" "$(printf '%12s' "$t" | tr ' ' 0)"; }
err() { printf '{"error":{"code":"%s","message":"stub"},"id":"rex"}\n' "$1"; exit 0; }   # rex_do reads the code from stdout
case $1 in
  block)    [[ $2 == inspect && ${4:-} == --json ]] || { echo "Error: stub: $*" >&2; exit 2; }
            w=${3#block:}; w=${w%????????????}
            printf '{"session_id":"session:%s000000000000","block":{"block_id":"%s","window_id":"window:%s000000000031"}}\n' "$w" "$3" "$w";;
  send-key|window) ;;
  do)       if [[ $2 == */* ]]; then action=$4; else action=$2; fi
            args=$(cat); printf '%s\t%s\t%s\n' "$2" "$action" "$args" >>"$STUB/do.log"
            hook=HOOK_$action; eval "${!hook:-}"
            case $action in
              agent_list) printf '%s\n' "$AGENTS";;
              tab_list)   printf '{"result":{"tabs":[{"tab_id":"%s","number":1},{"tab_id":"%s","number":2}]}}\n' "$(rex_id window 1 1)" "$(rex_id window 1 2)";;
              tab_close)  tab=$(jq -r .tab <<<"$args")
                          for p in $CLOSE_ERR; do [[ $tab != "${p%:*}" ]] || err "${p##*:}"; done; echo '{"result":{}}';;   # split at the last ':': a Rex id holds one
              *)          err stub_unknown_command;;
            esac;;
  *)        echo "Error: stub: unknown command $1" >&2; exit 2;;
esac
EOF
chmod +x "$TMP/bin/rex"
export PATH=$TMP/bin:$PATH CREWIT_HOME=$TMP/home REX_CONFIG=$TMP/cfg/init.lua CREWIT_REX_PASTE_WAIT_S=0

REG=$TMP/crewit.md
HDR='| job | pane | agent | role alias | resolved model | worker session | task state | scope (owned paths) | depends on | acceptance | report | watcher job |'
r() { printf '| %s | %s | %s | @implementation | m | unavailable | %s | - | - | - | - | - |\n' "$1" "$2" "$1" "$3"; }   # job pane state
phase() { printf '## Phase %s · gate: approved\n%s\n|%s\n' "$1" "$HDR" "$(printf -- '---|%.0s' {1..12})"; }
{
  echo '# crewit — smoke'
  phase "1 — tab 9 «smoke·P1·gone» ($(tab_id 1 9))"                                       # missing tab, first in order
  phase "2 — tab 2 «smoke·P2·fail» ($(tab_id 1 2)), tab 1 «smoke·coord» ($(tab_id 1 1))"  # failed worker + coordinator tab
  r fail-s "$(pane_id 1 2)" stopped
  phase "3 — tab 3 «smoke·P3·esc» ($(tab_id 1 3))"                                        # replaced, Esc sent only
  r old-s "$(pane_id 1 3)" interrupt-requested
  phase "4 — tab 4 «smoke·P4·shared» ($(tab_id 1 4))"                                     # finished pane + active sibling
  r done-s "$(pane_id 1 4)" validated; r live-s "$(pane_id 1 5)" working
  phase "5 — tab 5 «smoke·P5·ident» ($(tab_id 1 5))"                                      # stale pane row; row pane ≠ live pane
  r gone-s "$(pane_id 1 6)" stopped; r moved-s "$(pane_id 1 9)" stopped
  phase "6 — tab 6 «smoke·P6·anon» ($(tab_id 1 6))"                                       # unnamed agent matched by pane
  r anon-s "$(pane_id 1 7)" accepted
  phase "7 — tab 8 «smoke·P7·deny» ($(tab_id 1 8))"                                       # genuine close failure
  phase "8 — tab 10 «smoke·P8·idle» ($(tab_id 1 a))"                                      # settled, after the failure
  r idle-s "$(pane_id 1 10)" working
  printf '\n## Decisions & incidents\n'
} >"$REG"
printf '%s=%q\n' RUN smoke WORKSPACE "$(workspace_id 1)" COORD_TAB "$(tab_id 1 1)" COORD_PANE "$(pane_id 1 1)" CWD "$TMP" REGISTRY "$REG" >"$CREWIT_HOME/smoke/crew.env"
SKIP="$(tab_id 1 3):old-s=blocked $(tab_id 1 4):live-s=working $(tab_id 1 5):new-s=blocked $(tab_id 1 5):moved-s=blocked"

# 1 — missing first tab, genuine failure mid-loop: every other tab still processed; exit 1 with error=tab_close
setstate "CLOSE_ERR=$(tab_id 1 9):tab_not_found $(tab_id 1 8):tab_close_denied"
run cleanup smoke
eq "$RC" 1 "1: exit"
eq "$OUT" "error=tab_close closed=$(tab_id 1 2),$(tab_id 1 6),$(tab_id 1 a) gone=$(tab_id 1 9) skipped=$SKIP failed=$(tab_id 1 8):tab_close_denied" "1: output"
eq "$(args tab_close .tab | tr -d '"' | paste -sd, -)" "$(tab_id 1 9),$(tab_id 1 2),$(tab_id 1 6),$(tab_id 1 8),$(tab_id 1 a)" \
  "1: closes attempted in registry order, loop continued past gone and failed"
eq "$(args tab_close "select(.tab == \"$(tab_id 1 1)\")" | grep -c . || true)" 0 "1: coordinator tab never closed"
assert "$(t grep -qF '"code":"tab_close_denied"' "$TMP/stderr")" "1: error JSON on stderr"
for tb in "$(tab_id 1 9)" "$(tab_id 1 2)" "$(tab_id 1 6)" "$(tab_id 1 a)"; do assert "$(t closed "$tb")" "1: Phase line of $tb marked closed"; done
for tb in "$(tab_id 1 3)" "$(tab_id 1 4)" "$(tab_id 1 5)" "$(tab_id 1 8)"; do if closed "$tb"; then echo "FAIL: 1: Phase line of $tb left open"; last; exit 1; fi; done
assert "$(t grep -q "cleanup: already closed $(tab_id 1 9)\$" "$REG")" "1: log already closed"
assert "$(t grep -qF "cleanup: close failed $(tab_id 1 8) (tab_close_denied)" "$REG")" "1: log close failed"
assert "$(t grep -q "cleanup: closed $(tab_id 1 2)\$" "$REG")" "1: log closed"
assert "$(t grep -qF "cleanup: skipped $(tab_id 1 5) ($(tab_id 1 5):new-s=blocked, $(tab_id 1 5):moved-s=blocked)" "$REG")" "1: log skipped"

# 2 — rerun: reconciled tabs excluded, the genuine failure retried
setstate
run cleanup smoke
eq "$RC" 0 "2: exit"
eq "$OUT" "closed=$(tab_id 1 8) gone= skipped=$SKIP failed=" "2: output"
eq "$(args tab_close .tab | tr -d '"' | paste -sd, -)" "$(tab_id 1 8)" "2: only the failed tab retried"
assert "$(t closed "$(tab_id 1 8)")" "2: Phase line of $(tab_id 1 8) marked closed"

# 3 — the coordinator marks the replaced worker stopped → its tab becomes eligible
run row smoke old-s state stopped; eq "$RC" 0 "3: row exit"
setstate
run cleanup smoke
eq "$OUT" "closed=$(tab_id 1 3) gone= skipped=$(tab_id 1 4):live-s=working $(tab_id 1 5):new-s=blocked $(tab_id 1 5):moved-s=blocked failed=" "3: output"
eq "$(args tab_close .tab | tr -d '"' | paste -sd, -)" "$(tab_id 1 3)" "3: only the stopped worker's tab closed"

# 4 — idempotent: nothing left to close
setstate
run cleanup smoke
eq "$RC" 0 "4: exit"
eq "$(cnt tab_close)" 0 "4: no tab close"

# status still reads the same rows (shared registry_rows)
setstate
run status smoke
eq "$(grep '^fail-s' <<<"$OUT")" "fail-s"$'\t'"$(pane_id 1 2)"$'\t'"$(tab_id 1 2)"$'\t2\tblocked\tstopped' "status: row"

echo ok
