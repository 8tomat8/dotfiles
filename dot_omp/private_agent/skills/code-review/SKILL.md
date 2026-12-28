---
name: code-review
description: Use when the user invokes /code-review, asks to review a branch, PR, or working-tree changes, or says "review since <ref>". Lint and parallel pattern scouts nominate candidates without a heavy model, parallel assessors on one pinned model judge them, the other pinned model critiques every finding and writes one prioritised verdict.
---

# Code review — lint and scouts, assessor, critic, one verdict

Invocation: `/code-review <fixed-point> [spec path] [PR <number>] [focus <text|file>]`. Crew mechanics (`crew` on PATH, registry `local://crewit.md`, wake handling) are `skill://crewit`; read it before the first `crew` call. This file adds only the review-specific flow and its contracts (C1 in §5, C2–C6 in §6). `rules.md`, `prep.py`, `patterns.json`, `patterns/`, `history/` (for `catalogue.py` and `bench.py`) and the agent `review-scout` are local files, not in the public dotfiles: when `rules.md`, `prep.py`, `patterns/` or the agent is missing, say so and stop.

Four waves: W0 lint (scripts, no model) ∥ W1 scouts (`review-scout` `task` subagents on `@tiny`, one per pattern family × unit) → W2 assess (fable assessors in parallel, one per W2 unit: up to three of whole pattern families, plus `c` for cluster `C`, plus the focus unit `f` when the user gave focus points) → W3 critique + verdict (astra).

## 1. Role and gate
- This session is the coordinator (crewit §1); it never reviews the diff in its own context and is the only agent that creates tabs, panes, agents, or `task` subagents. Not in a multiplexer pane (`crew init` → `error=not_in_<multiplexer>`) → say so and stop. `no crew` is not supported (pinned models need `crew start --model`). Under a nested coordinator it is not supported either: W1 needs `task` subagents, which crewit §5a forbids there → say so and stop.
- Honest limit (crewit §2.4), said once: supervision is wake-based and best-effort; the no-spawn guarantee rests on the worker assignments, not on an all-agent inventory.

## 2. Pin the fixed point
Every Git command here is rule 1 read-only inspection; no Git picker needed.
- `<fixed-point>` from the user; none → ask. Verify `git rev-parse <fixed-point>`.
- `DIFF_CMD`: dirty tree → `git diff $(git merge-base <fixed-point> HEAD)`; clean tree → `git diff <fixed-point>...HEAD`; `<fixed-point>` = `HEAD` → `git diff HEAD`. Empty diff → stop.
- `TOUCHED`: `$DIFF_CMD --name-only` (identical endpoints and options) → written to `<RUN_DIR>/<REV>/touched.txt` in §5; the only touched-file list used anywhere in this skill.
- `git log <fixed-point>..HEAD --oneline` for the commit list.
- `BASE` = `git merge-base <fixed-point> HEAD` in all three cases; it is Jev's `--base`: Jev diffs it against the working tree, which equals `DIFF_CMD`.
- Re-review (`<fixed-point>` is an earlier reviewed SHA of the same PR): `DIFF_CMD`, `TOUCHED` and `BASE` use `git merge-base origin/main HEAD` in place of `<fixed-point>`, so units, scouts, `diff.patch` and `touched.txt` cover the whole PR; the earlier SHA scopes only `commits.txt`.

## 3. Spec source
1. A path the user passed. 2. A file under `docs/`, `specs/`, `.scratch/` whose name matches the branch or feature. 3. The current crewit run's plan report (`local://crewit.md` header `plan:`). 4. Else ask the user once where the spec is; "there is none" is recorded as `spec: none (user confirmed)` and the verdict's "worth it" line is judged against the commit list only.

## 4. Standards sources
- For every path in TOUCHED: every `AGENTS.md` from the repo root down to its directory, plus every file those AGENTS.md tell agents to load. Always, when present at the repo root: `CODING_STANDARDS.md`, `CONTRIBUTING.md`, `CLAUDE.md`. Always: `~/.omp/agent/skills/code-review/rules.md`. List absolute paths; precedence nearest AGENTS.md > root docs > rules.md.
- The list goes into the header; no reviewer reads a standards file in full: each reads only the rule lines it cites (W2, W3).

## 5. Run setup
FABLE=anthropic/claude-fable-5-2
ASTRA=openai-codex/gpt-6.3-astra

Model routing (C8):

| job | crew role (`--thinking`) | `--model` argument |
|---|---|---|
| `<REV>-fable-<W2_UNIT>`, one per W2 unit of `w2.json` | review (xhigh) | `$FABLE` (user-named exact id — crewit §7) |
| `<REV>-astra` | review (xhigh) | `$ASTRA` (user-named exact id — crewit §7) |
| scouts `ScP<phase><Family><unit>` | none — `task` agent `review-scout` | none — `model: "@tiny"` in `~/.omp/agent/agents/review-scout.md` (`modelRoles.tiny`) |

- Run reuse rule (C1): live run in `local://crewit.md` → reuse; else `run=r<MMDDhhmm>` (+`b`… while `<crew's state home>/<run>/crew.env` exists; the state home: crewit *Multiplexer*), write the registry header (crewit §2.1/§4), and `crew init <run> --registry "$(realpath local://crewit.md)" --session-id <id|unavailable> --session-path <path|unavailable>`.
- `REV=<run>-p<n>`; `crew pane <run> P<n> review <REV>-astra [<REV>-fable-f]` (`<REV>-fable-f` only with focus points) → `tab_id=<tab> number=<num> panes=<pa>[,<pf>] label=<label>` (`<pa>` astra, `<pf>` the focus unit; the other assessors get `work` panes once `w2.json` names them); `mkdir -p <RUN_DIR>/<REV>`.
- Write `<RUN_DIR>/<REV>/touched.txt` = `$DIFF_CMD --name-only`.
- Write `<RUN_DIR>/<REV>/diff.patch` = `$DIFF_CMD` output and `<RUN_DIR>/<REV>/commits.txt` = `git log <fixed-point>..HEAD --oneline` output — the fixed diff and history workers review against.
- Focus points (the invocation's `focus` text or file, or points the user gave for this review in chat): write them verbatim to `<RUN_DIR>/<REV>/focus.md`; `prep.py w2` then adds the focus unit `f`.
- Snapshot (F10): write `<RUN_DIR>/<REV>/start.txt` = output of `git status --porcelain --untracked-files=all; git diff | shasum; git diff --cached | shasum; git ls-files --others --exclude-standard -z | xargs -0 shasum` (tracked and untracked content; ignored files are not covered).
- Slots: `<PR>` = the invocation's PR number, or the PR that the repository's own skill for reviewing teammates' pull requests (below: the repository's PR review skill) claimed (its step 4) when this review is its step 5, else `none`. `<CATALOGUE>` = the absolute path of `~/.omp/agent/skills/code-review/patterns` unless the user names another directory (the benchmark's hold-out catalogue).
- Every `prep.py` subcommand (`units`, `jev`, `w0`, `merge`, `w2`, `findings`) runs with cwd = the root of the checkout under review (the repository root whose HEAD the header pins): it runs `git`, `just lint rules`, `ast-grep` and its greps there.
- Units: `python3 ~/.omp/agent/skills/code-review/prep.py units <RUN_DIR>/<REV> --phase <n> --catalogue <CATALOGUE>` → `units=<U> scouts=<S>`; it writes `units.json`, `unit-<n>.txt` and `scouts.json` (one `task` item per family × unit).
- Render `~/.omp/agent/skills/code-review/assignments/scout.md` → `<RUN_DIR>/<REV>/scout.context.md` (C1 slots).
- W0 ∥ W1, both in this one turn:
  - W0: `bash {"i": "Running W0 lint", "command": "python3 ~/.omp/agent/skills/code-review/prep.py jev <RUN_DIR>/<REV> --base $BASE", "async": true, "timeout": 1800}`; with a PR (`<PR>` is not `none`) the same command continues with `; "<absolute path of the script>" <PR>`, the script that the repository's PR review skill runs in its step 6 to see what is already raised: read its path there first (its report: the path its `Output:` line prints).
  - W1: ONE `task` call: `context` = the text of `scout.context.md`, `tasks` = the array in `scouts.json`, verbatim (each item names `agent: review-scout`; no model argument).
  - End the turn with a one-line status. Results auto-deliver; never poll (crewit §2a "Waiting").
- When the W0 job and every scout are back: `python3 ~/.omp/agent/skills/code-review/prep.py w0 <RUN_DIR>/<REV>` → `w0=<n>`, then `python3 ~/.omp/agent/skills/code-review/prep.py merge <RUN_DIR>/<REV>` → `candidates=<n> dropped=<d> missing=<list|none>`. A scout in `missing` is not re-dispatched: `scouts:` counts it as not returned and §8 names it.
- `python3 ~/.omp/agent/skills/code-review/prep.py w2 <RUN_DIR>/<REV>` → `w2=<W2_UNIT>,…,c[,f]`; it writes `w2.json`: up to three W2 units of whole pattern families, balanced by candidate count (a Jev or ast-grep candidate goes with its `source`), each with its candidates.jsonl line numbers; then W2 unit `c`, cluster `C`'s pass over `diff.patch`, always; then the focus unit `f` when `focus.md` exists. The coordinator never edits `w2.json` and never merges or drops a W2 unit.
- Write `<RUN_DIR>/<REV>/review.md` header (C2) with the `write` tool.
- `crew pane <run> P<n> work <REV>-fable-<W2_UNIT> …` — ONE call, every W2 unit of `w2=` but `f` in its order (at most 4 = `PANE_CAP`) → `tab_id=<tab> number=<num> panes=<p1>,… label=<label>` (the k-th W2 unit gets `<pk>`; `f` gets `<pf>`). `error=tab_full` (other jobs of the run hold `work` panes) → crewit §5: finish their judgement, else wait for the next wake; never fewer assessors.
- Per W2 unit, all in this one turn:
  - Render `~/.omp/agent/skills/code-review/assignments/reviewer-assess.md` → `<RUN_DIR>/<REV>-fable-<W2_UNIT>.body.md` (ME=fable, OTHER=astra, W2_UNIT=the unit).
  - `crew assign <run> <REV>-fable-<W2_UNIT> <pk> review <RUN_DIR>/<REV>-fable-<W2_UNIT>.body.md --model $FABLE`
  - `crew start <run> <REV>-fable-<W2_UNIT> <pk> review --model $FABLE --thinking xhigh`
  - `crew send <run> <REV>-fable-<W2_UNIT>`
  - `bash {"i": "Watching <REV>-fable-<W2_UNIT>", "command": "crew watch <run> <REV>-fable-<W2_UNIT>", "async": true, "timeout": 0}`; then `crew row <run> <REV>-fable-<W2_UNIT> watcher <bg id returned by that bash call>`.
- One-line status naming every job's `tab <num> «<label>» (<tab>) · <job>` (crewit §5); end turn.
- Inside a live crewit run the review is phase `P<n>` of that run: astra and unit `f` sit in that run's `review` tab, the other assessors in its `work` tab; `crew cleanup <run>` later closes them with the others.

### C1 — Run layout, namespace, slots

- Run: if the registry `local://crewit.md` has a live run (`Run:` header), reuse it — no second `crew init` (it would rename the coordinator tab and rewrite `crew.env`). Else choose `run` = `r<MMDDhhmm>` (9 chars; matches `^[a-z0-9][a-z0-9-]{0,9}$`, bin/crew L131); if `<crew's state home>/<run>/crew.env` already exists (another coordinator started in the same minute — `cmd_init` would overwrite it, bin/crew L143–153) append `b`, then `c`… until unused; then `crew init <run> …`.
- Invocation namespace `<REV>` = `<run>-p<n>`, where `n` is the next unused `## Phase` number in the registry (the one passed to `crew pane`). Documents live under `<RUN_DIR>/<REV>/`; every crew job id of the review is `<REV>-<label>`, so the agent name (= job id, bin/crew L260) carries the run slug and cannot collide with another run's agents. Lengths: run ≤10 + `-p<n>` ≤4 + `-fable-<W2_UNIT>` 8 → ≤22 ≤ 32 (`valid_job`, L21). `agent_name_taken` → crewit §5.3 (pick another name, e.g. suffix `x`).
- Tabs (crewit §5): astra and the focus unit `f` (group `review`) and the other assessors (group `work`) share the run's one run tab (label `<icon> <run>`) and its 8-pane cap (`PANE_CAP`) with every other job of the run; at most four assessors (three W2 units of pattern families + `c`) go in one `crew pane` call. Scouts are `task` subagents of this process, not panes.
- Crew job ids: `<REV>-fable-<W2_UNIT>` (`<W2_UNIT>` = `1`…`3`, `c` or `f`, from `w2.json`), `<REV>-astra`. Scout names: `ScP<phase><Family><unit>`, `<phase>` = the `n` of `P<n>` (≤32 chars, e.g. `ScP1FeatureOvercomplication8`), written by `prep.py units`. Reviewer labels inside documents stay `fable` / `astra`.
- Files under `<RUN_DIR>/<REV>/`: `review.md` (C2), `touched.txt` (F11), `diff.patch`, `commits.txt`, `start.txt` and `end.txt` (F10), `focus.md` (only with focus points), `units.json`, `unit-<n>.txt` (numbered diff), `scouts.json`, `scout.context.md`, `jev.json`, `candidates-w0.jsonl`, `candidates-<family>-<n>.jsonl`, `candidates.jsonl` (C3), `w2.json`, `findings-<W2_UNIT>.md` (C2, one per assessor); plus crewit's own `<RUN_DIR>/<job>.body.md|.assignment.md|.report.md|.sent`.
- Skill files: `~/.omp/agent/skills/code-review/SKILL.md`, `rules.md`, `prep.py`, `patterns.json`, `patterns/<family>.md`, `assignments/scout.md`, `assignments/reviewer-assess.md`, `assignments/reviewer-critique.md`; `~/.omp/agent/agents/review-scout.md`.
- Body-template slots — the complete render-time list; nothing else in a template is a slot (field placeholders inside fenced C2/C3 examples such as `<n>`, `F<m>`, `W<n>` are literal text the worker fills at runtime; the STANCE block is literal text in the template):

| slot | value | used by |
|---|---|---|
| `<RUN_DIR>` | absolute run dir from `crew init` `dir=` | all |
| `<REV>` | `<run>-p<n>` | all |
| `<ME>` | `fable` or `astra` — the reviewer this body is for | reviewer templates |
| `<OTHER>` | the other reviewer label | reviewer templates |
| `<W2_UNIT>` | the W2 unit this assessor body is for: `1`…`3`, `c` or `f` (`w2.json`) | reviewer-assess.md |
| `<BASELINE>` | the paths from `<RUN_DIR>/baseline.txt`, or `none` | all |
| `<CATALOGUE>` | absolute catalogue directory, default the absolute path of `~/.omp/agent/skills/code-review/patterns` | all |
| `<PR>` | PR number, or `none` | reviewer-critique.md |

- Rendering (F8): the coordinator `read`s the template and `write`s the rendered file (`<RUN_DIR>/<job>.body.md`, or `<RUN_DIR>/<REV>/scout.context.md`) with the slots replaced as text. `sed`/shell substitution is forbidden (baseline paths can hold newlines, `&`, `|`, `\`).

## 6. Waves
C6 RESULT lines drive each wake; crewit §8 wake handling applies by reference. W0 ∥ W1; the W2 assessors run in parallel; W2 → W3 strictly sequential. One writer per file per wave: in W2 each assessor writes only its `findings-<W2_UNIT>.md`; between W2 and W3 `prep.py findings` writes review.md's `## Findings` and `## Rejected`; in W3 the critic alone writes review.md.

| wave | who | input | output | template | on wake |
|---|---|---|---|---|---|
| W0 lint | coordinator: `prep.py jev`; with a PR also the script of §5 that saves what is already raised | `diff.patch`, `touched.txt`, the checkout | `jev.json`; the `raised:` report | none | wait for W1 too; then `prep.py w0`, `prep.py merge` (§5) |
| W1 scouts | one `task` call, agent `review-scout`, one scout per family × unit | its numbered diff, its `patterns/<family>.md`, the checkout (read-only) | `candidates-<family>-<n>.jsonl` | scout.md (the call's `context`) | wait for every scout and W0; then as W0 |
| W2 assess | fable assessors in parallel, one per W2 unit of `w2.json` (`<REV>-fable-<W2_UNIT>`, `work` tab, `f` in the `review` tab, review, xhigh) | review.md's header, `diff.patch`, `w2.json`, `candidates.jsonl` (its unit's lines; units `c` and `f`: none), unit `f`: `focus.md`, the catalogue, cited rule lines | `findings-<W2_UNIT>.md` | reviewer-assess.md | wait for every assessor; then `prep.py findings <RUN_DIR>/<REV>` → `findings=<n> rejected=<r> dropped=<d> missing=<list|none>`; `findings=0` → §8 with `no findings`, W3 does not run; else render reviewer-critique.md → `<RUN_DIR>/<REV>-astra.body.md` (ME=astra, OTHER=fable), `crew assign <run> <REV>-astra <pa> review <RUN_DIR>/<REV>-astra.body.md --model $ASTRA`, `crew start <run> <REV>-astra <pa> review --model $ASTRA --thinking xhigh`, `crew send <run> <REV>-astra`, watcher + `crew row` as for the assessors |
| W3 critique + verdict | astra (`<REV>-astra`, review, xhigh) | `review.md`, `diff.patch`, with a PR the `raised:` report | `critic:`/`revised:`/`bar:`/`status:` lines, `## Verdict` | reviewer-critique.md | `VERDICT:` → §8 |

- W2 rules: every assessor writes its `findings-<W2_UNIT>.md` (C2), an empty file when it has nothing. Units `1`…`3`: only the candidates.jsonl lines `w2.json` gives the unit, in file order (`jev` and `ast-grep` sources first), and no pass over the diff; cross-file tracing only as far as the pattern's tier asks. Jev and ast-grep candidates are judged by `reviewer.md` `<criteria>`; a catalogue-pattern candidate by the user's standard: the precedent examples of its pattern in `<CATALOGUE>/<family>.md` and "would 8tomat8 flag this?". One that matches a precedent becomes a finding whose `body` cites the precedent `html_url`, unless the assessor names the simpler design it considered and shows at `path:line` that it cannot meet the same requirement — then it is a `## Rejected` row of its file; the spec or the design requiring the complexity is no defence on its own, and the row judges the defect, not only the scout's suggested fix (S11/S8: also "take the value from the caller that already had it", one hop up even outside `touched.txt`). Unit `c`: one pass over `diff.patch` for cluster `C` (correctness/behaviour, `reviewer.md` `<criteria>`, without "Unintentional" for a change in what a user is shown, agrees to, or is charged; checks in reviewer-assess.md step 2, pattern `U` among them), `evidence: diff`, and no candidate; its report lists `Considered and not raised:`. Unit `f`: one pass over `diff.patch` judged against `focus.md`'s points only (reviewer-assess.md step 2), and no candidate. No standards file is read in full: a P0 needs `<abs path>:<line> [TAG]`, so the assessor reads that rule only. An LSP timeout or error is not a `BLOCKER`: fall back to grep and reading files, and continue. A W2 unit still without its file after crewit §8 handling is in `missing=`: §8 reports its candidates as not assessed.
- W3 rules: re-check every finding against the code at HEAD. `disagree` only with concrete `path:line` evidence, cited in its reason: for a finding from a catalogue-pattern candidate, evidence that the simpler version breaks a behaviour the change needs (pattern `U`: that the status already reaches a user-visible state); spec text alone is never such evidence. Otherwise `agree`, or `agree-with-change`. An LSP timeout or error is not a `BLOCKER`: fall back to grep and reading files, and continue. With a PR, W3 is also step 6 of the repository's PR review skill: a separate job on another model than the author re-checks every finding at the PR head (the checkout's HEAD is the queue's `headRefOid`; the header pins it), drops what does not hold or is already raised (the `raised:` report), marks style-, nit- or lint-level findings `minor`, and keeps every other `HIGH|MEDIUM` finding of the six categories, all through `bar:` ("already raised", `minor`, MEDIUM DESIGN and the precedent a `bar: below:` cites are defined in reviewer-critique.md step 2), with `AGENTS.md` § Review Guardrails and the backend subproject's `AGENTS.md` § Review Guardrails binding. The coordinator dispatches no separate verifier job.
- `status=blocked`, `report=stale|missing`, `watch=timeout`, rogue triggers: crewit §8 verbatim by reference.

### C2 — `review.md` (common review file)

Written by the coordinator: the header with `write`; then `## Findings` and `## Rejected` by `prep.py findings` from the assessors' `findings-<W2_UNIT>.md`, after every assessor is back and before W3; then by the critic alone, in W3, by `edit`. Earlier entries are never rewritten except the lines the critic owns.

```markdown
# Code review <REV> — <repo root> · <branch> · fixed point <ref> (<sha7>) → HEAD (<sha7>)
- diff: <RUN_DIR>/<REV>/diff.patch
- touched: <RUN_DIR>/<REV>/touched.txt                     (= `<DIFF_CMD> --name-only`; the one touched-file list)
- commits: <RUN_DIR>/<REV>/commits.txt
- spec: <absolute path> | none (user confirmed)
- standards: <absolute path>; …; <absolute path of ~/.omp/agent/skills/code-review/rules.md>      (nearest AGENTS.md > repo-root docs > rules.md)
- reviewers: fable (assessor, W2), astra (critic, W3)
- candidates: <RUN_DIR>/<REV>/candidates.jsonl
- jev: ok | partial <f>/<m> requests failed | unavailable (<why>)
- scouts: <returned>/<dispatched>
- pr: <number> | none
- raised: <abs path of the report of §5's script> | none

## Findings
### F1: <imperative title, ≤80 chars>
- reviewer: fable
- file: <repo-relative path>:<line_start>-<line_end>      (≤10 lines; must overlap the diff)
- category: rule-violation | bug | scope | convention | nit
- rule: <absolute standards-file path>:<line> [<TAG>] | mined:R<n> | none
- evidence: candidates.jsonl:<line> | diff | <path>:<line>
- body: <one paragraph: what, trigger, impact; neutral tone>
- fix: <one line, or one ```suggestion block with exact replacement code>
- priority: P0 | P1 | P2 | P3                                (C4 class, author-owned; the critic's `agree` endorses it)
- critic: astra@W3 — agree | agree-with-change: <what changed> | disagree: <reason> | duplicate-of F<m>: <reason>
- revised: astra@W3 — <which fields changed>          (only with agree-with-change; the critic edits the author fields in place)
- bar: HIGH|MEDIUM <ARCHITECTURE|DESIGN|LOGIC|SECURITY|DATA|API> | minor | below: <reason>     (with a PR only; written by the critic; a HIGH|MEDIUM or minor line may end `; raised <URL> <path:line>, by a bot|declined by the author`)
- status: agreed | disputed | dropped (duplicate-of F<m>)

## Rejected
| candidate | pattern | path:line | precedent | simpler design considered | ruled out at |
|---|---|---|---|---|---|
| candidates.jsonl:<line> | <pattern id> | <path>:<line> | <precedent html_url> | <the simpler design the assessor considered> | <path>:<line> showing it cannot meet the same requirement |

## Verdict
<C5>
```

Numbering `F<n>` is sequential across the file. `title/body/priority/file:line_start-line_end/fix (suggestion)` reuse `~/.omp/agent/agents/reviewer.md` `<findings>`/`<output>` vocabulary.

An assessor's `findings-<W2_UNIT>.md`: its `### F<n>` blocks with the author fields only, numbered F1… in its own file and citing no other `F<n>`; then, when it rejected a catalogue-pattern candidate that matched a precedent, `## Rejected` with the columns `| candidate | precedent | simpler design considered | ruled out at |`, one row per such candidate (`candidate` = `candidates.jsonl:<line>`; a `|` inside a cell is written `\|`). `prep.py findings` copies the blocks into `## Findings` in `w2.json` order, renumbered F1…; adds `pattern` and `path:line` to each rejected row from candidates.jsonl; orders the rows by the candidate's `confidence`, highest first; and counts in `dropped=` a row whose `candidate` is not a candidates.jsonl line. `## Rejected` is for the user to overrule (§8); the critic does not judge it.

Field ownership and transitions:

| line | written by | rule |
|---|---|---|
| header | the coordinator | written once, after `prep.py merge` (§5) |
| author fields `reviewer, file, category, rule, evidence, body, fix, priority` | the assessors (fable), in their `findings-<W2_UNIT>.md` | written once, in W2; changed afterwards only by the critic's `agree-with-change` together with a `revised:` line |
| `## Findings` order and `F<n>` numbers, `## Rejected` | `prep.py findings` (run by the coordinator) | written once, after W2 and before W3; nobody edits `## Rejected` afterwards |
| `critic:` | the critic (astra) | one line per finding, written once, in W3. `duplicate-of` is a `disagree` variant |
| `revised:` | the critic | only with `agree-with-change`: names the author fields the critic edited in place |
| `bar:` | the critic | with a PR only; one line per finding |
| `status:` | the critic | with its `critic:` line: `agree` or `agree-with-change` → `agreed`; `disagree` → `disputed` (not posted; §8 shows both positions); `duplicate-of F<m>` → `dropped (duplicate-of F<m>)` |
| `## Verdict` | the critic | written once, in W3 (C5) |

Every finding is terminal after W3: no wave after W3 changes a finding.

### C3 — Candidate file

JSONL, one object per line: each scout's `candidates-<family>-<n>.jsonl`, the scripts' `candidates-w0.jsonl`, and the merged `candidates.jsonl`.

```json
{"pattern": "S7", "path": "src/services/orders/service.rs", "line": 1281, "reason": "has_pending_sync wraps one get_tasks call, called once", "confidence": 0.7, "source": "ScP1LocalStructure2"}
```

| field | value |
|---|---|
| `pattern` | catalogue pattern id, Jev rule tag, or ast-grep rule id |
| `path` | repo-relative; must be in `touched.txt` |
| `line` | line in the file at HEAD; `1` for a whole new file; `null` only for `source: "jev"` (Jev names a group of files, not a line) |
| `reason` | ≤200 chars: what in the code matches. For Jev: `Jev <confidence>: <rule title>; request files: …` |
| `confidence` | 0.0–1.0, optional |
| `source` | scout name \| `jev` \| `ast-grep` \| `grep` |

`candidates.jsonl` is the merged file (`prep.py merge`: malformed lines, paths outside `touched.txt` and lines past the end of the file dropped; duplicates folded; `jev` and `ast-grep` first). A candidate is cited as `candidates.jsonl:<line>`; no candidate id exists.

### C4 — Priority scheme (the user's ordering, made exact)

| priority | meaning | `rule:` field |
|---|---|---|
| P0 | breaks a written standard of THIS repository: any file on the review's standards list except `rules.md` — an `AGENTS.md` on the touched path, a file it tells agents to load, or repo-root `CODING_STANDARDS.md` / `CONTRIBUTING.md` / `CLAUDE.md` | must cite `<abs path>:<line> [<TAG>]` (`[TAG]` only when the file tags rules) |
| P1 | logic/code bug with provable impact introduced by the diff (reviewer.md `<criteria>`: provable impact, actionable, unintentional, introduced in patch, no unstated assumptions, proportionate rigor) | `none`, or the standard if one also applies |
| P2 | "the rest": a mined-but-uncodified rule from `rules.md` (`mined:R<n>`), reuse/vocabulary/structure drift (reviewer.md `<consistency>`), scope creep vs the spec (R54) | `mined:R<n>` or `none` |
| P3 | nit: non-blocking polish (comments, naming) | `none` |

Rules: priority is the class, not a severity feel; several classes → the highest. A P0 without a resolvable `file:line` in a repository standards file is not P0 — demote to P2 `mined:` or drop. Precedence: the nearest AGENTS.md on the touched path > repo-root standards docs > `rules.md`; where a repository standard endorses what `rules.md` would flag, there is no finding (base skill "The repo overrides"). The critic checks C4 consistency before writing `agree`; an inconsistent class is an `agree-with-change: priority …` that corrects it.

### C5 — `## Verdict`

Written by the critic (astra) in W3, once. Mechanical fields are derived from statuses; the judgement is the `summary` and the `verdict` word.

```markdown
## Verdict
- verdict: merge | merge-after-fixes | rework | reject
- criticality: P0 | P1 | P2 | P3 | none        (highest priority among agreed and disputed findings)
- agreed: <N> (P0 <a> · P1 <b> · P2 <c> · P3 <d>) · disputed: <K> · dropped: <M>
- must-fix: F<n>, …                             (every agreed P0 and P1)
- summary: ≤5 lines
- approved-by: astra@W3
```

The `verdict` word: `merge` when must-fix is empty; `merge-after-fixes` when must-fix is non-empty and the summary judges the change worth keeping; `rework` when the summary judges the change not worth keeping in its current shape; `reject` when the summary judges it should not land at all. The summary says whether the change is worth it (spec/scope vs cost and risk) and what blocks it. With zero findings W3 does not run, no `## Verdict` is written, and §8 reports `no findings`.

### C6 — RESULT lines (additive to the crewit RESULT fields; what the coordinator acts on from the report head)

- W0: the scripts' stdout, one `key=value` line each: `units=<U> scouts=<S>` (`prep.py units`), `jev=<status>` (`prep.py jev`), `w0=<n>` (`prep.py w0`), `candidates=<n> dropped=<d> missing=<list|none>` (`prep.py merge`), `w2=<W2_UNIT>,…,c[,f]` (`prep.py w2`).
- W1: `CANDIDATES: <absolute candidate file> <n>` — a scout's whole final result.
- W2: per assessor `FINDINGS: authored <n> · candidates <c> · rejected <r>` (c = candidates.jsonl lines of its W2 unit assessed, 0 for units `c` and `f`; r = rows of its `## Rejected`); once every assessor is back, `prep.py findings` prints `findings=<n> rejected=<r> dropped=<d> missing=<list|none>`.
- W3: `VERDICT: <verdict> <criticality> · agreed <a> · disputed <k> · dropped <m>`.

## 7. Scouts
- One `review-scout` `task` subagent per pattern family × unit, all in ONE `task` call (`scouts.json`, written by `prep.py units`; `task.maxConcurrency` runs them in parallel). The structural lenses `L1` (call-stack complexity, family `call-stack`) and `L2` (feature overcomplication, family `feature-overcomplication`) are families like the others, so they run in the same call as the hunk-level families.
- Each scout reads its numbered diff and its `patterns/<family>.md`, and beyond them only what its tier allows (`hunk-only` | `needs-callers` | `needs-schema`, the catalogue's family table). Its only owned path is its candidate file; scouts never spawn, have no `bash`, `find` or `lsp`, and never write the repository.
- The coordinator never edits `units.json` or `scouts.json` and never trims the fan-out. A `CANDIDATES:` line naming a file other than the item's OUT, or a scout without a result, is a missing scout (`prep.py merge` lists it): no re-dispatch; `scouts:` and §8 show it.
- Not scouted: cluster `C` (W2 unit `c`'s pass), `O` (codified rules: Jev), `Q`.

## 8. Report to the user
- Write `<RUN_DIR>/<REV>/end.txt` with the same four commands as start.txt; a difference is an incident: report it with the differing lines and the open question who wrote (reviewer, scout, user, or another process) — the snapshot shows a change, not its author.
- No-spawn evidence: every reviewer's RESULT (each assessor, the critic; standard crewit fields) and the absence of BLOCKER lines about spawning; state the limit: `crew status <run>` lists registry rows only, there is no all-agent inventory in `crew`.
- Paste `## Verdict` and a table of agreed findings (F, priority, file, rule, title); counts of dropped and disputed; disputed findings listed with both positions (the assessor's body, the critic's `disagree:` reason); name every job's tab as `tab <num> «<label>» (<tab>) · <job>` (crewit §5). Do not re-rank. Zero findings → `no findings`. Cleanup only on `crew cleanup <run>` by the user.
- After the verdict (or `no findings`): every row of `## Rejected`, in its order, each with its candidate, pattern, `path:line`, precedent `html_url`, the simpler design the assessor considered and the `path:line` that ruled it out; then the total row count, and that the user can overrule any of them. No rows → `rejected: none`. Then the `Considered and not raised:` list of unit `c` (and of unit `f`, with focus points) from `<RUN_DIR>/<REV>-fable-<W2_UNIT>.report.md`, verbatim, also open to overrule.
- Also: the `jev:` status (`partial` or `unavailable` is a check that did not run, never a pass); scouts returned/dispatched and the missing ones by name; a W2 unit in `prep.py findings`' `missing=` with the number of its candidates not assessed; `dropped=` rejected rows; candidates per pattern and how many became findings (findings whose `evidence:` cites a `candidates.jsonl` line of that pattern).
- With a PR: the agreed findings with `bar: HIGH|MEDIUM` go to step 8 of the repository's PR review skill (human gate), followed by one short `[Minor]` table of those with `bar: minor` (`| path:line | finding |`, one row each), posted after the HIGH/MEDIUM findings; a finding whose `bar:` ends `, by a bot` links that comment in its posted body; every other finding is listed as below the bar with its `bar: below:` reason.

## 9. Red flags
- a reviewer pane or scout spawning anything; a scout writing outside its candidate file; an assessor writing review.md or another W2 unit's findings file; two writers of one file in one wave; the critic authoring a finding, judging a `## Rejected` row, or the assessor writing a critic-owned line; anyone editing `## Rejected` after `prep.py findings`; a P0 without a standards-file `file:line`; a simplification candidate rejected because the spec asks for it, without a named simpler design; a critic `disagree` without `path:line` evidence of broken behaviour; the coordinator reading the diff itself; a scout dispatched one by one or with a model argument instead of one `task` call; the scouts waiting for W0 or W0 for the scouts; W2 sent before `prep.py merge` and `prep.py w2`; fewer assessors than `w2.json` names, an edited `w2.json`, or an assessor other than `f` outside the `work` tab; W3 sent before every assessor is back and `prep.py findings` has run; a `jev:` status reported as a pass when it is `partial` or `unavailable`; a separate verifier job dispatched for step 6 of the repository's PR review skill; a verdict whose counts or must-fix do not match the statuses; an `approved-by:` line written by anyone but the critic; re-ranking in §8; `crew init` twice in one session; `sed` on a template; a touched-file list computed by any command other than `$DIFF_CMD --name-only`.
