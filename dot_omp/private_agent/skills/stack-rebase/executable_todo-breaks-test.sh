#!/usr/bin/env bash
# Regression check for todo-breaks.sh on fixed text fixtures. Runs no Git.
# shellcheck disable=SC2015  # `ok` never fails, so `A && ok || bad` is if-then-else here
# Usage: bash todo-breaks-test.sh   (exit 0 = all pass)
set -u
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
helper="$here/todo-breaks.sh"
[[ -x $helper ]] || { echo "RED: helper missing or not executable: $helper"; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

# Replay SHAs (full, 40 hex).
c3=3c4d5e6000000000000000000000000000000003
c1=1a2b3c4000000000000000000000000000000001
c2=2b3c4d5000000000000000000000000000000002
m1=4d5e6f7000000000000000000000000000000004
c5=5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1c2d3e4f
m2=6f7a8b9000000000000000000000000000000006
replay="$c3
$c1
$c2
$m1
$c5
$m2
"

# Source-shaped editor input: shortened IDs, help comments, blank lines,
# empty subject with trailing space, '# empty', UTF-8 label, uninteresting hex
# label, a full-SHA operand with trailing whitespace.
trail=$'   \t\r'
todo="label onto

# Branch: f-nf
reset onto
pick 3c4d5e6 # side work # empty
label fünf

reset onto
pick 1a2b3c4 # add feature
pick 2b3c4d5 # 
merge -C 4d5e6f7 fünf # Merge branch 'fünf'
reset 9f8e7d6 # base subject
pick $c5 # trailing ws line$trail
merge -C 6f7a8b9 9f8e7d6 # Merge trunk into layer

# Rebase 0123abc..5e6f7a8 onto 0123abc (9 commands)
#
# Commands:
# p, pick <commit> = use commit
"

expected="label onto
reset onto
pick $c3 # side work # empty
label fünf
reset onto
pick $c1 # add feature
pick $c2 #
merge -C $m1 fünf # Merge branch 'fünf'
break
reset 9f8e7d6 # base subject
pick $c5 # trailing ws line
merge -C $m2 9f8e7d6 # Merge trunk into layer
break
break
"

# canon(git-rebase-todo.backup): Git's full-ID pre-edit todo (trailing space kept
# on the empty-subject line) after comment/trailing-whitespace/blank removal.
backup_canon="label onto
reset onto
pick $c3 # side work # empty
label fünf
reset onto
pick $c1 # add feature
pick $c2 #
merge -C $m1 fünf # Merge branch 'fünf'
reset 9f8e7d6 # base subject
pick $c5 # trailing ws line
merge -C $m2 9f8e7d6 # Merge trunk into layer
"

run() { # $1 case dir, $2 todo text, $3 replay text, [$4 fixup text, default empty]
  mkdir -p "$1"
  printf '%s' "$2" > "$1/todo"
  printf '%s' "$3" > "$1/replay"
  printf '%s' "${4-}" > "$1/fixup"
  STACK_REBASE_REPLAY="$1/replay" STACK_REBASE_EXPECTED_TODO="$1/expected-todo" STACK_REBASE_FIXUP="$1/fixup" \
    "$helper" "$1/todo" 2> "$1/stderr"
}

# G1/G4: accept, bind, expand, instrument, canonical expected program.
d="$tmp/accept"
if run "$d" "$todo" "$replay"; then
  [[ $(< "$d/todo") == "${expected%$'\n'}" ]] && ok "G1 todo rewritten" || { bad "G1 todo rewritten"; diff <(printf '%s' "$expected") "$d/todo"; }
  [[ $(< "$d/expected-todo") == "${expected%$'\n'}" ]] && ok "G1 expected-todo canonical" || bad "G1 expected-todo canonical"
  [[ $(grep -cv '^break$' "$d/expected-todo") == 11 && $(grep -v '^break$' "$d/expected-todo") == "${backup_canon%$'\n'}" ]] \
    && ok "G4 expected-todo minus breaks == canon(backup)" || bad "G4 expected-todo minus breaks == canon(backup)"
else
  bad "G1 accept (exit $?): $(< "$d/stderr")"
fi

# Rejections: exit 2, the exact reason and offending text on stderr, todo byte-identical,
# no expected-todo.
n=0
reject() { # $1 label, $2 todo text, $3 stderr must contain (reason + text), [$4 replay text], [$5 fixup text]
  n=$((n + 1)); local d="$tmp/reject-$n" rc
  run "$d" "$2" "${4-$replay}" "${5-}"; rc=$?
  if [[ $rc == 2 && $(< "$d/todo") == "${2%$'\n'}" && ! -e $d/expected-todo && $(< "$d/stderr") == *"$3"* ]]; then
    ok "$1"
  else
    bad "$1 (exit $rc, stderr: $(< "$d/stderr"))"
  fi
}
base_tail="pick 1a2b3c4 # add feature
pick 2b3c4d5 # x
merge -C 4d5e6f7 fünf # m
pick $c5 # y
merge -C 6f7a8b9 fünf # z
"
head_ok="label onto
reset onto
pick 3c4d5e6 # s
label fünf
reset onto
"
# sanity: the base used by rejection cases is itself accepted
d="$tmp/base"; run "$d" "$head_ok$base_tail" "$replay" && ok "base fixture accepted" || bad "base fixture accepted: $(< "$d/stderr")"

for line in "exec echo harmless" "edit 1a2b3c4 # e" "fixup 1a2b3c4 # f" "squash 1a2b3c4 # s" "drop 1a2b3c4 # d" \
            "update-ref refs/heads/x" "p 1a2b3c4 # a" "m -C 4d5e6f7 fünf # a" "x true" "break" "noop" \
            "merge -c 4d5e6f7 fünf # c" "merge -C 4d5e6f7 fünf onto # two labels" "pick 1a2b3c4 ; rm -rf /" \
            "pick 1a2b3c4 \$(touch pwned)" "  pick 1a2b3c4 # indented" "pick 1A2B3C4 # upper" "pick 1a2 # short"; do
  reject "G2 reject: $line" "$head_ok$line
$base_tail" "rejected line 6: $line"
done

reject "G3 unbound operand" "$head_ok${base_tail}pick deadbee # nope
" "unbound operand at line 11: pick deadbee # nope"
reject "G3 duplicate operand" "$head_ok${base_tail}pick 1a2b3c4 # again
" "operand used twice at line 11: pick 1a2b3c4 # again"
c9=9a8b7c6000000000000000000000000000000009
reject "G3 replay SHA never referenced" "$head_ok$base_tail" "replay commit not referenced: $c9" "$replay$c9
"
reject "G3 replay SHA unreferenced (missing pick)" "label onto
reset onto
label fünf
reset onto
$base_tail" "replay commit not referenced: $c3"
amb1=abcd000000000000000000000000000000000001; amb2=abcd000000000000000000000000000000000002
reject "G3 ambiguous operand" "label onto
pick abcd # a
pick ${amb2} # b
" "ambiguous operand at line 2: pick abcd # a" "$amb1
$amb2
"
reject "G3 first command 'reset onto' before 'label onto'" "reset onto
label onto
pick 3c4d5e6 # s
label fünf
$base_tail" "first command is not 'label onto' at line 1: reset onto"
reject "G3 first command 'pick', 'label onto' later" "pick 3c4d5e6 # s
label onto
reset onto
label fünf
reset onto
$base_tail" "first command is not 'label onto' at line 1: pick 3c4d5e6 # s"
reject "empty program (comments and blanks only)" "# Rebase 0123abc..5e6f7a8 onto 0123abc

#
" "todo has no commands"
reject "order: reset to undefined label" "label onto
reset nowhere
pick 3c4d5e6 # s
label fünf
reset onto
$base_tail" "undefined label at line 2: reset nowhere"
reject "order: merge before its label" "label onto
merge -C 4d5e6f7 fünf # m
reset onto
pick 3c4d5e6 # s
label fünf
reset onto
pick 1a2b3c4 # add feature
pick 2b3c4d5 # x
pick $c5 # y
merge -C 6f7a8b9 9f8e7d6 # z
" "undefined label at line 2: merge -C 4d5e6f7 fünf # m"
reject "order: label redefined" "$head_ok${base_tail}label fünf
" "label redefined at line 11: label fünf"
reject "order: undefined hex label naming a replay commit" "$head_ok${base_tail/merge -C 6f7a8b9 fünf/merge -C 6f7a8b9 1a2b3c4}" \
  "undefined label at line 10: merge -C 6f7a8b9 1a2b3c4 # z"
reject "replay line not a full SHA" "$head_ok$base_tail" "replay line is not a full SHA: not-a-sha" "${replay}not-a-sha
"
reject "replay file duplicate SHA" "$head_ok$base_tail" "replay SHA listed twice: $c1" "$replay$c1
"

# G-S1/G-S2: squash fold of a linear layer through the pinned fixup file (Git's linear --rebase-merges output:
# `label onto`, optionally `reset onto`, then one pick per commit).
r1=a1a1a1a000000000000000000000000000000001; r2=b2b2b2b000000000000000000000000000000002
r3=c3c3c3c000000000000000000000000000000003; r4=d4d4d4d000000000000000000000000000000004
squash_replay="$r1
$r2
$r3
"
fixup="$r2
$r3
"
picks="pick a1a1a1a # first
pick b2b2b2b # second
pick c3c3c3c # third$trail
"
for reset in "reset onto
" ""; do
  d="$tmp/fold${reset:+-reset}"
  fold_expected="label onto
${reset}pick $r1 # first
fixup $r2 # second
fixup $r3 # third
break"
  if run "$d" "label onto

$reset$picks# Rebase a..c onto x
" "$squash_replay" "$fixup"; then
    [[ $(< "$d/todo") == "$fold_expected" && $(< "$d/expected-todo") == "$fold_expected" ]] \
      && ok "G-S1 fold emitted (lead '${reset%$'\n'}')" || { bad "G-S1 fold emitted"; diff <(printf '%s\n' "$fold_expected") "$d/expected-todo"; }
    as_backup=$(grep -v '^break$' "$d/expected-todo" | while IFS= read -r l; do printf '%s\n' "${l/#fixup /pick }"; done)
    [[ $as_backup == "label onto
${reset}pick $r1 # first
pick $r2 # second
pick $r3 # third" ]] && ok "G-S1 expected-todo minus breaks, fixup read as pick == canon(backup)" || bad "G-S1 fixup->pick consistency"
  else
    bad "G-S1 fold accept (exit $?): $(< "$d/stderr")"
  fi
done
d="$tmp/fold-preserve"
run "$d" "label onto
reset onto
$picks" "$squash_replay" "" && [[ $(< "$d/expected-todo") == "label onto
reset onto
pick $r1 # first
pick $r2 # second
pick $r3 # third
break" ]] && ok "G-S1 empty fixup file = preserve, picks unchanged" || bad "G-S1 preserve: $(< "$d/stderr")"
fold_todo="label onto
reset onto
$picks"
reject "G-S2 fixup list missing a commit" "$fold_todo" "fixup list is not the replay tail" "$squash_replay" "$r2
"
reject "G-S2 fixup list with an extra commit" "$fold_todo" "fixup list is not the replay tail" "$squash_replay" "$fixup$r4
"
reject "G-S2 fixup list reordered" "$fold_todo" "fixup list is not the replay tail" "$squash_replay" "$r3
$r2
"
reject "G-S2 fixup list names the first replay commit" "$fold_todo" "fixup list is not the replay tail" "$squash_replay" "$r1
$fixup"
reject "G-S2 fixup list duplicate" "$fold_todo" "fixup list is not the replay tail" "$squash_replay" "$r2
$r2
"
reject "G-S2 fixup line not a full SHA" "$fold_todo" "fixup line is not a full SHA: b2b2b2b" "$squash_replay" "b2b2b2b
$r3
"
reject "G-S2 fold: picks out of replay order" "label onto
pick b2b2b2b # second
pick a1a1a1a # first
pick c3c3c3c # third
" "fold broken at line 2: pick b2b2b2b # second" "$squash_replay" "$fixup"
reject "G-S2 fold: label inside the program" "label onto
pick a1a1a1a # first
label x
pick b2b2b2b # second
pick c3c3c3c # third
" "fold broken at line 3: label x" "$squash_replay" "$fixup"
reject "G-S2 fold: reset after a pick" "label onto
pick a1a1a1a # first
reset onto
pick b2b2b2b # second
pick c3c3c3c # third
" "fold broken at line 3: reset onto" "$squash_replay" "$fixup"
reject "G-S2 fold: reset to another label" "label onto
reset 9f8e7d6 # base
$picks" "fold broken at line 2: reset 9f8e7d6 # base" "$squash_replay" "$fixup"
reject "G-S2 fold: merge-containing program" "$head_ok$base_tail" "fold broken at line 4: label fünf" "$replay" \
  "$c1
$c2
$m1
$c5
$m2
"
reject "G-S2 fold: fixup line in the editor input" "label onto
pick a1a1a1a # first
fixup b2b2b2b # second
pick c3c3c3c # third
" "rejected line 3: fixup b2b2b2b # second" "$squash_replay" "$fixup"

# Existing expected-todo is never overwritten; todo untouched.
d="$tmp/exists"; mkdir -p "$d"; printf 'keep\n' > "$d/expected-todo"
run "$d" "$head_ok$base_tail" "$replay"; rc=$?
[[ $rc == 2 && $(< "$d/expected-todo") == keep && $(< "$d/todo") == "${head_ok}${base_tail%$'\n'}" ]] \
  && ok "existing expected-todo preserved" || bad "existing expected-todo preserved (exit $rc)"

# An existing expected-todo of any kind is refused before anything is written; the object
# stays as it was. The FIFO is held open read-write so a wrong write cannot block the test.
d="$tmp/fifo"; mkdir -p "$d"; mkfifo "$d/expected-todo"; exec 3<> "$d/expected-todo"
run "$d" "$head_ok$base_tail" "$replay"; rc=$?; exec 3<&-
[[ $rc == 2 && -p $d/expected-todo && $(< "$d/todo") == "${head_ok}${base_tail%$'\n'}" ]] \
  && ok "existing FIFO expected-todo refused" || bad "existing FIFO expected-todo refused (exit $rc)"
d="$tmp/devnull"; mkdir -p "$d"; ln -s /dev/null "$d/expected-todo"
run "$d" "$head_ok$base_tail" "$replay"; rc=$?
[[ $rc == 2 && -L $d/expected-todo && $(< "$d/todo") == "${head_ok}${base_tail%$'\n'}" ]] \
  && ok "existing symlink-to-device expected-todo refused" || bad "existing symlink-to-device expected-todo refused (exit $rc)"
d="$tmp/dangling"; mkdir -p "$d"; ln -s "$d/nowhere" "$d/expected-todo"
run "$d" "$head_ok$base_tail" "$replay"; rc=$?
[[ $rc == 2 && -L $d/expected-todo && ! -e $d/nowhere && $(< "$d/todo") == "${head_ok}${base_tail%$'\n'}" ]] \
  && ok "existing dangling-symlink expected-todo refused" || bad "existing dangling-symlink expected-todo refused (exit $rc)"
d="$tmp/dir"; mkdir -p "$d/expected-todo"
run "$d" "$head_ok$base_tail" "$replay"; rc=$?
[[ $rc == 2 && -d $d/expected-todo && $(< "$d/todo") == "${head_ok}${base_tail%$'\n'}" ]] \
  && ok "existing directory expected-todo refused" || bad "existing directory expected-todo refused (exit $rc)"

# Missing inputs.
d="$tmp/noenv"; mkdir -p "$d"; printf '%s' "$head_ok$base_tail" > "$d/todo"
env -u STACK_REBASE_REPLAY -u STACK_REBASE_EXPECTED_TODO -u STACK_REBASE_FIXUP "$helper" "$d/todo" 2> /dev/null; rc=$?
[[ $rc == 2 && $(< "$d/todo") == "${head_ok}${base_tail%$'\n'}" ]] && ok "missing environment rejected" || bad "missing environment rejected (exit $rc)"
d="$tmp/nofixupenv"; mkdir -p "$d"; printf '%s' "$head_ok$base_tail" > "$d/todo"; printf '%s' "$replay" > "$d/replay"
env -u STACK_REBASE_FIXUP STACK_REBASE_REPLAY="$d/replay" STACK_REBASE_EXPECTED_TODO="$d/expected-todo" "$helper" "$d/todo" 2> "$d/stderr"; rc=$?
[[ $rc == 2 && ! -e $d/expected-todo && $(< "$d/stderr") == *usage* ]] && ok "missing STACK_REBASE_FIXUP rejected" || bad "missing STACK_REBASE_FIXUP (exit $rc)"
STACK_REBASE_FIXUP="$d/nowhere" STACK_REBASE_REPLAY="$d/replay" STACK_REBASE_EXPECTED_TODO="$d/expected-todo" "$helper" "$d/todo" 2> "$d/stderr"; rc=$?
[[ $rc == 2 && ! -e $d/expected-todo && $(< "$d/stderr") == *"fixup not readable: $d/nowhere"* ]] && ok "unreadable fixup file rejected" || bad "unreadable fixup file (exit $rc)"

# Hostile Bash startup environment, launched the way Git launches it (direct exec through the
# shebang): no startup file, imported function or exported option may take effect. A failure
# only creates a marker inside this test's temporary directory.
d="$tmp/hostile"; mkdir -p "$d"
printf ': > "%s/pwned-bashenv"\n' "$d" > "$d/startup"
printf '%s' "$head_ok$base_tail" > "$d/todo"; printf '%s' "$replay" > "$d/replay"; : > "$d/fixup"
env BASH_ENV="$d/startup" ENV="$d/startup" SHELLOPTS=xtrace "BASH_FUNC_printf%%=() {  : > \"$d/pwned-func\"; }" \
  STACK_REBASE_REPLAY="$d/replay" STACK_REBASE_EXPECTED_TODO="$d/expected-todo" STACK_REBASE_FIXUP="$d/fixup" "$helper" "$d/todo" 2> "$d/stderr"; rc=$?
[[ $rc == 0 && ! -e $d/pwned-bashenv && ! -e $d/pwned-func && ! -s $d/stderr && -f $d/expected-todo ]] \
  && ok "hostile BASH_ENV/ENV/SHELLOPTS/BASH_FUNC_ ignored on direct exec" \
  || bad "hostile startup environment (exit $rc, markers: $(cd "$d" && echo pwned-*), stderr: $(< "$d/stderr"))"

# A launch that bypasses the shebang's -p (e.g. `bash todo-breaks.sh`) is refused; run with a
# clean environment so no startup code is involved.
d="$tmp/nop"; mkdir -p "$d"; printf '%s' "$head_ok$base_tail" > "$d/todo"; printf '%s' "$replay" > "$d/replay"; : > "$d/fixup"
env -i PATH="$PATH" STACK_REBASE_REPLAY="$d/replay" STACK_REBASE_EXPECTED_TODO="$d/expected-todo" STACK_REBASE_FIXUP="$d/fixup" \
  bash "$helper" "$d/todo" 2> "$d/stderr"; rc=$?
[[ $rc == 2 && ! -e $d/expected-todo && $(< "$d/todo") == "${head_ok}${base_tail%$'\n'}" && $(< "$d/stderr") == *"#!/bin/bash -p"* ]] \
  && ok "launch without -p refused" || bad "launch without -p refused (exit $rc, stderr: $(< "$d/stderr"))"

[[ $fail == 0 ]] && echo "PASS" || echo "FAILED"
exit "$fail"
