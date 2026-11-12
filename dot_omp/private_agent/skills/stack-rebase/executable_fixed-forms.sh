#!/bin/bash -p
# Fixed forms of skill://stack-rebase §3: the (a2) `env` result and hook-list read, (g) (i) (j) (k) (k2) (k3) (l).
# Owns the four noninteractive defaults, the todo-breaks.sh sequence editor for (g), LC_ALL=C for the
# hook-list read and <CFG>; Main supplies operands only. Refuses (exit 2, nothing run) a launch without -p,
# a non-absolute or not shell-safe $0, an unknown form, wrong arity, an operand outside its §3 pattern, or an
# environment env_result refuses. Nothing is ever unset. `exec` is used only for the final external git.
# Supported launch: direct exec of this absolute path, so the fixed interpreter runs privileged (-p): no
# BASH_ENV/ENV startup file, no imported functions, SHELLOPTS/BASHOPTS ignored (as todo-breaks.sh).
LC_ALL=C

die() { printf 'fixed-forms.sh: %s\n' "$1" >&2; exit 2; }

# the eleven keys of SKILL.md §3 <CFG>, byte for byte, in that order
CFG=(-c rerere.enabled=false -c rerere.autoupdate=false -c rebase.autoStash=false -c rebase.autoSquash=false
  -c rebase.updateRefs=false -c rebase.abbreviateCommands=false -c rebase.instructionFormat=%s
  -c rebase.rescheduleFailedExec=false -c core.commentChar=# -c maintenance.auto=false -c submodule.recurse=false)
# the §4.1 fixed event list, byte for byte
EVENTS='pre-rebase post-rewrite post-checkout post-commit prepare-commit-msg pre-commit commit-msg pre-merge-commit post-merge post-index-change reference-transaction pre-auto-gc fsmonitor-watchman'

# BEGIN env_result
env_result() { # stdin: `/usr/bin/env -0`, whole NUL-terminated records → the canonical effective environment
  # (the four fixed defaults in this order, whatever was inherited; exit 0), or, after reading everything, one line per
  # refused record: its name via printf %q (never its value), or `malformed` for a record without `=`, a last record
  # without its NUL or empty input (exit 1). Refused: any GIT_*, BASH_ENV, ENV, SHELLOPTS, BASHOPTS or BASH_FUNC_*
  # record other than exactly GIT_EDITOR=true, GIT_PAGER=cat, GIT_SEQUENCE_EDITOR=true, GIT_TERMINAL_PROMPT=0.
  local entry name records=0 refused=()
  while IFS= read -r -d '' entry; do
    records=$((records + 1))
    case $entry in *=*) ;; *) refused+=(malformed); continue ;; esac
    name=${entry%%=*}
    case $name in GIT_* | BASH_ENV | ENV | SHELLOPTS | BASHOPTS | BASH_FUNC_*) ;; *) continue ;; esac
    case $entry in
      GIT_EDITOR=true | GIT_PAGER=cat | GIT_SEQUENCE_EDITOR=true | GIT_TERMINAL_PROMPT=0) ;;
      *) refused+=("$(printf '%q' "$name")") ;;
    esac
  done
  if [[ -n $entry ]] || ((records == 0)); then refused+=(malformed); fi
  if ((${#refused[@]})); then printf '%s\n' "${refused[@]}"; return 1; fi
  printf '%s\n' GIT_EDITOR=true GIT_PAGER=cat GIT_SEQUENCE_EDITOR=true GIT_TERMINAL_PROMPT=0
}
# END env_result

env_check() { # synchronous and status-checked: the producer's failure fails the check (pipefail)
  found=$(set -o pipefail; /usr/bin/env -0 | env_result)
}

[[ $- == *p* ]] || die 'unsupported launch: run by direct exec so its #!/bin/bash -p applies'
[[ $0 =~ ^/[A-Za-z0-9._/+-]+$ ]] || die "path not shell-safe: $0"
sha='^[0-9a-f]{40}([0-9a-f]{24})?$'

case ${1-} in
  env)
    (($# == 1)) || die 'usage: fixed-forms.sh env'
    env_check; rc=$?
    printf '%s\n' "$found"
    exit "$rc" ;;
  a2)
    (($# == 2)) || die 'usage: fixed-forms.sh a2 <event>'
    event=$2
    [[ $event =~ ^[a-z-]+$ && " $EVENTS " == *" $event "* ]] || die "unknown hook event: $event"
    env_check || die "environment refused: ${found//$'\n'/ }"
    export GIT_EDITOR=true GIT_PAGER=cat GIT_TERMINAL_PROMPT=0 GIT_SEQUENCE_EDITOR=true LC_ALL=C
    exec git hook list -z --show-scope "$event" ;;
  g)
    (($# == 5)) || die 'usage: fixed-forms.sh g <S> <onto> <upstream> <b>'
    S=$2 onto=$3 upstream=$4 b=$5
    [[ $S =~ ^/[A-Za-z0-9._/+-]+$ ]] || die 'unexpected <S> form'
    [[ $onto =~ $sha && $upstream =~ $sha ]] || die 'unexpected <onto>/<upstream> form'
    [[ $b =~ ^[A-Za-z0-9._/-]+$ && $b != -* ]] || die 'unexpected <b> form'
    E=${0%/*}/todo-breaks.sh
    [[ -f $E && -x $E ]] || die "sequence editor missing: $E"
    env_check || die "environment refused: ${found//$'\n'/ }"
    export GIT_EDITOR=true GIT_PAGER=cat GIT_TERMINAL_PROMPT=0 GIT_SEQUENCE_EDITOR="$E" \
      STACK_REBASE_REPLAY="$S/layer-$b/replay" STACK_REBASE_EXPECTED_TODO="$S/layer-$b/expected-todo" \
      STACK_REBASE_FIXUP="$S/layer-$b/fixup"
    exec git "${CFG[@]}" rebase -i -s ort --empty=stop --reapply-cherry-picks --rebase-merges=no-rebase-cousins \
      --onto "$onto" "$upstream" "$b" ;;
  i | j | l | k)
    (($# == 1)) || die "usage: fixed-forms.sh $1"
    env_check || die "environment refused: ${found//$'\n'/ }"
    export GIT_EDITOR=true GIT_PAGER=cat GIT_TERMINAL_PROMPT=0 GIT_SEQUENCE_EDITOR=true
    case $1 in
      i) exec git "${CFG[@]}" rebase --continue ;;
      j) exec git "${CFG[@]}" rebase --skip ;;
      l) exec git "${CFG[@]}" rebase --abort ;;
      k) exec git "${CFG[@]}" commit --amend --no-edit ;;
    esac ;;
  k2)
    (($# == 2)) || die 'usage: fixed-forms.sh k2 <M>'
    M=$2
    [[ $M =~ $sha ]] || die 'unexpected <M> form'
    env_check || die "environment refused: ${found//$'\n'/ }"
    export GIT_EDITOR=true GIT_PAGER=cat GIT_TERMINAL_PROMPT=0 GIT_SEQUENCE_EDITOR=true
    exec git "${CFG[@]}" commit --cleanup=verbatim --allow-empty-message -C "$M" ;;
  k3)
    (($# == 3)) || die 'usage: fixed-forms.sh k3 <S> <b>'
    S=$2 b=$3
    [[ $S =~ ^/[A-Za-z0-9._/+-]+$ ]] || die 'unexpected <S> form'
    [[ $b =~ ^[A-Za-z0-9._/-]+$ && $b != -* ]] || die 'unexpected <b> form'
    env_check || die "environment refused: ${found//$'\n'/ }"
    export GIT_EDITOR=true GIT_PAGER=cat GIT_TERMINAL_PROMPT=0 GIT_SEQUENCE_EDITOR=true
    exec git "${CFG[@]}" commit --amend --cleanup=verbatim --allow-empty-message -F "$S/layer-$b/squash-message" ;;
  *) die 'usage: fixed-forms.sh env | a2 <event> | g <S> <onto> <upstream> <b> | i | j | k | k2 <M> | k3 <S> <b> | l' ;;
esac
