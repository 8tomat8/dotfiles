#!/bin/bash
# Offline regression checks for skill://stack-rebase runtime text. Runs no Git.
# shellcheck disable=SC2015,SC2016,SC2059  # `ok` never fails; literal `$(…)` names; printf-format fixtures
# Executes the installed SKILL.md's fenced `expected_blob` / `message_precondition` / `commit_message` / `stack_of_branch` /
# `remote_url_repository` functions, its candidate filter and its path-binding jq filters on synthetic
# input, fixed-forms.sh's fenced `env_result`, and real launches of fixed-forms.sh paths that end before
# any `exec git` (its `env` form and refusals; PATH holds no git). Usage: bash checks-test.sh   (exit 0 = PASS)
set -u
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
skill="$here/SKILL.md"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }

# --- production fences ------------------------------------------------------------------------
sed -n '/^# BEGIN expected_blob$/,/^# END expected_blob$/p;/^# BEGIN message_precondition$/,/^# END message_precondition$/p
/^# BEGIN commit_message$/,/^# END commit_message$/p
/^# BEGIN stack_of_branch$/,/^# END stack_of_branch$/p;/^# BEGIN remote_url_repository$/,/^# END remote_url_repository$/p' \
  "$skill" > "$tmp/fences.sh"
helper="$here/fixed-forms.sh"
sed -n '/^# BEGIN env_result$/,/^# END env_result$/p' "$helper" >> "$tmp/fences.sh"
# shellcheck source=/dev/null
. "$tmp/fences.sh"
for f in expected_blob message_precondition commit_message stack_of_branch remote_url_repository env_result; do
  declare -F "$f" > /dev/null || { echo "FAIL fence $f not found in $skill or $helper"; exit 1; }
done

# --- env result (fixed-forms.sh env_result) ------------------------------------------------------
er() { # $1 label, $2 expected exit, $3 expected stdout, $4… `env -0` records (each NUL-terminated)
  local got rc; got=$(printf '%s\0' "${@:4}" | env_result) && rc=0 || rc=$?
  [[ $rc == "$2" && $got == "$3" ]] && ok "env_result: $1" || bad "env_result: $1 (exit $rc, got $(printf '%q' "$got"))"
}
H4=$'GIT_EDITOR=true\nGIT_PAGER=cat\nGIT_SEQUENCE_EDITOR=true\nGIT_TERMINAL_PROMPT=0' # canonical, fixed order
er "no GIT_*/startup variable -> canonical" 0 "$H4" PATH=/bin PAGER=cat EDITOR=true TOKEN=s3cret
er "OMP 18.15 four pairs, any order" 0 "$H4" GIT_TERMINAL_PROMPT=0 PATH=/bin GIT_SEQUENCE_EDITOR=true GIT_PAGER=cat GIT_EDITOR=true
er "older OMP three pairs -> same canonical result" 0 "$H4" GIT_EDITOR=true GIT_TERMINAL_PROMPT=0 GIT_PAGER=cat
er "one pair" 0 "$H4" GIT_PAGER=cat
er "a repeated allowed pair" 0 "$H4" GIT_EDITOR=true GIT_EDITOR=true
er "sequence editor command" 1 GIT_SEQUENCE_EDITOR 'GIT_SEQUENCE_EDITOR=touch /tmp/pwn'
er "editor trailing space" 1 GIT_EDITOR 'GIT_EDITOR=true '
er "editor ':'" 1 GIT_EDITOR 'GIT_EDITOR=:'
er "editor newline payload" 1 GIT_EDITOR $'GIT_EDITOR=true\ntouch /tmp/pwn'
er "spoofed line inside another value" 1 GIT_PAGER $'X=a\nGIT_PAGER=cat' GIT_PAGER=less
er "pager empty" 1 GIT_PAGER GIT_PAGER=
er "terminal prompt 1" 1 GIT_TERMINAL_PROMPT GIT_TERMINAL_PROMPT=1
er "allowed pair + other GIT_* -> refused name only" 1 GIT_SSH_COMMAND GIT_EDITOR=true GIT_SSH_COMMAND=true
er "GIT_DIR" 1 GIT_DIR GIT_DIR=/x
er "value never echoed" 1 GIT_ASKPASS GIT_ASKPASS=s3cret
for v in BASH_ENV=/x ENV=/x SHELLOPTS=xtrace BASHOPTS=extglob 'BASH_FUNC_git%%=() {  echo; }'; do
  er "startup variable ${v%%=*}" 1 "${v%%=*}" "$v"
done
er "ENVX/MYENV/lowercase are not refused names" 0 "$H4" ENVX=1 MYENV=1 git_editor=vim
er "name with an embedded newline" 1 "\$'GIT_X\\nGIT_EDITOR'" $'GIT_X\nGIT_EDITOR=true'
er "record without '='" 1 malformed NOEQUALS
got=$(printf 'GIT_EDITOR=true\0GIT_PAGER=cat' | env_result) && rc=0 || rc=$?
[[ $rc == 1 && $got == malformed ]] && ok "env_result: last record without NUL" || bad "env_result: truncated (exit $rc, got $got)"
got=$(env_result < /dev/null) && rc=0 || rc=$?
[[ $rc == 1 && $got == malformed ]] && ok "env_result: empty input" || bad "env_result: empty input (exit $rc, got $got)"
( set -o pipefail; { printf 'GIT_EDITOR=true\0'; exit 3; } | env_result > /dev/null ) && rc=0 || rc=$?
[[ $rc == 3 ]] && ok "env_result: producer failure after a whole record propagates (pipefail)" || bad "env_result: producer failure (exit $rc)"

# --- fixed-forms.sh launches (direct exec through #!/bin/bash -p; PATH has no git, so none can run) ----------
mkdir "$tmp/nogit" "$tmp/fl"
fl() { # $1 label, $2 expected exit, $3 expected stdout ('' = any), $4… environment pairs, then `--`, then <FF> arguments
  local lbl=$1 want=$2 out=$3 pairs=() got rc; shift 3
  while (($#)) && [[ $1 != -- ]]; do pairs+=("$1"); shift; done; shift
  got=$(/usr/bin/env -i PATH="$tmp/nogit" ${pairs[@]+"${pairs[@]}"} "$helper" "$@" 2> "$tmp/fl/stderr") && rc=0 || rc=$?
  if [[ $rc == "$want" && ( -z $out || $got == "$out" ) && ( $want != 2 || $(< "$tmp/fl/stderr") == 'fixed-forms.sh: '* ) ]]
  then ok "fixed-forms.sh: $lbl"; else bad "fixed-forms.sh: $lbl (exit $rc, stdout $(printf '%q' "$got"), stderr $(< "$tmp/fl/stderr"))"; fi
}
SHA=3333333333333333333333333333333333333333
fl "env, clean" 0 "$H4" -- env
fl "env, the four OMP pairs" 0 "$H4" GIT_EDITOR=true GIT_PAGER=cat GIT_TERMINAL_PROMPT=0 GIT_SEQUENCE_EDITOR=true -- env
fl "env, GIT_DIR" 1 GIT_DIR GIT_DIR=/x -- env
d="$tmp/fl/hostile"; mkdir "$d"; printf ': > "%s/pwned-bashenv"\n' "$d" > "$d/startup"
fl "env, hostile startup variables" 1 "" BASH_ENV="$d/startup" ENV="$d/startup" SHELLOPTS=xtrace BASHOPTS=extglob \
  "BASH_FUNC_printf%%=() {  : > \"$d/pwned-func\"; }" -- env
names=$(/usr/bin/env -i PATH="$tmp/nogit" BASH_ENV="$d/startup" ENV="$d/startup" SHELLOPTS=xtrace BASHOPTS=extglob \
  "BASH_FUNC_printf%%=() {  : > \"$d/pwned-func\"; }" "$helper" env 2> /dev/null | LC_ALL=C sort | tr '\n' ' ')
[[ $names == 'BASHOPTS BASH_ENV BASH_FUNC_printf%% ENV SHELLOPTS ' && ! -e $d/pwned-bashenv && ! -e $d/pwned-func ]] \
  && ok "fixed-forms.sh: hostile startup names reported, none executed" || bad "fixed-forms.sh: hostile startup ($names; markers $(cd "$d" && echo pwned-*))"
fl "a2, GIT_DIR refused before Git" 2 "" GIT_DIR=/x -- a2 pre-rebase
[[ $(< "$tmp/fl/stderr") == 'fixed-forms.sh: environment refused: GIT_DIR'* ]] && ok "fixed-forms.sh: a2 refusal names GIT_DIR" || bad "fixed-forms.sh: a2 refusal ($(< "$tmp/fl/stderr"))"
fl "a2, unknown event" 2 "" -- a2 bogus-event
fl "a2, two events in one operand" 2 "" -- a2 'pre-rebase post-rewrite'
fl "i, GIT_EDITOR=vim refused, not overridden" 2 "" GIT_EDITOR=vim -- i
[[ $(< "$tmp/fl/stderr") == *GIT_EDITOR* && $(< "$tmp/fl/stderr") != *vim* ]] && ok "fixed-forms.sh: i refusal names GIT_EDITOR, no value" || bad "fixed-forms.sh: i refusal ($(< "$tmp/fl/stderr"))"
fl "k, BASH_ENV refused" 2 "" BASH_ENV="$d/startup" -- k
[[ ! -e $d/pwned-bashenv ]] && ok "fixed-forms.sh: k ran no startup file" || bad "fixed-forms.sh: k startup marker"
fl "g, branch with a space" 2 "" -- g /abs/S "$SHA" "$SHA" 'a b'
fl "g, branch starting with -" 2 "" -- g /abs/S "$SHA" "$SHA" -x
fl "g, 39-hex onto" 2 "" -- g /abs/S "${SHA:1}" "$SHA" b
fl "g, relative S" 2 "" -- g rel/S "$SHA" "$SHA" b
fl "g, S with a space" 2 "" -- g '/abs/S x' "$SHA" "$SHA" b
fl "g, four operands" 2 "" -- g /abs/S "$SHA" "$SHA"
fl "g, six operands" 2 "" -- g /abs/S "$SHA" "$SHA" b extra
fl "g, GIT_SEQUENCE_EDITOR=vim refused" 2 "" GIT_SEQUENCE_EDITOR=vim -- g /abs/S "$SHA" "$SHA" b
fl "k2 without M" 2 "" -- k2
fl "k2 with two operands" 2 "" -- k2 "$SHA" "$SHA"
fl "k2 with a short M" 2 "" -- k2 1111111
fl "i with an operand" 2 "" -- i --no-verify
fl "env with an operand" 2 "" -- env extra
fl "no form" 2 "" --
fl "unknown form" 2 "" -- exec
fl "k3 without operands" 2 "" -- k3
fl "k3 with one operand" 2 "" -- k3 /abs/S
fl "k3 with three operands" 2 "" -- k3 /abs/S b extra
fl "k3, relative S" 2 "" -- k3 rel/S b
fl "k3, S with a space" 2 "" -- k3 '/abs/S x' b
fl "k3, branch with a space" 2 "" -- k3 /abs/S 'a b'
fl "k3, branch starting with -" 2 "" -- k3 /abs/S --no-verify
fl "k3, GIT_EDITOR=vim refused, not overridden" 2 "" GIT_EDITOR=vim -- k3 /abs/S b
fl "k3, BASH_ENV refused" 2 "" BASH_ENV="$d/startup" -- k3 /abs/S b
fl "k3, valid operands pass every check and reach exec git (none on PATH -> 127)" 127 "" -- k3 /abs/S feat/x
got=$(/usr/bin/env -i PATH="$tmp/nogit" /bin/bash "$helper" env 2> "$tmp/fl/stderr") && rc=0 || rc=$?
[[ $rc == 2 && -z $got && $(< "$tmp/fl/stderr") == *'unsupported launch'* ]] && ok "fixed-forms.sh: launch without -p refused" || bad "fixed-forms.sh: non-p launch (exit $rc, $(< "$tmp/fl/stderr"))"
( cd "$here" && /usr/bin/env -i PATH="$tmp/nogit" ./fixed-forms.sh env > /dev/null 2> "$tmp/fl/stderr" ) && rc=0 || rc=$?
[[ $rc == 2 && $(< "$tmp/fl/stderr") == *'path not shell-safe'* ]] && ok "fixed-forms.sh: relative \$0 refused" || bad "fixed-forms.sh: relative \$0 (exit $rc)"
cp "$helper" "$tmp/fl/sp ace.sh"; chmod 0755 "$tmp/fl/sp ace.sh"
got=$(/usr/bin/env -i PATH="$tmp/nogit" "$tmp/fl/sp ace.sh" env 2> "$tmp/fl/stderr") && rc=0 || rc=$?
[[ $rc == 2 && $(< "$tmp/fl/stderr") == *'path not shell-safe'* ]] && ok "fixed-forms.sh: helper path with a space refused" || bad "fixed-forms.sh: spaced path (exit $rc)"

S=1111111111111111111111111111111111111111 N=2222222222222222222222222222222222222222 Z=0000000000000000000000000000000000000000
eb() { # $1 label, $2 expected id or FAIL, $3 diff stdout
  local got; got=$(printf '%s' "$3" | expected_blob "$S") || got=FAIL
  [[ $got == "$2" ]] && ok "expected_blob: $1" || bad "expected_blob: $1 (got $got)"
}
eb "no output = equal content" "$S" ""
eb "mode-only header" "$S" $'diff --git a/x b/x\nold mode 100644\nnew mode 100755\n'
eb "content change" "$N" $'diff --git a/x b/x\nindex '"$S..$N"$' 100644\n--- a/x\n+++ b/x\n@@ -1 +1 @@\n-a\n+b\n'
eb "type change = delete + add" "$N" $'diff --git a/x b/x\ndeleted file mode 120000\nindex '"$S..$Z"$'\ndiff --git a/x b/x\nnew file mode 100644\nindex '"$Z..$N"$'\n'
eb "body line 'index …' ignored" "$N" $'diff --git a/x b/x\nindex '"$S..$N"$' 100644\n@@ -1 +1 @@\n-index a..b\n+index c..d\n'
eb "malformed index line" FAIL $'diff --git a/x b/x\nindex zz..'"$N"$'\n'
eb "wrong preimage" FAIL $'diff --git a/x b/x\nindex '"$N..$N"$' 100644\n'
eb "short ids" FAIL $'diff --git a/x b/x\nindex 1111111..2222222 100644\n'
eb "two content blocks" FAIL $'diff --git a/x b/x\nindex '"$S..$N"$'\ndiff --git a/y b/y\nindex '"$S..$N"$'\n'
eb "add without delete" FAIL $'diff --git a/x b/x\nnew file mode 100644\nindex '"$Z..$N"$'\n'

mp() { # $1 label, $2 ok|FAIL, $3 commit bytes (printf format), [$4 i18n.commitEncoding]
  local got; got=$(printf "$3" | message_precondition "${4-}") || :
  if [[ $2 == ok ]]; then [[ $got == ok ]] && ok "message_precondition: $1" || bad "message_precondition: $1 ($got)"
  else [[ -n $got && $got != ok ]] && ok "message_precondition: $1 -> $got" || bad "message_precondition: $1 accepted"; fi
}
H='tree 4b825dc642cb6eb9a060e54bf8d69288fbee4904\nparent 1111111111111111111111111111111111111111\n'
A='author Ann Example <ann@example.com> 1700000000 +0100\ncommitter C <c@example.com> 1700000001 +0000\n'
au() { printf '%s' "${H}author $1\ncommitter C <c@x> 1 +0000\n\nm\n"; }
mp "ordinary" ok "$H$A\nMerge branch 'x'\n\nBody\n"
mp "empty message" ok "$H$A\n"
mp "indented subject" ok "$H$A\n  subject\n"
mp "UTF-8 name, emoji message" ok "${H}author J\xc3\xb6rg <j@x> 0 -0130\ncommitter C <c@x> 1 +0000\n\nok \xf0\x9f\x98\x80\n"
mp "encoding UTF-8 header" ok "${H}${A}encoding UTF-8\n\nm\n"
mp "leading blank line" FAIL "$H$A\n\nsubject\n"
mp "whitespace-only first line" FAIL "$H$A\n \t\r\nsubject\n"
mp "byte E9 in message" FAIL "$H$A\ncaf\xe9\n"
mp "noncharacter U+FDD0" FAIL "$H$A\n\xef\xb7\x90\n"
mp "noncharacter U+FFFE" FAIL "$H$A\n\xef\xbf\xbe\n"
mp "surrogate U+D800" FAIL "$H$A\n\xed\xa0\x80\n"
mp "overlong C0 80" FAIL "$H$A\n\xc0\x80\n"
mp "NUL byte" FAIL "$H$A\na\0b\n"
mp "encoding ISO-8859-1" FAIL "${H}${A}encoding ISO-8859-1\n\nm\n"
mp "i18n.commitEncoding latin1" FAIL "$H$A\nm\n" latin1
mp "author name crud 'Ann,'" FAIL "$(au 'Ann, <a@x> 1 +0000')"
mp "author empty name" FAIL "$(au '<a@x> 1 +0000')"
mp "author double space" FAIL "$(au 'Ann  <a@x> 1 +0000')"
mp "author email crud" FAIL "$(au 'Ann < a@x> 1 +0000')"
mp "author leading-zero date" FAIL "$(au 'Ann <a@x> 0170 +0000')"
mp "author -0000 timezone" FAIL "$(au 'Ann <a@x> 1 -0000')"
mp "author byte E9 in name" FAIL "$(au 'Ren\xe9 <r@x> 1 +0000')"

# --- commit message bytes (commit_message, §3) and the S squash-message check -------------------
cm() { # $1 label, $2 commit object bytes (printf format), $3 expected message bytes (printf format) or FAIL
  local rc; printf "$2" | commit_message > "$tmp/cm.out" && rc=0 || rc=$?
  if [[ $3 == FAIL ]]; then [[ $rc != 0 ]] && ok "commit_message: $1 -> refused" || bad "commit_message: $1 accepted"
  else [[ $rc == 0 ]] && cmp -s "$tmp/cm.out" <(printf "$3") && ok "commit_message: $1" || bad "commit_message: $1 (exit $rc, got $(od -c < "$tmp/cm.out" | head -3))"; fi
}
cm "header only (no blank line)" "$H$A" ""
cm "empty message" "$H$A\n" ""
cm "ordinary" "$H$A\nsubject\n\nbody\n" "subject\n\nbody\n"
cm "leading '#' lines, trailing blank lines kept" "$H$A\n# not a comment\n#x\n\nbody\n\n\n" "# not a comment\n#x\n\nbody\n\n\n"
cm "no final newline" "$H$A\nsubject" "subject"
cm "leading blank line kept (split at the first blank line only)" "$H$A\n\nsubject\n" "\nsubject\n"
cm "byte E9 kept" "$H$A\ncaf\xe9\n" "caf\xe9\n"
cm "NUL in the object" "$H$A\na\0b\n" FAIL
# the check's fixed header, taken from the §3 text Main runs (`{ printf '<header>'; cat <file>; } | message_precondition …`)
sm_header=$(grep -m1 '^\*\*Commit message\*\*' "$skill" | sed -n "s/.*\`{ printf '\\([^']*\\)'; cat .*/\\1/p")
[[ -n $sm_header ]] || { echo "FAIL squash-message check header not found in $skill"; exit 1; }
sm() { # $1 label, $2 ok|FAIL, $3 squash-message bytes (printf format)
  printf "$3" > "$tmp/squash-message"
  local got; got=$({ printf "$sm_header"; cat "$tmp/squash-message"; } | message_precondition '') || :
  if [[ $2 == ok ]]; then [[ $got == ok ]] && ok "squash-message: $1" || bad "squash-message: $1 ($got)"
  else [[ -n $got && $got != ok ]] && ok "squash-message: $1 -> $got" || bad "squash-message: $1 accepted"; fi
  printf "$H$A\n" | cat - "$tmp/squash-message" | commit_message | cmp -s - "$tmp/squash-message" \
    || { [[ $2 == FAIL ]] || bad "squash-message: $1 round trip"; }
}
sm "typed text plus one LF" ok "squash all\n\nbody\n"
sm "no final newline" ok "squash all"
sm "'#' first line kept verbatim" ok "# keep\nsubject\n"
sm "empty message" ok ""
sm "NUL byte" FAIL "a\0b\n"
sm "byte E9" FAIL "caf\xe9\n"
sm "noncharacter U+FDD0" FAIL "\xef\xb7\x90\n"
sm "surrogate U+D800" FAIL "\xed\xa0\x80\n"
sm "leading blank line" FAIL "\nsubject\n"
sm "overlong C0 80" FAIL "sub \xc0\x80\n"
sm "invalid UTF-8 in a later line" FAIL "subject\n\ncaf\xe9\n"

# --- path binding filters (§3 Path binding, compact jq) ---------------------------------------
line=$(grep -m1 '^- \*\*Path binding\.\*\*' "$skill")
name_filter=$(printf '%s' "$line" | sed -n "s/.*\`git ls-files -z\` → \`jq -c -Rs '\\([^']*\\)'\`.*/\\1/p")
conf_filter=$(printf '%s' "$line" | sed -n "s/.*\`git ls-files -u -z\` → \`jq -c -Rs '\\([^']*\\)'\`.*/\\1/p")
[[ -n $name_filter && -n $conf_filter ]] || { echo "FAIL path-binding filters not found in $skill"; exit 1; }
O=$S
entries() { local p s; for p in "$@"; do for s in 1 2 3; do printf '%s\0' "100644 $O $s"$'\t'"$p"; done; done; }
names=('a' 'sp ace' $'new\nline' '$(x)' 'a*' $'lit\357\277\275ok' $'bad\377name') # last: invalid UTF-8 bytes
binds=(y y y y y y n)                                                             # expected outcome per name
entries "${names[@]}" | jq -c -Rs "$conf_filter" > "$tmp/paths.json"
total=$(entries "${names[@]}" | jq -Rs 'split("\u0000") | map(select(length > 0)) | length') sum=0 bound=()
for ((i = 0; i < $(jq length "$tmp/paths.json"); i++)); do
  p="$(jq -j --argjson i "$i" '.[$i]' "$tmp/paths.json" && printf x)"; p="${p%x}"
  hit=(); for q in "${names[@]}"; do [[ $q == "$p" ]] && hit+=("$q"); done # :(literal) = exact bytes
  per=$(entries ${hit[@]+"${hit[@]}"} | jq -c -Rs "$conf_filter")
  mine=$(jq -c --argjson i "$i" '[.[$i]]' "$tmp/paths.json")
  sum=$((sum + 3 * ${#hit[@]}))
  [[ $per == "$mine" ]] && bound+=("$p")
done
for ((k = 0; k < ${#names[@]}; k++)); do # judged by the original raw bytes, not by what jq produced
  got=n; for p in ${bound[@]+"${bound[@]}"}; do [[ $p == "${names[k]}" ]] && got=y; done
  lbl=$(printf '%s' "${names[k]}" | od -An -tx1 | tr -d ' \n')
  [[ $got == "${binds[k]}" ]] && ok "conflicted path ${lbl}: binds=$got" || bad "conflicted path ${lbl}: binds=$got, expected ${binds[k]}"
done
[[ $sum != "$total" ]] && ok "conflicted count check refuses the invalid-UTF-8 name ($sum/$total)" || bad "counts matched"
producer() { printf '%s\0' '$(touch pwned)' '-n' 'a*' $'lit\357\277\275ok' $'nl\nname'; } # Git's byte order; U+FFFD literal is valid
producer | jq -c -Rs "$name_filter" > "$tmp/names.json"
cmp -s <(producer) <(jq -j 'map(. + "\u0000") | add // ""' "$tmp/names.json") \
  && ok "name list round-trips byte for byte" || bad "name round trip"
bprod() { printf 'bad\377name\0ok\0'; }
bprod | jq -c -Rs "$name_filter" > "$tmp/bad.json"
cmp -s <(bprod) <(jq -j 'map(. + "\u0000") | add // ""' "$tmp/bad.json") && bad "non-UTF-8 name round-tripped" || ok "non-UTF-8 name fails the byte round trip"

# --- catalogue class (stack_of_branch, §3) ------------------------------------------------------
sb() { # $1 label, $2 expected line, $3 <b>, $4 catalogue JSON (written to a fresh file) or, with $5 = path, the path
  local f="$tmp/gh-stack" got
  if [[ ${5-} == path ]]; then f=$4; else rm -f "$f"; printf '%s' "$4" > "$f"; fi
  got=$(stack_of_branch "$f" "$3") || got="FAIL rc"
  [[ $got == "$2" ]] && ok "stack_of_branch: $1" || bad "stack_of_branch: $1 (got $got)"
}
w() { printf '{"schemaVersion":1,"repository":"o/r","stacks":[%s]}' "$1"; } # catalogue holding these stacks
X='{"trunk":{"branch":"main"},"branches":[{"branch":"x"}]}'                 # an unrelated stack
sb "no path" absent b "$tmp/nothing" path
ln -s "$tmp/missing" "$tmp/dangling"; sb "dangling symlink is not absent" "corrupt not-regular" b "$tmp/dangling" path
w "$X" > "$tmp/real"; ln -s "$tmp/real" "$tmp/link"; sb "symlink to a valid file" "corrupt not-regular" b "$tmp/link" path
mkdir "$tmp/dir"; sb "directory" "corrupt not-regular" b "$tmp/dir" path
if [[ $(id -u) != 0 ]]; then
  w "$X" > "$tmp/unreadable"; chmod 000 "$tmp/unreadable"
  sb "unreadable" "corrupt not-regular" b "$tmp/unreadable" path
else ok "stack_of_branch: unreadable (skipped as root)"; fi
sb "truncated JSON" "corrupt json" b '{'
sb "empty file" "corrupt json" b ''
sb "two documents" "corrupt json" b "$(w "$X")$(w "$X")"
sb "schemaVersion 2" "corrupt schemaVersion" b '{"schemaVersion":2,"repository":"o/r","stacks":[]}'
sb "stacks is an object" "corrupt shape" b '{"schemaVersion":1,"repository":"o/r","stacks":{}}'
sb "root is an array" "corrupt shape" b '[]'
sb "branch value a number" "corrupt shape" b "$(w '{"trunk":{"branch":"main"},"branches":[{"branch":7}]}')"
for frag in '"id":false' '"number":false' '"number":"3"'; do # on an unrelated stack: a lax check prints none
  st='{'"$frag"',"trunk":{"branch":"main"},"branches":[{"branch":"x"}]}'; sb "unrelated stack $frag" "corrupt shape" b "$(w "$st")"
done
sb "unrelated trunk head 7" "corrupt shape" b "$(w '{"trunk":{"branch":"main","head":7},"branches":[{"branch":"x"}]}')"
for frag in '"base":true' '"pullRequest":"x"' '"pullRequest":{"number":"12"}' '"pullRequest":{"merged":"yes"}'; do
  st='{"trunk":{"branch":"main"},"branches":[{"branch":"x",'"$frag"'}]}'; sb "unrelated layer $frag" "corrupt shape" b "$(w "$st")"
done
for frag in '"pullRequest":{"number":12,"id":null,"url":null}' '"pullRequest":null'; do # null = omitted (Go zero value)
  st='{"trunk":{"branch":"main"},"branches":[{"branch":"x",'"$frag"'}]}'; sb "unrelated layer $frag" none b "$(w "$st")"
done
sb "id/number null on the match" 'stack {"id":null,"number":null,"trunk":"main","branches":["b"]}' b \
  "$(w '{"id":null,"number":null,"trunk":{"branch":"main"},"branches":[{"branch":"b"}]}')"
sb "unknown key ignored" 'stack {"id":"S","number":2,"trunk":"main","branches":["b"]}' b \
  "$(w '{"id":"S","number":2,"queued":true,"trunk":{"branch":"main"},"branches":[{"branch":"b","queued":true}]}')"
sb "no stacks" none b "$(w '')"
N1='{"branch":"a","head":"h1","base":"t1","pullRequest":{"number":11,"id":"PR_a","url":"https://github.com/o/r/pull/11","merged":false}}'
N2='{"branch":"b","head":"h2","base":"h1","pullRequest":{"number":12,"id":"PR_b","url":"https://github.com/o/r/pull/12","merged":true,"mergedHead":"h2"}}'
st='{"id":"S1","number":3,"trunk":{"branch":"main","head":"t1"},"branches":['"$N1,$N2"']}'
sb "native-shaped layer" 'stack {"id":"S1","number":3,"trunk":"main","branches":["a","b"]}' b "$(w "$X,$st")"
st='{"trunk":{"branch":"main","head":"t1"},"branches":['"$N1,$N2"']}'
sb "local-only stack" 'stack {"id":null,"number":null,"trunk":"main","branches":["a","b"]}' b "$(w "$st")"
sb "layer of two stacks" several b "$(w '{"trunk":{"branch":"main"},"branches":[{"branch":"b"}]},{"trunk":{"branch":"dev"},"branches":[{"branch":"b"}]}')"
sb "trunk of one stack" trunk b "$(w "$X,"'{"trunk":{"branch":"b"},"branches":[{"branch":"y"}]}')"
sb "layer of one, trunk of another" several b "$(w '{"trunk":{"branch":"main"},"branches":[{"branch":"b"}]},{"trunk":{"branch":"b"},"branches":[{"branch":"y"}]}')"
sb "a.b is not axb (literal compare)" none a.b "$(w '{"trunk":{"branch":"main"},"branches":[{"branch":"axb"}]}')"
# native decoder boundary (gh-stack Load = Go json.Unmarshal): Go's scanner rejects non-JSON anywhere; its int fields
# (schemaVersion, Stack.number, pullRequest.number) take only an int64 literal; an ignored field takes any JSON value
ig() { printf '{"trunk":{"branch":"main"},"branches":[{"branch":"x","queued":%s}]}' "$1"; } # ignored field (json:"-")
for lit in 01 +1 .5 1. NaN nan -; do # not JSON: rejected in an int field and in an ignored field alike
  st='{"number":'"$lit"',"trunk":{"branch":"main"},"branches":[{"branch":"x"}]}'; sb "number literal $lit" "corrupt json" b "$(w "$st")"
  sb "ignored-field literal $lit" "corrupt json" b "$(w "$(ig "$lit")")"
done
for lit in 1.0 1.5 1e2 1E0 1e30 2.0 -0.0 9223372036854775808 -9223372036854775809; do # JSON, but no Go int64 literal
  st='{"number":'"$lit"',"trunk":{"branch":"main"},"branches":[{"branch":"x"}]}'; sb "int field literal $lit" "corrupt shape" b "$(w "$st")"
done
for lit in 1234567890123456 9223372036854775807 -9223372036854775808 -0; do # int64 literals
  st='{"number":'"$lit"',"trunk":{"branch":"main"},"branches":[{"branch":"x"}]}'; sb "int field literal $lit" none b "$(w "$st")"
done
for lit in 1.0 1e400 -0.5e-3 '{"number":1.5}' '[2.5,{"schemaVersion":1e0}]' '"1.0"'; do # ignored: any JSON value
  sb "ignored-field value $lit" none b "$(w "$(ig "$lit")")"
done
sb "unknown root key with a fraction" none b '{"schemaVersion":1,"repository":"o/r","stacks":[],"x":2.5}'
sb "member stack with a fraction in an ignored field" 'stack {"id":null,"number":7,"trunk":"main","branches":["b"]}' b \
  "$(w '{"number":7,"trunk":{"branch":"main","queued":0.5},"branches":[{"branch":"b","queued":1e-9}]}')"
sb "schemaVersion 1.0" "corrupt shape" b '{"schemaVersion":1.0,"repository":"o/r","stacks":[]}'
sb "schemaVersion 1e0" "corrupt shape" b '{"schemaVersion":1e0,"repository":"o/r","stacks":[]}'
sb "pullRequest.number 2.0" "corrupt shape" b "$(w '{"trunk":{"branch":"main"},"branches":[{"branch":"x","pullRequest":{"number":2.0}}]}')"
sb "trunk pullRequest.number 1e1" "corrupt shape" b "$(w '{"trunk":{"branch":"main","pullRequest":{"number":1e1}},"branches":[{"branch":"x"}]}')"
# a valid catalogue larger than ARG_MAX (macOS 1 MiB): the catalogue never travels through argv
{ printf '{"schemaVersion":1,"repository":"o/r","stacks":['
  # shellcheck disable=SC2046  # one printf argument per stack number
  printf '{"number":%s,"trunk":{"branch":"main","queued":1.5},"branches":[{"branch":"x"}]},' $(seq 1 20000)
  printf '{"number":7,"trunk":{"branch":"main"},"branches":[{"branch":"b"}]}]}'; } > "$tmp/large"
sb "valid catalogue of $(wc -c < "$tmp/large" | tr -d ' ') bytes" 'stack {"id":null,"number":7,"trunk":"main","branches":["b"]}' b "$tmp/large" path
sb "UTF-8 BOM" "corrupt json" b $'\357\273\277'"$(w "$X")"
sb "raw control character in a string" "corrupt json" b "$(w '{"trunk":{"branch":"ma'$'\t''in"},"branches":[{"branch":"x"}]}')"
sb "invalid string escape" "corrupt json" b "$(w '{"trunk":{"branch":"ma\qin"},"branches":[{"branch":"x"}]}')"
sb "duplicate key hides an ill-typed value" "corrupt json" b "$(w '{"trunk":{"branch":"main"},"branches":[{"branch":"x","pullRequest":{"number":"x"},"pullRequest":{}}]}')"
sb "duplicate stacks key" "corrupt json" b '{"schemaVersion":1,"repository":"o/r","stacks":5,"stacks":[]}'
sb "case-variant Branch after branch (native member)" "corrupt shape" b "$(w '{"trunk":{"branch":"main"},"branches":[{"branch":"x"},{"branch":"y","Branch":"b"}]}')"
sb "case-variant Trunk (native trunk)" "corrupt shape" b "$(w '{"trunk":{"branch":"main"},"Trunk":{"branch":"b"},"branches":[{"branch":"x"}]}')"
sb "case-variant BRANCHES (native member)" "corrupt shape" b "$(w '{"trunk":{"branch":"main"},"branches":[{"branch":"x"}],"BRANCHES":[{"branch":"b"}]}')"
sb "long-s folded key" "corrupt shape" b '{"schemaVersion":1,"repository":"o/r","stacks":[],"ſtacks":[]}'
sb "Kelvin-sign folded key" "corrupt shape" b '{"schemaVersion":1,"repository":"o/r","stacks":[],"stac'$'\342\204\252''s":[]}'
sb "case-variant pullRequest field" "corrupt shape" b "$(w '{"trunk":{"branch":"main"},"branches":[{"branch":"x","pullRequest":{"Number":"x"}}]}')"
sb "escaped key is the native key" 'stack {"id":null,"number":-1,"trunk":"main","branches":["b"]}' b \
  "$(w '{"number":-1,"trunk":{"branch":"main"},"branches":[{"\u0062ranch":"b"}]}')"
sb "JSON whitespace incl. CR/LF/tab" 'stack {"id":"S","number":0,"trunk":"main","branches":["b"]}' b \
  $'{ "schemaVersion" : 1 ,\r\n\t"repository":"o/r", "stacks":[ {"id":"S","number":0,"trunk":{"branch":"main"},"branches":[{"branch":"b","queued":[1,{"x":null}]}]} ] }\n'

# --- remote url repository (remote_url_repository, §3) --------------------------------------------
ru() { # $1 expected "host owner name" or FAIL, $2 remote.<X>.url value
  local got lbl=${2//$'\n'/\\n}; lbl=${lbl//$'\r'/\\r}; got=$(remote_url_repository "$2") || got=FAIL
  [[ $got == "$1" ]] && ok "remote_url_repository: '$lbl' -> $got" || bad "remote_url_repository: '$lbl' (got $got)"
}
for u in https://github.com/o/r.git https://github.com/o/r https://github.com/o/r/ HTTPS://GitHub.COM/o/r http://github.com/o/r \
  git://github.com/o/r.git ssh://git@github.com/o/r.git ssh://github.com/o/r git@github.com:o/r.git git@github.com:o/r; do
  ru "github.com o r" "$u"
done
ru "ghe.example o r" ssh://git@ghe.example:2222/o/r
ru "github.com o.x r-y_z" https://github.com/o.x/r-y_z.git
for u in https://github.com/o https://github.com/o/r/x /tmp/x o/r 'https://github.com/o/r.git?x=1' 'https://github.com/o/r#f' \
  git@github.com:/o/r '' https://github.com/o/.git ftp://github.com/o/r file:///tmp/o/r 'https://github.com/o/r x'; do
  ru FAIL "$u"
done
ru FAIL $'https://github.com/o/r\nhttps://evil.example/x/y' # Main's harness shell matches ^/$ per line
ru FAIL $'https://evil.example/x/y\ngit@github.com:o/r'
ru FAIL $'https://github.com/o/r\r'

# --- candidate filter (§4.1 Branch run) ------------------------------------------------------------
sed -n '/^# BEGIN candidate filter$/,/^# END candidate filter$/p' "$skill" > "$tmp/filter.jq"
[[ -s $tmp/filter.jq ]] || { echo "FAIL candidate filter not found in $skill"; exit 1; }
grep -q "'" "$tmp/filter.jq" && bad "candidate filter contains a single quote (Main types it inside '…')" || ok "candidate filter has no single quote"
hr() { printf '{"nameWithOwner":"%s"}' "$1"; }
node() { # $1 number, $2 headRefName, $3 headRepository JSON, $4 baseRepository, [$5 url], [$6 mergeQueueEntry JSON]
  printf '{"id":"PR_%s","number":%s,"url":"%s","state":"OPEN","merged":false,"headRefOid":"%s","headRefName":"%s","baseRefName":"main","isCrossRepository":true,"baseRepository":{"nameWithOwner":"%s"},"headRepository":%s,"mergeQueueEntry":%s}' \
    "$1" "$1" "${5:-https://github.com/$4/pull/$1}" "$S" "$2" "$4" "$3" "${6-null}"
}
page() { # $1 repository nameWithOwner, $2 isFork, $3 parent JSON, $4 comma-joined nodes
  printf '{"data":{"repository":{"nameWithOwner":"%s","isFork":%s,"parent":%s,"pullRequests":{"totalCount":4,"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[%s]}}}}' "$1" "$2" "$3" "$4"
}
cf() { jq -s -c --arg b feat --arg host github.com --arg nameWithOwner "$1" --arg headNameWithOwner fork/r -f "$tmp/filter.jq"; } # the §3 (a) pipe's flags
urls() { jq -r 'select(has("url")) | .url' | tr '\n' ' '; }
cfail() { # $1 label, $2 expected error text, $3 nameWithOwner argument, $4 page
  local err
  if err=$(printf '%s' "$4" | cf "$3" 2>&1 > /dev/null); then bad "candidate filter: $1 accepted"
  elif [[ $err == *"$2"* ]]; then ok "candidate filter: $1 -> $2"
  else bad "candidate filter: $1 ($err)"; fi
}
P=$(hr up/r)
out=$(page fork/r true "$P" "$(node 1 feat "$(hr fork/r)" fork/r),$(node 2 other "$(hr fork/r)" fork/r),$(node 3 feat "$(hr Fork/R)" fork/r),$(node 4 feat "$(hr other/r)" fork/r)" | cf fork/r)
[[ $(printf '%s\n' "$out" | sed -n 1p) == '{"nameWithOwner":"fork/r","isFork":true,"parent":{"nameWithOwner":"up/r"},"totalCount":4,"pageInfo":{"hasNextPage":false,"endCursor":null}}' ]] \
  && ok "candidate filter: first output line" || bad "candidate filter: first output line ($out)"
got=$(printf '%s\n' "$out" | urls)
[[ $got == "https://github.com/fork/r/pull/1 https://github.com/fork/r/pull/3 " ]] \
  && ok "candidate filter: keeps <b> from the head repository (case-insensitive), drops other branch/repository" || bad "candidate filter: rows ($got)"
[[ $(page fork/r false null "" | cf fork/r | wc -l | tr -d ' ') == 1 ]] && ok "candidate filter: no nodes -> first line only (zero candidates)" || bad "candidate filter: zero rows"
a=$(page fork/r true "$P" "$(node 12 feat "$(hr fork/r)" fork/r)" | cf fork/r | urls)
c=$(page up/r false null "$(node 12 feat "$(hr fork/r)" up/r)" | cf up/r | urls)
[[ $a == "https://github.com/fork/r/pull/12 " && $c == "https://github.com/up/r/pull/12 " ]] \
  && ok "candidate filter: same number in both lookup repositories -> two distinct urls" || bad "candidate filter: same number ($a|$c)"
cfail "headRepository null" "required field" fork/r "$(page fork/r true "$P" "$(node 1 feat null fork/r)")"
cfail "baseRepository is not the returning repository" "pull request binding mismatch" up/r "$(page up/r false null "$(node 5 feat "$(hr fork/r)" fork/r)")"
cfail "url names another number" "pull request binding mismatch" up/r "$(page up/r false null "$(node 5 feat "$(hr fork/r)" up/r https://github.com/up/r/pull/6)")"
cfail "url names another host" "pull request binding mismatch" up/r "$(page up/r false null "$(node 5 feat "$(hr fork/r)" up/r https://evil.example/up/r/pull/5)")"
cfail "candidate in a merge queue" "merge queue entry" up/r "$(page up/r false null "$(node 5 feat "$(hr fork/r)" up/r "" '{"id":"MQ"}')")"
cfail "GraphQL errors" "graphql errors" fork/r '{"data":{"repository":null},"errors":[{"message":"x"}]}'
cfail "null repository" "null repository" fork/r '{"data":{"repository":null}}'
cfail "fork without parent" "incomplete discovery: fork parent unavailable" fork/r "$(page fork/r true null "")"
cfail "fork parent malformed" "incomplete discovery: fork parent unavailable" fork/r "$(page fork/r true "$(hr up)" "")"
cfail "renamed/redirected repository" "repository identity mismatch" fork/r "$(page renamed/r false null "")"
p=$(page fork/r false null ""); old='"hasNextPage":false' new='"hasNextPage":true'; p=${p/$old/$new} # no glob characters in $old
cfail "next page without endCursor" "required field" fork/r "$p"
cfail "empty response" "required field" fork/r ''
cfail "whitespace-only response" "required field" fork/r $' \n'
cfail "two documents" "required field" fork/r "$(page fork/r false null "")$(page fork/r false null "")"
cfail "fork parent with a trailing newline" "incomplete discovery: fork parent unavailable" fork/r "$(page fork/r true "$(hr 'up/r\n')" "")"
cfail "fork parent with a leading line" "incomplete discovery: fork parent unavailable" fork/r "$(page fork/r true "$(hr 'x\nup/r')" "")"

[[ $fail == 0 ]] && echo PASS || echo FAILED; exit "$fail"
