# shellcheck shell=bash
# herdr.sh — herdr_json and chef's requests on Herdr itself. crew sources it when the multiplexer is herdr; chef gets it through crew.
# Every verb is `herdr <the verb line>`. The few lines of herdr_json that are not are where Herdr 0.9.5 answers another thing than crew and chef expect.
# Uses crew's CALLER_PANE, CALLER_WORKSPACE and QUESTIONS_ICON, and WORKSPACE once a run is loaded.
herdr_fail()       { # $1=code $2=message → stderr: {"error":{"code":"$1","message":"$2"}}; stdout: $1; return 1
  jq -cn --arg code "$1" --arg message "$2" '{error: {$code, $message}}' >&2
  printf '%s\n' "$1"; return 1; }
herdr_cli()        { # `"${HERDR_BIN_PATH:-herdr}" "$@"` → its answer on stdout (nothing for a verb Herdr answers with nothing); on an error: Herdr's JSON to stderr,
                   #   .error.code (herdr_error when it has none) to stdout, return 1. agent_not_running (the agent ended during an agent wait) → agent_not_found, as on Rex
  local errf out code rc=0
  errf=$(mktemp)
  out=$("${HERDR_BIN_PATH:-herdr}" "$@" 2>"$errf") || rc=$?
  if ((rc == 0)); then rm -f "$errf"; [[ -z $out ]] || printf '%s\n' "$out"; return 0; fi
  cat "$errf" >&2
  code=$(jq -r '.error.code // ""' <"$errf" 2>/dev/null) || code=''
  rm -f "$errf"
  [[ $code != agent_not_running ]] || code=agent_not_found
  printf '%s\n' "${code:-herdr_error}"
  return 1; }
herdr_json()       { # the verb line "$@" → herdr_cli "$@". Not passed on as written:
                   #   agent get|read|wait|prompt|send-keys <name>   Herdr looks a name up in the whole server → only in ${WORKSPACE:-$CALLER_WORKSPACE}, as rex.sh: ONE
                   #                               agent get; an agent of another workspace → agent_not_found; else the verb goes to that agent's pane. A pane id goes as it is
                   #   agent wait --until idle     a turn that ends in a tab nobody looks at leaves the agent done, not idle → --until done too
                   #   tab list|get|create         .number is the number a tab was created with, whatever its place → its place in its workspace's list, from 1, as a
                   #                               workspace's is (a tab that list does not show, or no list: Herdr's number stays)
                   #   tab move <tab> <index>      no Herdr CLI verb → the request tab.move. insert_index counts the gaps of the order before the move, from 0:
                   #                               <index>-1 is right for a tab that moves to the left or stays, the only moves tab_order makes
                   #   pane current                without HERDR_PANE_ID Herdr answers the focused pane, another session's → pane_not_found
                   #   pane send-keys pgup|pgdn    Herdr has no name for the two keys → their bytes through pane send-text, and then one call per key
                   #   workspace report-metadata --token questions=<n>   the sidebar shows a token as it is → questions=❓<n>
  local verb="${1:-} ${2:-}" workspace=${WORKSPACE:-$CALLER_WORKSPACE} out list code w prev=''
  local -a words=()
  case $verb in
    'agent get'|'agent read'|'agent wait'|'agent prompt'|'agent send-keys')
      if [[ -n ${3:-} ]] && ! herdr_pane_id_ok "$3"; then
        out=$(herdr_cli agent get "$3") || { printf '%s\n' "$out"; return 1; }
        [[ $(jq -r '.result.agent.workspace_id // ""' <<<"$out") == "$workspace" ]] || { herdr_fail agent_not_found "agent target $3 not found in workspace ${workspace:--}"; return; }
        if [[ $2 == get ]]; then printf '%s\n' "$out"; return 0; fi
        set -- "$1" "$2" "$(jq -r '.result.agent.pane_id // ""' <<<"$out")" "${@:4}"
      fi;;
    'tab move')
      out=$(jq -cn --arg tab_id "$3" --argjson index "$4" '{id: "mv", method: "tab.move", params: {$tab_id, insert_index: ($index - 1)}}' | herdr_request)
      if jq -e 'has("result")' <<<"$out" >/dev/null 2>&1; then printf '%s\n' "$out"; return 0; fi
      printf '%s\n' "$out" >&2
      code=$(jq -r '.error.code // ""' <<<"$out" 2>/dev/null) || code=''
      printf '%s\n' "${code:-herdr_error}"; return 1;;
    'pane current') [[ -n $CALLER_PANE ]] || { herdr_fail pane_not_found "$CALLER_PANE_ENV names no pane"; return; };;
    'pane send-keys')
      if [[ " ${*:4} " == *' pgup '* || " ${*:4} " == *' pgdn '* ]]; then
        for w in "${@:4}"; do
          case $w in
            pgup) out=$(herdr_cli pane send-text "$3" $'\e[5~');;
            pgdn) out=$(herdr_cli pane send-text "$3" $'\e[6~');;
            *) out=$(herdr_cli pane send-keys "$3" "$w");;
          esac || { printf '%s\n' "$out"; return 1; }
        done
        return 0
      fi;;
  esac
  for w; do
    case "$verb $prev $w" in
      'agent wait --until idle') words+=(idle --until "done");;
      'workspace report-metadata --token questions='?*) words+=("questions=$QUESTIONS_ICON${w#questions=}");;
      *) words+=("$w");;
    esac
    prev=$w
  done
  out=$(herdr_cli "${words[@]}") || { printf '%s\n' "$out"; return 1; }
  case $verb in
    'tab list') out=$(jq -c '.result.tabs |= (to_entries | map(.value + {number: (.key + 1)}))' <<<"$out");;
    'tab get'|'tab create')
      list=$(herdr_cli tab list --workspace "$(jq -r '.result.tab.workspace_id // ""' <<<"$out")" 2>/dev/null) || list='{}'
      out=$(jq -c --argjson list "$list" '.result.tab.tab_id as $tab_id | ([$list.result.tabs[]?.tab_id] | index($tab_id)) as $place
        | if $place == null then . else .result.tab.number = $place + 1 end' <<<"$out");;
  esac
  [[ -z $out ]] || printf '%s\n' "$out"; }
herdr_socket_path() { # [default] → the socket this process's herdr calls go to, in Herdr's own order: HERDR_SOCKET_PATH, the session HERDR_SESSION names, the default session;
                    #   with the word default: the default session's
  local dir=${XDG_CONFIG_HOME:-$HOME/.config}/herdr
  if [[ ${1:-} != default && -n ${HERDR_SOCKET_PATH:-} ]]; then printf '%s\n' "$HERDR_SOCKET_PATH"
  elif [[ ${1:-} != default && ${HERDR_SESSION:-default} != default ]]; then printf '%s/sessions/%s/herdr.sock\n' "$dir" "$HERDR_SESSION"
  else printf '%s/herdr.sock\n' "$dir"; fi; }
herdr_state_home_check() { # $1=CREWIT_HOME|CHEF_HOME → returns unless it is Herdr's default state home while this process's server is another than the default session's: two servers
                    #   hand out the same ids (w1:p1), so their records never share a directory → ONE stderr line, exit 2
  local socket_path; socket_path=$(herdr_socket_path)
  [[ ${!1%/} =~ ^"$HOME"/\.omp/herdr/(crewit|chef)$ && $socket_path != "$(herdr_socket_path default)" && ! $socket_path -ef $(herdr_socket_path default) ]] || return 0
  printf '%s %s is the state home of the default herdr session, not of %s: export CREWIT_HOME and CHEF_HOME for a named herdr session\n' "$1" "${!1}" "$socket_path" >&2
  exit 2; }
herdr_request()    { # stdin ONE request line {id, method, params} → nc -U <herdr_socket_path> → stdout the reply line; no reply → no output; always returns 0
  nc -U "$(herdr_socket_path)" 2>/dev/null || true; }
herdr_caller()     { # sets CALLER_PANE=${HERDR_PANE_ID:-} CALLER_TAB CALLER_WORKSPACE CALLER_PANE_ENV=HERDR_PANE_ID from the pane's environment;
                   #   the three ids empty unless HERDR_ENV=1. No Herdr call. Never fails its caller
  # shellcheck disable=SC2034   # the four are read by crew and chef
  CALLER_PANE='' CALLER_TAB='' CALLER_WORKSPACE='' CALLER_PANE_ENV=HERDR_PANE_ID
  # shellcheck disable=SC2034
  if [[ ${HERDR_ENV:-} == 1 ]]; then CALLER_PANE=${HERDR_PANE_ID:-} CALLER_TAB=${HERDR_TAB_ID:-} CALLER_WORKSPACE=${HERDR_WORKSPACE_ID:-}; fi; }
herdr_pane_id_ok() { [[ ${1:-} =~ ^[A-Za-z0-9]+:p[A-Za-z0-9]+$ ]]; }    # a split result failing this is a failed split
herdr_tab_id_ok()  { [[ ${1:-} =~ ^[A-Za-z0-9]+:t[A-Za-z0-9]+$ ]]; }
