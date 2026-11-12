#!/usr/bin/env bash
# Stub-herdr regression check for `crew cleanup`. No live Herdr, no real tab, no agent launch; the registry is a temp fixture.
set -euo pipefail
export LC_ALL=en_US.UTF-8
HERE=$(cd "$(dirname "$0")" && pwd)
CREW=$HERE/crew
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export STUB=$TMP
mkdir -p "$TMP/bin" "$TMP/home/smoke"

last()   { printf '  last crew stdout: %s\n  last crew stderr: %s\n' "${OUT:-}" "$(cat "$TMP/stderr" 2>/dev/null)"; }
assert() { [[ $1 ]] || { echo "FAIL: $2"; last; exit 1; }; }
t()      { "$@" >/dev/null 2>&1 && echo y || true; }                     # command succeeded → non-empty
eq()     { [[ $1 == "$2" ]] || { printf 'FAIL: %s\n  got:  %s\n  want: %s\n' "$3" "$1" "$2"; last; exit 1; }; }
cnt()    { grep -c -- "$1" "$TMP/calls.log" || true; }
run()    { RC=0; OUT=$("$CREW" "$@" 2>"$TMP/stderr") || RC=$?; }
closed() { awk -v t="($1)" '/^## Phase/ && index($0, t) && / · closed$/ { f = 1 } END { exit !f }' "$REG"; }   # $1 = tab_id → Phase line marked

# Live agents. t1 is the coordinator's tab (an idle agent there must still never close it).
AGENTS=$(tr -d ' \n' <<'EOF'
{"result":{"agents":[
 {"name":"coord","pane_id":"w1:p1","tab_id":"w1:t1","agent_status":"idle"},
 {"name":"fail-s","pane_id":"w1:p2","tab_id":"w1:t2","agent_status":"blocked"},
 {"name":"old-s","pane_id":"w1:p3","tab_id":"w1:t3","agent_status":"blocked"},
 {"name":"done-s","pane_id":"w1:p4","tab_id":"w1:t4","agent_status":"working"},
 {"name":"live-s","pane_id":"w1:p5","tab_id":"w1:t4","agent_status":"working"},
 {"name":"new-s","pane_id":"w1:p6","tab_id":"w1:t5","agent_status":"blocked"},
 {"name":"moved-s","pane_id":"w1:p8","tab_id":"w1:t5","agent_status":"blocked"},
 {"name":null,"pane_id":"w1:p7","tab_id":"w1:t6","agent_status":"unknown"},
 {"name":"idle-s","pane_id":"w1:p10","tab_id":"w1:ta","agent_status":"idle"}]}}
EOF
)
setstate() {  # stub state: defaults + KEY=VALUE overrides; CLOSE_ERR = space-separated "<tab_id>:<code>"; resets the call log
  { printf '%s=%q\n' AGENTS "$AGENTS" CLOSE_ERR ''; local kv; for kv; do printf '%s=%q\n' "${kv%%=*}" "${kv#*=}"; done; } >"$TMP/state"
  : >"$TMP/calls.log"
}
cat >"$TMP/bin/herdr" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STUB/calls.log"
# shellcheck source=/dev/null
source "$STUB/state"
err() { printf '{"error":{"code":"%s","message":"stub"},"id":"stub"}\n' "$1" >&2; exit 1; }
case "$1 $2" in
  "agent list") printf '%s\n' "$AGENTS";;
  "tab list")   echo '{"result":{"tabs":[{"tab_id":"w1:t1","number":1},{"tab_id":"w1:t2","number":2}]}}';;
  "tab close")  for p in $CLOSE_ERR; do [[ $3 != "${p%:*}" ]] || err "${p##*:}"; done; echo '{"result":{}}';;   # tab ids contain ':'
  *)            err stub_unknown_command;;
esac
EOF
chmod +x "$TMP/bin/herdr"
export PATH=$TMP/bin:$PATH CREWIT_HOME=$TMP/home

REG=$TMP/crewit.md
HDR='| job | pane | agent | role alias | resolved model | worker session | task state | scope (owned paths) | depends on | acceptance | report | watcher job |'
r() { printf '| %s | %s | %s | @implementation | m | unavailable | %s | - | - | - | - | - |\n' "$1" "$2" "$1" "$3"; }   # job pane state
phase() { printf '## Phase %s · gate: approved\n%s\n|%s\n' "$1" "$HDR" "$(printf -- '---|%.0s' {1..12})"; }
{
  echo '# crewit — smoke'
  phase '1 — tab 9 «smoke·P1·gone» (w1:t9)'                                    # missing tab, first in order
  phase '2 — tab 2 «smoke·P2·fail» (w1:t2), tab 1 «smoke·coord» (w1:t1)'      # failed worker + coordinator tab
  r fail-s w1:p2 stopped
  phase '3 — tab 3 «smoke·P3·esc» (w1:t3)'                                     # replaced, Esc sent only
  r old-s w1:p3 interrupt-requested
  phase '4 — tab 4 «smoke·P4·shared» (w1:t4)'                                  # finished pane + active sibling
  r done-s w1:p4 validated; r live-s w1:p5 working
  phase '5 — tab 5 «smoke·P5·ident» (w1:t5)'                                   # stale pane row; row pane ≠ live pane
  r gone-s w1:p6 stopped; r moved-s w1:p9 stopped
  phase '6 — tab 6 «smoke·P6·anon» (w1:t6)'                                    # unnamed agent matched by pane
  r anon-s w1:p7 accepted
  phase '7 — tab 8 «smoke·P7·deny» (w1:t8)'                                    # genuine close failure
  phase '8 — tab 10 «smoke·P8·idle» (w1:ta)'                                   # settled, after the failure
  r idle-s w1:p10 working
  printf '\n## Decisions & incidents\n'
} >"$REG"
printf '%s=%q\n' RUN smoke WORKSPACE w1 COORD_TAB w1:t1 COORD_PANE w1:p1 CWD "$TMP" REGISTRY "$REG" >"$CREWIT_HOME/smoke/crew.env"
SKIP='w1:t3:old-s=blocked w1:t4:live-s=working w1:t5:new-s=blocked w1:t5:moved-s=blocked'

# 1 — missing first tab, genuine failure mid-loop: every other tab still processed; exit 1 with error=tab_close
setstate 'CLOSE_ERR=w1:t9:tab_not_found w1:t8:tab_close_denied'
run cleanup smoke
eq "$RC" 1 "1: exit"
eq "$OUT" "error=tab_close closed=w1:t2,w1:t6,w1:ta gone=w1:t9 skipped=$SKIP failed=w1:t8:tab_close_denied" "1: output"
eq "$(grep '^tab close' "$TMP/calls.log" | paste -sd, -)" "tab close w1:t9,tab close w1:t2,tab close w1:t6,tab close w1:t8,tab close w1:ta" \
  "1: closes attempted in registry order, loop continued past gone and failed"
eq "$(cnt '^tab close w1:t1$')" 0 "1: coordinator tab never closed"
assert "$(t grep -qF '"code":"tab_close_denied"' "$TMP/stderr")" "1: herdr JSON on stderr"
for tb in w1:t9 w1:t2 w1:t6 w1:ta; do assert "$(t closed "$tb")" "1: Phase line of $tb marked closed"; done
for tb in w1:t3 w1:t4 w1:t5 w1:t8; do if closed "$tb"; then echo "FAIL: 1: Phase line of $tb left open"; last; exit 1; fi; done
assert "$(t grep -q 'cleanup: already closed w1:t9$' "$REG")" "1: log already closed"
assert "$(t grep -qF 'cleanup: close failed w1:t8 (tab_close_denied)' "$REG")" "1: log close failed"
assert "$(t grep -q 'cleanup: closed w1:t2$' "$REG")" "1: log closed"
assert "$(t grep -qF 'cleanup: skipped w1:t5 (w1:t5:new-s=blocked, w1:t5:moved-s=blocked)' "$REG")" "1: log skipped"

# 2 — rerun: reconciled tabs excluded, the genuine failure retried
setstate
run cleanup smoke
eq "$RC" 0 "2: exit"
eq "$OUT" "closed=w1:t8 gone= skipped=$SKIP failed=" "2: output"
eq "$(grep '^tab close' "$TMP/calls.log" | paste -sd, -)" "tab close w1:t8" "2: only the failed tab retried"
assert "$(t closed w1:t8)" "2: Phase line of w1:t8 marked closed"

# 3 — the coordinator marks the replaced worker stopped → its tab becomes eligible
run row smoke old-s state stopped; eq "$RC" 0 "3: row exit"
setstate
run cleanup smoke
eq "$OUT" "closed=w1:t3 gone= skipped=w1:t4:live-s=working w1:t5:new-s=blocked w1:t5:moved-s=blocked failed=" "3: output"
eq "$(grep '^tab close' "$TMP/calls.log" | paste -sd, -)" "tab close w1:t3" "3: only the stopped worker's tab closed"

# 4 — idempotent: nothing left to close
setstate
run cleanup smoke
eq "$RC" 0 "4: exit"
eq "$(cnt '^tab close')" 0 "4: no tab close"

# status still reads the same rows (shared registry_rows)
setstate
run status smoke
eq "$(grep '^fail-s' <<<"$OUT")" $'fail-s\tw1:p2\tw1:t2\t2\tblocked\tstopped' "status: row"

echo ok
