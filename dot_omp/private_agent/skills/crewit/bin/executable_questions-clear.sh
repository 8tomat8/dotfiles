#!/usr/bin/env bash
# questions-clear.sh [<host label>] — the way back of the questions counter: every tab label that holds one (crew's label_questions) loses it.
#   Every workspace of the calling process's multiplexer (with a label: of that host's Rex server, CREWIT_REX_HOST), every tab: tab rename to the label without the counter; prints cleared=<tab_id>.
#   The first call that fails ends it: error=<code> …, exit 1. Safe to run again. Brings its own crew: the one beside it.
set -euo pipefail
(($# <= 1)) || { printf 'usage: questions-clear.sh [<host label>]\n' >&2; exit 2; }
(($# == 0)) || export CREWIT_REX_HOST=$1 TERM_PROGRAM=rex   # a host is Rex only: crew detects rex from TERM_PROGRAM first, whatever pane this runs in
# shellcheck source=/dev/null
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/crew"
ws=$(herdr_json workspace list) || fail "error=$ws"
while IFS= read -r w; do
  tl=$(herdr_json tab list --workspace "$w") || fail "error=$tl workspace=$w"
  while IFS=$'\t' read -r t l; do
    q=$(label_questions "$l"); [[ -n $q ]] || continue
    j=$(herdr_json tab rename "$t" "${l%"$q"}") || fail "error=$j tab_id=$t"
    printf 'cleared=%s\n' "$t"
  done < <(jq -r '.result.tabs[]? | "\(.tab_id)\t\(.label // "")"' <<<"$tl")
done < <(jq -r '.result.workspaces[]?.workspace_id' <<<"$ws")
