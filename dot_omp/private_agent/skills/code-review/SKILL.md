---
name: code-review
description: Use when the user invokes /code-review, asks to review a branch, PR, or working-tree changes, or says "review since <ref>". Two pinned reviewer models in one Herdr tab, file-based research by smaller models, author/critic rounds until both agree, one prioritised verdict.
---

# Code review — two reviewers, one verdict

Invocation: `/code-review <fixed-point> [spec path]`. Crew mechanics (`crew` on PATH, registry `local://crewit.md`, wake handling) are `skill://crewit`; read it and `skill://herdr` before the first `crew` call. This file adds only the review-specific flow and its contracts (C1 in §5, C2–C6 in §6).

## 1. Role and gate
- This session is the coordinator (crewit §1); it never reviews the diff in its own context and is the only agent that creates tabs, panes, or agents. Not in Herdr (`crew init` → `error=not_in_herdr`) → say so and stop. `no crew` is not supported (pinned models need `crew start --model`).
- Honest limit (crewit §2.4), said once: supervision is wake-based and best-effort; the no-spawn guarantee rests on the worker assignments, not on an all-agent inventory.

## 2. Pin the fixed point
Every Git command here is rule 1 read-only inspection; no `/git-approval` needed.
- `<fixed-point>` from the user; none → ask. Verify `git rev-parse <fixed-point>`.
- `DIFF_CMD`: dirty tree → `git diff $(git merge-base <fixed-point> HEAD)`; clean tree → `git diff <fixed-point>...HEAD`; `<fixed-point>` = `HEAD` → `git diff HEAD`. Empty diff → stop.
- `TOUCHED`: `$DIFF_CMD --name-only` (identical endpoints and options) → written to `<RUN_DIR>/<REV>/touched.txt` in §5; the only touched-file list used anywhere in this skill.
- `git log <fixed-point>..HEAD --oneline` for the commit list.

## 3. Spec source
1. A path the user passed. 2. A file under `docs/`, `specs/`, `.scratch/` whose name matches the branch or feature. 3. The current crewit run's plan report (`local://crewit.md` header `plan:`). 4. Else ask the user once where the spec is; "there is none" is recorded as `spec: none (user confirmed)` and the verdict's "worth it" line is judged against the commit list only.

## 4. Standards sources
- For every path in TOUCHED: every `AGENTS.md` from the repo root down to its directory, plus every file those AGENTS.md tell agents to load. Always, when present at the repo root: `CODING_STANDARDS.md`, `CONTRIBUTING.md`, `CLAUDE.md`. Always: `~/.omp/agent/skills/code-review/rules.md`. List absolute paths; precedence nearest AGENTS.md > root docs > rules.md.

## 5. Run setup
FABLE=anthropic/claude-fable-5-2
ASTRA=openai-codex/gpt-6-astra

Model routing (C8):

| job | crew role (`--thinking`) | `--model` argument |
|---|---|---|
| `<REV>-fable` | review (xhigh) | `$FABLE` (user-named exact id — crewit §7) |
| `<REV>-astra` | review (xhigh) | `$ASTRA` (user-named exact id — crewit §7) |
| `<REV>-rs-<ME>-<n>` with `role: @research` | research (high, `thinking_for` default) | none — alias `@research` (`modelRoles.research`, Sol) |
| `<REV>-rs-<ME>-<n>` with `role: @implementation` | implementation (high, `thinking_for` default) | none — alias `@implementation` (`modelRoles.implementation`, Opus) |

- Run reuse rule (C1): live run in `local://crewit.md` → reuse; else `run=r<MMDDhhmm>` (+`b`… while `~/.omp/crewit/<run>/crew.env` exists), write the registry header (crewit §2.1/§4), and `crew init <run> --registry "$(realpath local://crewit.md)" --session-id <id|unavailable> --session-path <path|unavailable>`.
- `crew tab <run> P<n> review 2` → `tab_id=<tab> number=<num> panes=<p1>,<p2>`; `REV=<run>-p<n>`; `mkdir -p <RUN_DIR>/<REV>`.
- Write `<RUN_DIR>/<REV>/touched.txt` = `$DIFF_CMD --name-only`.
- Write `<RUN_DIR>/<REV>/diff.patch` = `$DIFF_CMD` output and `<RUN_DIR>/<REV>/commits.txt` = `git log <fixed-point>..HEAD --oneline` output — the fixed diff and history workers review against.
- Snapshot (F10): write `<RUN_DIR>/<REV>/start.txt` = output of `git status --porcelain --untracked-files=all; git diff | shasum; git diff --cached | shasum; git ls-files --others --exclude-standard -z | xargs -0 shasum` (tracked and untracked content; ignored files are not covered).
- Write `<RUN_DIR>/<REV>/review.md` header (C2) with the `write` tool.
- Render bodies with the `write` tool (C1 slots; never `sed`): `~/.omp/agent/skills/code-review/assignments/reviewer-triage.md` → `<RUN_DIR>/<REV>-fable.body.md` (ME=fable, OTHER=astra) and `<RUN_DIR>/<REV>-astra.body.md` (ME=astra, OTHER=fable).
- `crew assign <run> <REV>-fable <p1> review <RUN_DIR>/<REV>-fable.body.md --model $FABLE`
- `crew assign <run> <REV>-astra <p2> review <RUN_DIR>/<REV>-astra.body.md --model $ASTRA`
- `crew start <run> <REV>-fable <p1> review --model $FABLE --thinking xhigh`
- `crew start <run> <REV>-astra <p2> review --model $ASTRA --thinking xhigh`
- `crew send <run> <REV>-fable` · `crew send <run> <REV>-astra`
- `bash {"i": "Watching <REV>-fable", "command": "crew watch <run> <REV>-fable", "async": true, "timeout": 0}` and the same for `<REV>-astra`; then `crew row <run> <REV>-fable watcher <bg id returned by that bash call>` (same for astra); one-line status naming `tab <num> «<label>» (<tab>)`; end turn.
- Inside a live crewit run the review is phase `P<n>` of that run; `crew cleanup <run>` later closes its tabs with the others.

### C1 — Run layout, namespace, slots

- Run: if the registry `local://crewit.md` has a live run (`Run:` header), reuse it — no second `crew init` (it would rename the coordinator tab and rewrite `crew.env`). Else choose `run` = `r<MMDDhhmm>` (9 chars; matches `^[a-z0-9][a-z0-9-]{0,9}$`, bin/crew L131); if `~/.omp/crewit/<run>/crew.env` already exists (another coordinator started in the same minute — `cmd_init` would overwrite it, bin/crew L143–153) append `b`, then `c`… until unused; then `crew init <run> …`.
- Invocation namespace `<REV>` = `<run>-p<n>`, where `n` is the next unused `## Phase` number in the registry (the one passed to `crew tab`). Documents live under `<RUN_DIR>/<REV>/`; every job id of the review is `<REV>-<label>`, so the Herdr agent name (= job id, bin/crew L260) carries the run slug and cannot collide with another run's agents. Lengths: run ≤10 + `-p<n>` ≤4 + `-rs-fable-1` 11 → ≤25 ≤ 32 (`valid_job`, L21). `agent_name_taken` → crewit §5.3 (pick another name, e.g. suffix `x`).
- Tabs of one review (all phase `P<n>`): `review` (2 panes, root + `split --direction right`, bin/crew L166 — side by side), `rs-fable` (≤4 panes), `rs-astra` (≤4 panes). Labels `<run>·P<n>·review`, `<run>·P<n>·rs-fable`, `<run>·P<n>·rs-astra` (≤28 chars with a 10-char run).
- Job ids: `<REV>-fable`, `<REV>-astra`, `<REV>-rs-fable-<n>`, `<REV>-rs-astra-<n>`. Reviewer labels inside documents stay `fable` / `astra`.
- Files: `<RUN_DIR>/<REV>/review.md` (C2), `<RUN_DIR>/<REV>/research-<ME>-<n>.md` (C3), `<RUN_DIR>/<REV>/touched.txt` (F11), `<RUN_DIR>/<REV>/start.txt` and `end.txt` (F10), plus crewit's own `<RUN_DIR>/<job>.body.md|.assignment.md|.report.md|.sent`.
- Skill files: `~/.omp/agent/skills/code-review/SKILL.md`, `rules.md`, `assignments/reviewer-triage.md`, `assignments/reviewer-findings.md`, `assignments/reviewer-verdict.md`, `assignments/reviewer-signoff.md`, `assignments/researcher.md`.
- Body-template slots — the complete render-time list; nothing else in a template is a slot (field placeholders inside fenced C2/C3 examples such as `<n>`, `F<m>`, `W<n>` are literal text the worker fills at runtime; the STANCE block is literal text in the template):

| slot | value | used by |
|---|---|---|
| `<RUN_DIR>` | absolute run dir from `crew init` `dir=` | all |
| `<REV>` | `<run>-p<n>` | all |
| `<ME>` | `fable` or `astra` — the reviewer this body is for | reviewer templates |
| `<OTHER>` | the other reviewer label | reviewer templates |
| `<BASELINE>` | the paths from `<RUN_DIR>/baseline.txt`, or `none` | all |
| `<FILE>` | absolute path of the research task file | researcher.md only |

- Rendering (F8): the coordinator `read`s the template and `write`s `<RUN_DIR>/<job>.body.md` with the slots replaced as text. `sed`/shell substitution is forbidden (baseline paths can hold newlines, `&`, `|`, `\`).

## 6. Waves
C6 RESULT lines drive each wake; crewit §8 wake handling applies by reference. W1 ∥; W2 panes ∥; W3→W8 strictly sequential (one writer of `review.md` per wave).

| wave | who | template | on wake |
|---|---|---|---|
| W1 triage | fable ∥ astra | reviewer-triage.md | handle wakes in arrival order; the reviewer whose W1 is accepted first is the first reviewer (C3 Coverage): its `RESEARCH:` lines → W2 at once. The other's accepted W1 → re-assign it the dedupe pass (reviewer-triage.md `DEDUPE PASS` line as TASK); its accepted `RESEARCH:` lines → W2 at once |
| W2 research | `<REV>-rs-<label>-<n>` panes | researcher.md | per reviewer with k units (k = 0 → none): `crew tab <run> P<n> rs-<label> <k>` → panes; per unit i: render researcher.md (`<FILE>` = its task file) → `<RUN_DIR>/<REV>-rs-<label>-<i>.body.md`; `crew assign <run> <REV>-rs-<label>-<i> <pane_i> <research\|implementation> <RUN_DIR>/<REV>-rs-<label>-<i>.body.md`; `crew start <run> <REV>-rs-<label>-<i> <pane_i> <research\|implementation>`; `crew send <run> <REV>-rs-<label>-<i>`; `bash {"command": "crew watch <run> <REV>-rs-<label>-<i>", "async": true, "timeout": 0}`; `crew row <run> <REV>-rs-<label>-<i> watcher <bg id>`. W3 starts when fable's `RESEARCH:` lines (W1, or its dedupe pass when second) are accepted and every unit they name reported `RESEARCH-DONE:` — plus every astra unit when astra is the first reviewer (fable relies on them, C3 Coverage) |
| W3 author | fable | reviewer-findings.md | re-assign + send astra once W3 reported, astra's `RESEARCH:` lines (W1, or its dedupe pass when second) are accepted and every research job reported `RESEARCH-DONE:` (the last of these wakes starts W4) |
| W4 critic + author | astra | reviewer-findings.md | re-assign + send fable |
| W5 critic + reply | fable | reviewer-findings.md | re-assign + send astra |
| W6 re-critique + reply + draft verdict | astra | reviewer-verdict.md | re-assign + send fable |
| W7 re-critique + reply + sign-off | fable | reviewer-signoff.md | `SIGNOFF: approved · open 0` → §8; otherwise re-assign + send astra (W8) |
| W8 final | astra | reviewer-verdict.md | `VERDICT: <v>` → §8; `VERDICT: disputed` → §8 with `crew label <run> <tab> decision-needed` |

- Re-assign = render the wave's template into `<RUN_DIR>/<job>.body.md`, `crew assign <run> <job> <pane> review <RUN_DIR>/<job>.body.md --model $FABLE|$ASTRA`, `crew send <run> <job>`, re-arm `bash {"command": "crew watch <run> <job>", "async": true, "timeout": 0}` and `crew row <run> <job> watcher <bg id>` (crewit §3 rework mechanics, same live pane).
- `status=blocked`, `report=stale|missing`, `watch=timeout`, rogue triggers: crewit §8 verbatim by reference.

### C2 — `review.md` (common review file)

Written by the coordinator (header only), then by exactly one reviewer per wave. Appending/updating is by `edit`; earlier entries are never rewritten except the lines the wave's writer owns.

```markdown
# Code review <REV> — <repo root> · <branch> · fixed point <ref> (<sha7>) → HEAD (<sha7>)
- diff: <RUN_DIR>/<REV>/diff.patch
- touched: <RUN_DIR>/<REV>/touched.txt                     (= `<DIFF_CMD> --name-only`; the one touched-file list)
- commits: <RUN_DIR>/<REV>/commits.txt
- spec: <absolute path> | none (user confirmed)
- standards: <absolute path>; …; ~/.omp/agent/skills/code-review/rules.md      (nearest AGENTS.md > repo-root docs > rules.md)
- reviewers: fable, astra (symmetric: both author, each critiques the other, both approve the verdict)
- research: <RUN_DIR>/<REV>/research-*.md

## Findings
### F1: <imperative title, ≤80 chars>
- reviewer: fable | astra
- file: <repo-relative path>:<line_start>-<line_end>      (≤10 lines; must overlap the diff)
- category: rule-violation | bug | scope | convention | nit
- rule: <absolute standards-file path>:<line> [<TAG>] | mined:R<n> | none
- evidence: research-<label>-<n>.md#Q<k> | diff | <path>:<line>
- body: <one paragraph: what, trigger, impact; neutral tone>
- fix: <one line, or one ```suggestion block with exact replacement code>
- priority: P0 | P1 | P2 | P3                                (C4 class, author-owned; the critic's `agree` endorses it)
- critic: <other label>@W<n> — agree | disagree: <reason> | duplicate-of F<m>: <reason>
- reply: <author label>@W<n> — accept | accept-with-change | defend: <reason> | dispute: <reason>
- revised: @W<n> — <which fields changed>                  (only with accept-with-change)
- status: agreed | dropped | dropped (duplicate-of F<m>) | disputed     (absent while the finding is open)

## Verdict
<C5>
```

Numbering `F<n>` is sequential across the file regardless of author (single writer per wave ⇒ no collisions). `title/body/priority/file:line_start-line_end/fix (suggestion)` reuse `~/.omp/agent/agents/reviewer.md` `<findings>`/`<output>` vocabulary.

Field ownership and transitions (F1, F3):

| line | written by | rule |
|---|---|---|
| author fields `reviewer, file, category, rule, evidence, body, fix, priority` | the author | created only in the author's first findings wave (fable W3, astra W4); changed only together with a `revised:` line |
| `critic:` | the other reviewer | one line, replaced whenever it is **stale**: the finding carries a `reply:` or `revised:` with a newer wave tag than the critic line, or has no critic line yet. `duplicate-of` is a `disagree` variant |
| `reply:` | the author | one line, replaced after each new `disagree`/`duplicate-of`. After the critic's **first** disagree: `accept` \| `accept-with-change` (+ field changes + `revised:`) \| `defend`. After the critic's **second** disagree on the same finding: only `accept` \| `dispute` |
| `revised:` | the author | only with `accept-with-change`; invalidates the current `critic:` |
| `status:` | the reviewer whose line closes the finding | `agreed`: the critic, together with `critic: … agree` (endorsing priority and fields as they stand); `dropped`: the author, with `reply: … accept`; `dropped (duplicate-of F<m>)`: the author, with `reply: … accept` to a `duplicate-of` critic (the critic folds the evidence into F<m> in its next wave if useful); `disputed`: the author, with `reply: … dispute`. No status line = open |

Closure rule: a finding is `agreed` only when its current `critic:` is `agree` and nothing newer (`reply:`/`revised:`) exists. Termination trace (both reviewers author once; W5–W8 never author):

| path | W3 | W4 | W5 | W6 | W7 | W8 |
|---|---|---|---|---|---|---|
| fable finding, agreed at once | author | critic agree → `agreed` | | | | |
| fable finding, one disagree | author | disagree#1 | reply accept → `dropped` / a-w-c+revised / defend | re-critique: agree → `agreed` \| disagree#2 | reply accept → `dropped` \| dispute → `disputed` | |
| astra finding, agreed at once | | author | critic agree → `agreed` | | | |
| astra finding, one disagree | | author | disagree#1 | reply accept → `dropped` / a-w-c+revised / defend | re-critique: agree → `agreed` \| disagree#2 | reply accept → `dropped` \| dispute → `disputed` |

Every finding is terminal by W8; W8 is needed only when astra still owes a reply or fable's sign-off is conditional (C5).

### C3 — Research task file `research-<ME>-<n>.md`

Owner by wave: the requesting reviewer writes everything above `## Response` (W1 and its dedupe pass); the research pane owns the file in W2 and appends only `## Response`; once its `RESEARCH-DONE:` is in, the file is read-only for everyone.

```markdown
# Research <ME> — unit <n>: <short unit name>
- requested-by: fable | astra
- role: @research | @implementation          (@research = Sol, default; @implementation = Opus, only for deep multi-file tracing)
- files: <repo-relative path>:<hunk line range>, …   (every path in touched.txt appears in ≥1 unit of this reviewer's W1 set)
- rules: R<n>, <TAG>, <standards path:line>, …        (what to check on this unit)

## Task
1. <question — concrete and answerable from the repo, e.g. "List every call site of `fetch_balance` (path:line); does any pass the old 2-arg shape?">
2. …

## Response
- researcher: <job id> (<resolved model>)
### Q1
- answer: <…>
- evidence: <path>:<line>, …
- confidence: 0.0–1.0
### Q2 …
### Potential issues
- <path>:<line> — <one line> — rule: <ref> | none
```

Coverage (F9/F11): each reviewer writes 1–4 units; the union of their `files:` paths equals the path set of `<RUN_DIR>/<REV>/touched.txt`; a reviewer that cannot fit the change into 4 units groups related files, never drops one. The reviewer whose W1 the coordinator accepts first is the first reviewer; its units are dispatched at once. The other, the second reviewer, then runs the dedupe pass: it deletes from its own units every question the first reviewer's units already ask and every unit left without a question, renumbering the rest 1..k (k = 0–4) — it relies on every unit of the first. No question is asked twice; the first reviewer's units alone cover touched.txt.

### C4 — Priority scheme (the user's ordering, made exact)

| priority | meaning | `rule:` field |
|---|---|---|
| P0 | breaks a written standard of THIS repository: any file on the review's standards list except `rules.md` — an `AGENTS.md` on the touched path, a file it tells agents to load, or repo-root `CODING_STANDARDS.md` / `CONTRIBUTING.md` / `CLAUDE.md` | must cite `<abs path>:<line> [<TAG>]` (`[TAG]` only when the file tags rules) |
| P1 | logic/code bug with provable impact introduced by the diff (reviewer.md `<criteria>`: provable impact, actionable, unintentional, introduced in patch, no unstated assumptions, proportionate rigor) | `none`, or the standard if one also applies |
| P2 | "the rest": a mined-but-uncodified rule from `rules.md` (`mined:R<n>`), reuse/vocabulary/structure drift (reviewer.md `<consistency>`), scope creep vs the spec (R54) | `mined:R<n>` or `none` |
| P3 | nit: non-blocking polish (comments, naming) | `none` |

Rules: priority is the class, not a severity feel; several classes → the highest. A P0 without a resolvable `file:line` in a repository standards file is not P0 — demote to P2 `mined:` or drop. Precedence: the nearest AGENTS.md on the touched path > repo-root standards docs > `rules.md`; where a repository standard endorses what `rules.md` would flag, there is no finding (base skill "The repo overrides"). The critic checks C4 consistency before writing `agree`; an inconsistent class is a `disagree: priority …`.

### C5 — `## Verdict`

Drafted by astra (W6), signed by fable (W7), finalised by astra (W8) when W8 runs. Mechanical fields are derived from statuses; the judgement is the `summary` and the `verdict` word.

```markdown
## Verdict
- verdict: merge | merge-after-fixes | rework | reject | disputed
- criticality: P0 | P1 | P2 | P3 | none          (highest priority among `agreed` findings; with any `disputed` finding: highest among agreed and disputed)
- agreed: <N> (P0 <a> · P1 <b> · P2 <c> · P3 <d>) · dropped: <M> · disputed: <K> · open: <O>
- must-fix: F<n>, …                             (every agreed P0 and P1)
- summary: ≤5 lines — is the change worth it (spec/scope vs cost and risk); what blocks it
- approved-by: astra@W6                         (draft)
- approved-by: fable@W7 | approved-by: fable@W7 conditional
- objection: fable@W7 — F<n> | verdict: <the concrete change required>     (one per item, only with `conditional`)
- resolution: astra@W8 — F<n> | verdict: applied | disputed: <reason>        (one per objection)
- approved-by: astra@W8                         (final, when W8 runs)
- disputed: F<n> — <one line each>              (only with verdict: disputed; the user decides)
```

Validity: a verdict other than `disputed` requires `open: 0`, `disputed: 0`, `approved-by: astra@W6`, and either `approved-by: fable@W7` (unconditional; then W8 only runs if astra still owes replies, and may change nothing fable approved except by those replies) or `approved-by: fable@W7 conditional` with every `objection:` answered `resolution: … applied` — fable's objection text is her approval of exactly that change; astra may not alter anything else. Any `resolution: … disputed`, any `reply: … dispute`, or any finding still open after W8 ⇒ `verdict: disputed`. The `verdict` word: `disputed` as above; else `merge` when must-fix is empty; `merge-after-fixes` when must-fix is non-empty and the summary judges the change worth keeping; `rework` when the summary judges the change not worth keeping in its current shape; `reject` when the summary judges it should not land at all. Nobody writes another reviewer's `approved-by:` line.

### C6 — RESULT lines (additive to the crewit RESULT fields; what the coordinator acts on from the report head)

- W1: `RESEARCH: <job id> <role> <absolute task file>` per unit (1–4 lines); the second reviewer's dedupe pass: 0–4 lines.
- W2: `RESEARCH-DONE: <FILE> <n questions> <m issues>`.
- W3/W4/W5: `FINDINGS: authored <n> · critiqued <n> · replied <n> · revised <n> · open <o>`.
- W6: `VERDICT-DRAFT: <verdict> <criticality> · open <o>`.
- W7: `SIGNOFF: approved · open <o>` | `SIGNOFF: conditional <k> objections · open <o>`.
- W8: `VERDICT: <verdict> <criticality>`.
- Coordinator rule: after W7 with `SIGNOFF: approved · open 0` the review is done (no W8); otherwise W8 runs.

Clarification (plan review F1): the stale predicate applies only to open findings (no `status:` line). A finding with a `status:` line is terminal: a later `reply:` (e.g. `accept` → `dropped`, `dispute` → `disputed`) does not reopen it and needs no later critic acknowledgment.

## 7. Researchers
- One crew pane per research unit, role from the task file's `role:` line (`@research` → `crew … research`, `@implementation` → `crew … implementation`); each pane's only owned path is its task file. Researchers never spawn and never write the repository.
- ≤4 units per reviewer → at most one `rs-<label>` tab per reviewer (none for 0 units). A `RESEARCH:` line naming a file outside `<RUN_DIR>/<REV>/research-<label>-*.md` or a fifth unit is a W1 acceptance failure, and in the dedupe pass so is a line naming a file the reviewer's W1 did not name: re-assign that reviewer's W1 or dedupe pass, never trim the units yourself. A dedupe-pass retry runs against the same dispatched first set.

## 8. Report to the user
- Write `<RUN_DIR>/<REV>/end.txt` with the same four commands as start.txt; a difference is an incident: report it with the differing lines and the open question who wrote (reviewer, researcher, user, or another process) — the snapshot shows a change, not its author.
- No-spawn evidence: every reviewer and researcher RESULT (standard crewit fields) and the absence of BLOCKER lines about spawning; state the limit: `crew status <run>` lists registry rows only, there is no all-agent inventory in `crew`.
- Paste `## Verdict` and a table of agreed findings (F, priority, file, rule, title); counts of dropped and disputed; disputed findings listed with both positions; name every tab `tab <num> «<label>» (<tab>)`. Do not re-rank. `disputed` → the user decides, tab label ` !`. Cleanup only on `crew cleanup <run>` by the user.

## 9. Red flags
- a reviewer or researcher pane spawning anything; two writers of review.md in one wave; a P0 without a standards-file `file:line`; the coordinator reading the diff or a research task file itself; the second reviewer's units dispatched before its dedupe pass is accepted; a verdict presented without the C5 validity conditions unless it is `disputed`; an `approved-by:` line written by anyone but its reviewer; re-ranking in §8; `crew init` twice in one session; `sed` on a template; a touched.txt path missing from every research unit; a touched-file list computed by any command other than `$DIFF_CMD --name-only`; a new finding authored after W4.
