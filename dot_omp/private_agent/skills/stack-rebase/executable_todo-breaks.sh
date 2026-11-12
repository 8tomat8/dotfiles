#!/bin/bash -p
# Fixed sequence editor of skill://stack-rebase (§ todo-breaks.sh). Bash builtins only;
# runs no other program. Argument: the todo path Git passes. Inputs:
#   STACK_REBASE_REPLAY         one full SHA of the layer's replay list per line
#   STACK_REBASE_EXPECTED_TODO  output path; nothing may exist there yet
#   STACK_REBASE_FIXUP          replay SHAs after the first, one per line; empty = no fold
# Accepts only Git's --rebase-merges editor input (`label onto` first; pick/label/reset/
# `merge -C`; `# subject` comments), binds every <id> to exactly one replay SHA and every
# replay SHA to exactly one pick/merge, writes full SHAs, adds `break` after each merge and
# at the end, and writes canon(result) to the todo and to the expected-todo. With a non-empty
# fixup list (the replay tail, in order) the program must be `label onto`, optionally `reset onto`,
# then exactly one pick per replay SHA in replay order; the picks after the first become `fixup`.
# Any violation: exit 2, offending line on stderr, nothing written.
# Supported launch: direct exec (as Git runs GIT_SEQUENCE_EDITOR), so the fixed absolute
# interpreter runs privileged (-p): no BASH_ENV/ENV startup file, no imported functions,
# SHELLOPTS/BASHOPTS ignored. Any other launch is refused below; it cannot be made safe here.
LC_ALL=C

die() { printf 'todo-breaks.sh: %s\n' "$1" >&2; exit 2; }

[[ $- == *p* ]] || die 'unsupported launch: run by direct exec so its #!/bin/bash -p applies'
[[ $# == 1 && -n ${STACK_REBASE_REPLAY-} && -n ${STACK_REBASE_EXPECTED_TODO-} && -n ${STACK_REBASE_FIXUP-} ]] ||
  die 'usage: STACK_REBASE_REPLAY=<file> STACK_REBASE_EXPECTED_TODO=<file> STACK_REBASE_FIXUP=<file> todo-breaks.sh <todo>'
todo=$1
[[ -f $todo && -r $todo ]] || die "todo not readable: $todo"
[[ -f $STACK_REBASE_REPLAY && -r $STACK_REBASE_REPLAY ]] || die "replay not readable: $STACK_REBASE_REPLAY"
[[ -f $STACK_REBASE_FIXUP && -r $STACK_REBASE_FIXUP ]] || die "fixup not readable: $STACK_REBASE_FIXUP"

replay=() used=() labels=()
while IFS= read -r sha || [[ -n $sha ]]; do
  [[ $sha =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || die "replay line is not a full SHA: $sha"
  for r in ${replay[@]+"${replay[@]}"}; do [[ $r == "$sha" ]] && die "replay SHA listed twice: $sha"; done
  replay+=("$sha") used+=(0)
done < "$STACK_REBASE_REPLAY"

# fixup: empty, or exactly replay[1..] in order (so never replay[0], each once, nothing else)
fixup=()
while IFS= read -r sha || [[ -n $sha ]]; do
  [[ $sha =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || die "fixup line is not a full SHA: $sha"
  fixup+=("$sha")
done < "$STACK_REBASE_FIXUP"
if ((${#fixup[@]})); then
  ((${#fixup[@]} == ${#replay[@]} - 1)) || die 'fixup list is not the replay tail'
  for i in "${!fixup[@]}"; do [[ ${fixup[i]} == "${replay[i + 1]}" ]] || die 'fixup list is not the replay tail'; done
fi

# bind <id>: sets $full to the one unused replay SHA starting with <id>.
bind() {
  local i hit=-1
  for i in ${replay[@]+"${!replay[@]}"}; do
    if [[ ${replay[i]} == "$1"* ]]; then
      [[ $hit == -1 ]] || die "ambiguous operand at line $n: $line"
      hit=$i
    fi
  done
  [[ $hit != -1 ]] || die "unbound operand at line $n: $line"
  [[ ${used[hit]} == 0 ]] || die "operand used twice at line $n: $line"
  used[hit]=1 full=${replay[hit]}
}

# A reset/merge label must be defined by an earlier `label` line, or be Git's hex label of
# a commit outside the replay list (never a prefix of a replay SHA).
label_known() {
  local l
  for l in ${labels[@]+"${labels[@]}"}; do [[ $l == "$1" ]] && return 0; done
  [[ $1 =~ ^[0-9a-f]{4,64}$ ]] || return 1
  for l in ${replay[@]+"${replay[@]}"}; do [[ $l == "$1"* ]] && return 1; done
  return 0
}

re_pick='^pick ([0-9a-f]{4,64})( #.*)?$'
re_label='^label ([^[:space:]#]+)$'
re_reset='^reset ([^[:space:]#]+)( #.*)?$'
re_merge='^merge -C ([0-9a-f]{4,64}) ([^[:space:]#]+)( #.*)?$'

out='' n=0 first=1 picks=0
while IFS= read -r line || [[ -n $line ]]; do
  n=$((n + 1))
  # canon: drop comment lines, trailing whitespace (Git's isspace: SP HT CR LF), blank lines
  [[ $line == '#'* ]] && continue
  while [[ $line == *[$' \t\r'] ]]; do line=${line%?}; done
  [[ -z $line ]] && continue
  if ((first)); then
    [[ $line == 'label onto' ]] || die "first command is not 'label onto' at line $n: $line"
    first=0
  fi
  if [[ $line =~ $re_pick ]]; then
    id=${BASH_REMATCH[1]} rest=${BASH_REMATCH[2]}
    bind "$id"
    if ((${#fixup[@]})); then
      [[ $full == "${replay[picks]}" ]] || die "fold broken at line $n: $line"
      if ((picks)); then out+="fixup $full$rest"$'\n'; else out+="pick $full$rest"$'\n'; fi
      picks=$((picks + 1))
    else
      out+="pick $full$rest"$'\n'
    fi
  elif [[ $line =~ $re_label ]]; then
    lbl=${BASH_REMATCH[1]}
    ((${#fixup[@]})) && [[ $line != 'label onto' ]] && die "fold broken at line $n: $line"
    for l in ${labels[@]+"${labels[@]}"}; do [[ $l == "$lbl" ]] && die "label redefined at line $n: $line"; done
    labels+=("$lbl")
    out+="$line"$'\n'
  elif [[ $line =~ $re_reset ]]; then
    ((${#fixup[@]})) && [[ $line != 'reset onto' || $picks != 0 ]] && die "fold broken at line $n: $line"
    label_known "${BASH_REMATCH[1]}" || die "undefined label at line $n: $line"
    out+="$line"$'\n'
  elif [[ $line =~ $re_merge ]]; then
    ((${#fixup[@]})) && die "fold broken at line $n: $line"
    id=${BASH_REMATCH[1]} lbl=${BASH_REMATCH[2]} rest=${BASH_REMATCH[3]}
    label_known "$lbl" || die "undefined label at line $n: $line"
    bind "$id"
    out+="merge -C $full $lbl$rest"$'\n'"break"$'\n'
  else
    die "rejected line $n: $line"
  fi
done < "$todo"
((first)) && die 'todo has no commands'
for i in ${replay[@]+"${!replay[@]}"}; do
  [[ ${used[i]} == 1 ]] || die "replay commit not referenced: ${replay[i]}"
done
out+='break'$'\n'

# Expected-todo first and exclusively: any existing object there (file, symlink, dangling
# symlink, FIFO, device, directory) is refused before opening it; noclobber also covers a
# regular file appearing in between. Existing evidence is never overwritten.
[[ -e $STACK_REBASE_EXPECTED_TODO || -L $STACK_REBASE_EXPECTED_TODO ]] &&
  die "expected-todo already exists: $STACK_REBASE_EXPECTED_TODO"
set -o noclobber
printf '%s' "$out" > "$STACK_REBASE_EXPECTED_TODO" || die "cannot create expected-todo: $STACK_REBASE_EXPECTED_TODO"
printf '%s' "$out" >| "$todo" || die "cannot write todo: $todo"
exit 0
