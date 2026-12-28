#!/usr/bin/env bash
# questions-show.sh — the chef's count of open blocking questions on the top line of its workspace in the multiplexer's panel: "<state> · chef ❓<n>".
#   Reports it as the token questions of CHEF_WORKSPACE (source questions); on Rex the module's label_of puts it at the end of the session label.
#   Writes ONLY when the caller is the chef that chef.env records: its pane (the variable $CALLER_PANE_ENV names) is CHEF_PANE and its omp session ($PI_SESSION_FILE) is
#   CHEF_SESSION_PATH. A second pane of the chef's tab, another session in the chef's pane, and every other session change nothing.
#   n = the items of "${PI_SESSION_FILE%.jsonl}/local/questions.json" titled "blocking — …" with Status pending or revisit — crew's
#   questions_show counts the same way; no such file → 0. n ≥ 1 → --token questions=<n>; 0 → --clear-token questions.
#   Then it retires the count a former chef left: chef init records a new workspace when the chef moves, and the old one, when it lives on,
#   would show its last number for good. ONE workspace list; every OTHER workspace whose tokens hold questions → --clear-token questions there.
#   Never fails its caller: stdout empty, exit 0 (2 on an argument). Whatever stops the chef's own report → ONE stderr line
#   "warn: questions not shown: <code>" (no_chef | not_chef_pane | not_chef_session | ledger_unreadable | the report's error code), and nothing
#   more runs. A list or a retiring clear that fails → "warn: questions not retired: <code>[ workspace=<id>]", and it goes on. Outside a pane: nothing.
set -euo pipefail
(($# == 0)) || { printf 'usage: questions-show.sh\n' >&2; exit 2; }
# shellcheck source=/dev/null
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/crew"
[[ -n ${!CALLER_PANE_ENV:-} ]] || exit 0
skip() { printf 'warn: questions not shown: %s\n' "$1" >&2; exit 0; }
late() { printf 'warn: questions not retired: %s\n' "$1" >&2; }
env=${CHEF_HOME:-$HOME/.omp/$CREWIT_MULTIPLEXER/chef}/chef.env   # chef's own rule for its state home
[[ -f $env ]] || skip no_chef
CHEF_WORKSPACE='' CHEF_PANE='' CHEF_SESSION_PATH=''
# shellcheck source=/dev/null
source "$env"
[[ -n ${!CALLER_PANE_ENV:-} && ${!CALLER_PANE_ENV} == "$CHEF_PANE" ]] || skip not_chef_pane
[[ ${PI_SESSION_FILE:-} == /*.jsonl && $PI_SESSION_FILE == "$CHEF_SESSION_PATH" ]] || skip not_chef_session
ledger=${PI_SESSION_FILE%.jsonl}/local/questions.json; n=0
if [[ -e $ledger || -L $ledger ]]; then
  n=$(jq '[.items[]? | select((.title | startswith("blocking — ")) and (.fields.Status | IN("pending", "revisit")))] | length' "$ledger" 2>/dev/null) || n=''
  [[ $n =~ ^[0-9]+$ ]] || skip ledger_unreadable
fi
if ((n > 0)); then words=(--token "questions=$n"); else words=(--clear-token questions); fi
j=$(herdr_json workspace report-metadata "$CHEF_WORKSPACE" --source questions "${words[@]}" 2>>"$HERDR_ERRS") || skip "$j"
if ! j=$(herdr_json workspace list 2>>"$HERDR_ERRS"); then late "$j"; exit 0; fi
while IFS= read -r w; do
  j=$(herdr_json workspace report-metadata "$w" --source questions --clear-token questions 2>>"$HERDR_ERRS") || late "$j workspace=$w"
done < <(jq -r --arg own "$CHEF_WORKSPACE" '.result.workspaces[]? | select(.workspace_id != $own and (.tokens | objects | has("questions"))) | .workspace_id' <<<"$j")
