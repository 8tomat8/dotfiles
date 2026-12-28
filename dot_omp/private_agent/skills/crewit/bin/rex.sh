# shellcheck shell=bash
# rex.sh — herdr_json and chef's requests on Rex. crew sources it; chef gets it through crew.
# Every Herdr verb is one call of an action of the Rex config module crewit.lua (rex do <action>), which returns the JSON
# `herdr <verb>` prints. This file only builds each action's arguments from the verb line and forwards the answer.
# Uses crew's prog_cmd and CREWIT_HOME, and WORKSPACE once a run is loaded.
CREWIT_REX_PASTE_WAIT_S=${CREWIT_REX_PASTE_WAIT_S:-0.2}   # calibration knob: pause between the paste of a prompt and its Enter

rex()            { # a missing server is an error, never started here. Every call names its target, so none runs with REX_BLOCK:
                 #   rex would resolve a -b/block target only inside the session REX_BLOCK names (a block of another session: "not found")
                 #   CREWIT_REX_HOST=<host label> → -S <it>; CREWIT_REX_TIMEOUT=<duration> → --timeout <it>. Both set only by chef's forward, as prefix assignments
  env -u REX_BLOCK rex --autostart=false ${CREWIT_REX_HOST:+-S "$CREWIT_REX_HOST"} ${CREWIT_REX_TIMEOUT:+--timeout "$CREWIT_REX_TIMEOUT"} "$@"; }
rex_fail()       { # $1=code $2=message → stderr: {"error":{"code":"$1","message":"$2"},"id":"rex"}; stdout: $1; return 1
  jq -cn --arg code "$1" --arg message "$2" '{error: {$code, $message}, id: "rex"}' >&2
  printf '%s\n' "$1"; return 1; }
rex_cli()        { # $@=rex arguments → rex's stdout. Failure → rex_fail: stderr "block target … not found" → pane_not_found; anything else → rex_error
  local errf out err rc=0
  errf=$(mktemp)
  out=$(rex "$@" 2>"$errf") || rc=$?
  err=$(<"$errf"); rm -f "$errf"
  if ((rc == 0)); then [[ -z $out ]] || printf '%s\n' "$out"; return 0; fi
  if [[ $err == *'block target '*' not found'* ]]; then rex_fail pane_not_found "$err"; else rex_fail rex_error "${err:-rex $1: exit $rc}"; fi; }
rex_arg()        { # $1=flag, rest=the verb line → the word after the first $1; "" when absent
  local flag=$1; shift
  while (($#)); do if [[ $1 == "$flag" ]]; then printf '%s\n' "${2:-}"; return 0; fi; shift; done; }
rex_caller()     { # sets CALLER_PANE=${REX_BLOCK:-} CALLER_TAB CALLER_WORKSPACE CALLER_PANE_ENV=REX_BLOCK from ONE `rex block inspect "$REX_BLOCK" --json`;
                 #   REX_BLOCK empty, not a live block, or no server → the three ids empty. Reads no HERDR_* variable. Never fails its caller.
                 #   A plain rex call on purpose: it must work when the module is missing, so the gate still says not_in_rex only when that is true
  local j=''
  # shellcheck disable=SC2034   # CALLER_PANE_ENV is read by crew and chef
  CALLER_PANE=${REX_BLOCK:-} CALLER_TAB='' CALLER_WORKSPACE='' CALLER_PANE_ENV=REX_BLOCK
  if [[ -n $CALLER_PANE ]]; then j=$(rex_cli block inspect "$CALLER_PANE" --json 2>/dev/null) || j=''; fi
  IFS=$'\t' read -r CALLER_TAB CALLER_WORKSPACE < <(jq -r --arg pane_id "$CALLER_PANE" \
    'select(.block.block_id == $pane_id) | [.block.window_id // "", .session_id // ""] | @tsv' <<<"$j" 2>/dev/null) || true
  [[ -n $CALLER_TAB && -n $CALLER_WORKSPACE ]] || CALLER_PANE='' CALLER_TAB='' CALLER_WORKSPACE=''; }
rex_env_prefix() { # → stdout: the words every program started on Rex gets, escaped as prog_cmd escapes; CHEF_HOME and REX_SERVER only when set
                 #   (Herdr's variables removed, so the Herdr extensions stay off; the multiplexer and the state homes passed on)
  local -a words=(env -u HERDR_ENV -u HERDR_PANE_ID -u HERDR_TAB_ID -u HERDR_WORKSPACE_ID -u HERDR_SOCKET_PATH -u HERDR_BIN_PATH
    CREWIT_MULTIPLEXER=rex "CREWIT_HOME=$CREWIT_HOME")
  [[ -z ${CHEF_HOME:-} ]] || words+=("CHEF_HOME=$CHEF_HOME")
  [[ -z ${REX_SERVER:-} ]] || words+=("REX_SERVER=$REX_SERVER")
  prog_cmd "${words[@]}"; }
rex_module()     { # → stdout: <config dir>/crewit.lua; the config dir is $(dirname "$REX_CONFIG") when REX_CONFIG is set, else ${XDG_CONFIG_HOME:-$HOME/.config}/rex
  if [[ -n ${REX_CONFIG:-} ]]; then printf '%s/crewit.lua\n' "$(dirname "$REX_CONFIG")"
  else printf '%s/rex/crewit.lua\n' "${XDG_CONFIG_HOME:-$HOME/.config}"; fi; }
rex_do()         { # $1=action $2=its arguments, ONE JSON object → herdr_json's contract for the action's answer:
                 #   {"result":…} → stdout, return 0 (an empty workspaces | tabs | panes | agents comes back as {} and is printed as []; pane_read and agent_read print .result.text raw)
                 #   {"error":{"code":…}} → that JSON to stderr, the code to stdout, return 1
                 #   rex says `no action named`, or `reading script` → rex_fail rex_config_missing; any other rex failure → rex_fail rex_error
                 #   agent_wait and agent_start wait, which only the script form can: they run as rex do <module file> --action <name>
  local errf out err code rc=0
  errf=$(mktemp)
  if [[ $1 == agent_wait || $1 == agent_start ]]; then out=$(rex 'do' "$(rex_module)" --action "$1" --args - <<<"$2" 2>"$errf") || rc=$?
  else out=$(rex 'do' "$1" --args - <<<"$2" 2>"$errf") || rc=$?; fi
  err=$(<"$errf"); rm -f "$errf"
  if jq -e 'has("result")' <<<"$out" >/dev/null 2>&1; then
    case $1 in
      pane_read|agent_read) jq -r '.result.text // ""' <<<"$out";;
      *) jq -c '.result |= with_entries(if (.key | IN("workspaces", "tabs", "panes", "agents")) and .value == {} then .value = [] else . end)' <<<"$out";;
    esac
    return 0
  fi
  code=$(jq -r '.error.code // ""' <<<"$out" 2>/dev/null) || code=''
  if [[ -n $code ]]; then printf '%s\n' "$out" >&2; printf '%s\n' "$code"; return 1; fi
  case $err in
    *'no action named'*|*'reading script'*) rex_fail rex_config_missing "$err";;
    *) rex_fail rex_error "${err:-rex do $1: exit $rc: $out}";;
  esac; }
rex_json()       { # herdr_json's contract for the same "$@". The action is "${1}_${2//-/_}"; this function only builds its arguments from the verb line (§5).
                 #   Without an action: pane current (printed from CALLER_*), pane send-keys and agent send-keys (rex send-key), tab move <tab> <index>
                 #   (rex window move; no Herdr verb: crew's tab_order calls it), the Enter after agent_prompt.
                 #   An unlisted verb → rex_fail rex_unknown_command
  local action="${1:-}_${2:-}" workspace=${WORKSPACE:-$CALLER_WORKSPACE} j pane w prev='' seen=no
  local -a states=() args=() keys=()
  action=${action//-/_}
  case $action in
    workspace_list|agent_list) j='{}';;
    workspace_get|workspace_close) j=$(jq -cn --arg workspace "$3" '{$workspace}');;
    workspace_rename) j=$(jq -cn --arg workspace "$3" --arg label "$4" '{$workspace, $label}');;
    workspace_report_metadata)   # herdr workspace report-metadata <workspace> --source S [--seq N] [--token k=v]… [--clear-token k]… [--ttl-ms N]
      # → {workspace, source, seq: "<N as a string>", tokens: {k: v}, clear_tokens: [k], ttl_ms}; a token value may hold "="; the words go to jq on stdin,
      #   NUL-separated (jq would read a "--source" among --args as its own option)
      j=$(printf '%s\0' "${@:4}" | jq -Rsc --arg workspace "$3" '
        split("\u0000")[:-1] as $words
        | reduce range(0; $words | length; 2) as $i ({$workspace, tokens: {}, clear_tokens: []};
            $words[$i] as $flag | $words[$i + 1] as $value
            | if $flag == "--token" then .tokens[$value | sub("=.*"; "")] = ($value | sub("^[^=]*="; ""))
              elif $flag == "--clear-token" then .clear_tokens += [$value]
              elif $flag == "--source" then .source = $value
              elif $flag == "--seq" then .seq = $value            # a string: Date.now() * 1000, compared as a decimal string by the module
              elif $flag == "--ttl-ms" then .ttl_ms = ($value | tonumber) else . end)');;
    workspace_create) j=$(jq -cn --arg cwd "$(rex_arg --cwd "$@")" --arg label "$(rex_arg --label "$@")" '{$cwd, $label}');;
    tab_create)       j=$(jq -cn --arg workspace "$(rex_arg --workspace "$@")" --arg cwd "$(rex_arg --cwd "$@")" --arg label "$(rex_arg --label "$@")" \
                        '{$workspace, $cwd, $label}');;
    tab_get|tab_close) j=$(jq -cn --arg tab "$3" '{$tab}');;
    tab_list|pane_list) j=$(jq -cn --arg workspace "$(rex_arg --workspace "$@")" '{$workspace}');;
    tab_rename)       j=$(jq -cn --arg tab "$3" --arg label "$4" '{$tab, $label}');;
    pane_get|pane_close) j=$(jq -cn --arg pane "$3" '{$pane}');;
    pane_rename)      j=$(jq -cn --arg pane "$3" --arg label "$4" '{$pane, $label}');;
    pane_layout|pane_process_info) j=$(jq -cn --arg pane "$(rex_arg --pane "$@")" '{$pane}');;
    pane_split)       j=$(jq -cn --arg pane "$(rex_arg --pane "$@")" --arg direction "$(rex_arg --direction "$@")" --arg ratio "$(rex_arg --ratio "$@")" \
                        --arg cwd "$(rex_arg --cwd "$@")" '{$pane, $direction, $cwd} + if $ratio == "" then {} else {ratio: ($ratio | tonumber)} end');;
    pane_run)         j=$(jq -cn --arg pane "$3" --arg command "$(rex_env_prefix) $4" '{$pane, $command}');;
    pane_send_text)   j=$(jq -cn --arg pane "$3" --arg text "$4" '{$pane, $text}');;
    pane_read)        j=$(jq -cn --arg pane "$3" --arg source "$(rex_arg --source "$@")" --arg lines "$(rex_arg --lines "$@")" \
                        '{$pane, $source} + if $lines == "" then {} else {lines: ($lines | tonumber)} end');;
    agent_get)        j=$(jq -cn --arg target "$3" --arg workspace "$workspace" '{$target, $workspace}');;
    agent_read)       j=$(jq -cn --arg target "$3" --arg workspace "$workspace" --arg lines "$(rex_arg --lines "$@")" \
                        '{$target, $workspace} + if $lines == "" then {} else {lines: ($lines | tonumber)} end');;
    agent_wait)
      for w; do [[ $prev != --until ]] || states+=("$w"); prev=$w; done
      ((${#states[@]})) || states=(idle "done" blocked)   # Herdr: without --until, matches idle, done, or blocked
      j=$(jq -cn --arg target "$3" --arg workspace "$workspace" --arg timeout "$(rex_arg --timeout "$@")" \
        '{$target, $workspace, states: $ARGS.positional} + if $timeout == "" then {} else {timeout: ($timeout | tonumber)} end' --args "${states[@]}");;
    agent_start)
      [[ $(rex_arg --kind "$@") == omp ]] || { rex_fail rex_error "agent start --kind $(rex_arg --kind "$@"): only omp on Rex"; return; }
      for w in "${@:4}"; do if [[ $seen == yes ]]; then args+=("$w"); elif [[ $w == -- ]]; then seen=yes; fi; done
      j=$(jq -cn --arg name "$3" --arg pane "$(rex_arg --pane "$@")" --arg timeout "$(rex_arg --timeout "$@")" \
        --arg command "$(rex_env_prefix) $(prog_cmd omp "${args[@]}")" '{$name, $pane, timeout: ($timeout | tonumber), $command}');;
    pane_current)
      [[ -n $CALLER_PANE ]] || { rex_fail pane_not_found "$CALLER_PANE_ENV names no live block"; return; }
      jq -cn --arg pane_id "$CALLER_PANE" --arg tab_id "$CALLER_TAB" --arg workspace_id "$CALLER_WORKSPACE" '{result: {pane: {$pane_id, $tab_id, $workspace_id}}}'
      return;;
    tab_move)
      j=$(rex_cli window move "$3" --index "$4") || { printf '%s\n' "$j"; return 1; }
      echo '{"result":{}}'; return;;
    pane_send_keys|agent_send_keys)
      pane=$3
      if [[ $action == agent_send_keys ]]; then
        j=$(rex_do agent_get "$(jq -cn --arg target "$3" --arg workspace "$workspace" '{$target, $workspace}')") || { printf '%s\n' "$j"; return 1; }
        pane=$(jq -r '.result.agent.pane_id // ""' <<<"$j")
      fi
      for w in "${@:4}"; do case $w in pgup) w=pageup;; pgdn) w=pagedown;; esac; keys+=("$w"); done   # Herdr spellings → Rex key names
      [[ -n $pane ]] || { rex_fail pane_not_found "no pane id for send-key"; return; }   # rex without a target would pick the focused block
      j=$(rex_cli send-key -b "$pane" "${keys[@]}") || { printf '%s\n' "$j"; return 1; }
      echo '{"result":{}}'; return;;
    agent_prompt)   # the action refuses a blocked agent and pastes; Enter stays a send-key: only the CLI encodes a key for the terminal's mode
      j=$(rex_do agent_prompt "$(jq -cn --arg target "$3" --arg workspace "$workspace" --arg text "$4" '{$target, $workspace, $text}')") ||
        { printf '%s\n' "$j"; return 1; }
      sleep "$CREWIT_REX_PASTE_WAIT_S"
      pane=$(jq -r '.result.pane_id // ""' <<<"$j")
      [[ -n $pane ]] || { rex_fail pane_not_found "no pane id for send-key"; return; }   # rex without a target would pick the focused block
      j=$(rex_cli send-key -b "$pane" enter) || { printf '%s\n' "$j"; return 1; }
      echo '{"result":{}}'; return;;
    *) rex_fail rex_unknown_command "$*"; return;;
  esac
  rex_do "$action" "$j"; }
rex_request()    { # stdin ONE request line {id, method, params} (workspace.move | workspace.move_block) → rex_do "${method//./_}" "$params" →
                 #   stdout {"id":<its id>,"result":{}} | {"id":<its id>,"error":{"code":…}}; always returns 0 (chef reads the code from the reply)
  local req id method params j
  IFS= read -r req || true
  id=$(jq -c '.id // null' <<<"$req" 2>/dev/null) || id=''
  method=$(jq -r '.method // ""' <<<"$req" 2>/dev/null) || method=''
  params=$(jq -c '.params // {}' <<<"$req" 2>/dev/null) || params='{}'
  if j=$(rex_do "${method//./_}" "$params" 2>/dev/null); then jq -cn --argjson id "${id:-null}" '{$id, result: {}}'
  else jq -cn --argjson id "${id:-null}" --arg code "$j" '{$id, error: {$code}}'; fi
  return 0; }
rex_pane_id_ok() { [[ ${1:-} =~ ^block:[0-9a-f-]{36}$ ]]; }    # a split result failing this is a failed split
rex_tab_id_ok()  { [[ ${1:-} =~ ^window:[0-9a-f-]{36}$ ]]; }
