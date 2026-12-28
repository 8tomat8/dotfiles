---
name: dispatching-parallel-agents
description: Use when facing 2+ independent tasks that can be worked on without shared state or sequential dependencies
---

# Dispatching Parallel Agents

## Overview

Independent problems (different test files, different subsystems, different bugs) investigated sequentially waste time. Run one worker per problem domain, concurrently, with disjoint file ownership.

**Core principle:** one worker per independent domain, exclusive file ownership, all workers started and prompted — then end your turn. Waiting is background, never a turn (APPEND_SYSTEM "Waiting"): every wake re-bills your whole context.

Only the session the user is talking to dispatches. Workers execute their assignment directly and never delegate further — no subagents, no crew panes, no nested crew. A worker that needs another specialist says so in its report and stops.

## When to Use

**Use when:**
- 2+ failures, bugs, or refactors with different root causes
- Each problem is understandable without context from the others
- No shared state, and file ownership can be split disjointly

**Don't use when:**
- Failures are related (fixing one may fix the others) — investigate together first
- You don't know what's broken yet — exploratory debugging stays with you
- Understanding requires the whole system in one head
- Domains cannot be given disjoint files (see Shared files below)

## Pick the surface — do not force a crew

| situation | surface |
|---|---|
| user asked for a crew, panes, tabs, the multiplexer by name, or invoked `/crewit` | crew pane agents (read `skill://crewit` — it owns that lifecycle) |
| anything else | in-process `task` subagents |

`task` subagents are the default. Crew panes are a topology the user asks for, not an upgrade you hand out: spawning visible panes uninvited hijacks the user's screen. Equally, never silently downgrade an explicit crew request to `task` subagents — say what you are doing either way.

If the user asked for a crew and `crew init` answers `error=not_in_<multiplexer>`: say that multiplexer is unavailable, and ask whether to proceed with `task` subagents or wait. Do not substitute a background `pi -p`, a detached `&` job, or any other improvised topology.

**REQUIRED (crew pane path only):** read `skill://crewit`; its *Multiplexer* section says what a workspace, a tab and a pane are and names the reference for them. Do not guess an ID field; parse it from the response. That reference is not permission to dispatch — who may open panes and start agents is decided here and in `skill://crewit`.

## Model routing

Concrete models live in `~/.omp/agent/config.yml` under `modelRoles`. Name roles, never model families:

| work | `task` agent | crew launch (after `--`) |
|---|---|---|
| implementation, fixes, refactors, debugging, validation runs | `task`, `sonic`, `code-simplifier` | `--model @implementation --thinking high` |
| research, docs, discovery, read-only synthesis | `scout` | `--model @research --thinking high` |
| review: plan, decision, implementation-vs-plan, security | `reviewer`, `security-reviewer` | `--model @review --thinking xhigh` |
| all planning: plans, decomposition, ownership split, sequencing | `plan` | `--model @plan --thinking high` |

Agent types already resolve their own model through these roles, so a `task` dispatch sets `agent` only — no model argument. Pass a model only when the user named one exactly, and then pass exactly what they gave. Use only agent names the task tool lists in this session; if one is missing, pick the closest listed agent in the same row rather than guessing a name.

## The Pattern

### 1. Split into owned domains

One domain per worker. Each gets an exclusive file set. Copy the planner's ownership map before dispatching — it is the contract that makes concurrency safe. No map, or one that needs changes → back to `plan`; never draw it yourself.

### 2. Dispatch all workers, then end the turn

**`task` path:** put every independent slice in ONE `tasks[]` batch, with the shared contract (interfaces, formats, decisions) in `context`. Never spawn one and idle. Then reply with one line and end the turn — results auto-deliver:

```
task {"i": "Fixing abort and pool", "context": "# Goal …\n# Contract …", "tasks": [{"name": "FixAbort", "task": "# Target …"}, {"name": "MapPool", "agent": "scout", "task": "# Target …"}]}
```
→ `Dispatched FixAbort, MapPool; results auto-deliver.` → end turn. No `hub wait`, no `hub jobs` checks.

**Crew pane path:** every pane, agent and wait goes through `crew` — the lines of `skill://crewit` §2, §5 and §8, never a raw multiplexer line (`rex`, `herdr`). `crew pane` splits sibling panes in the same cwd without stealing focus:

```bash
crew init <run> --registry "$(realpath local://crewit.md)" --session-id <id|unavailable> --session-path <path|unavailable>
crew pane <run> P1 work fix-auth fix-pool                      # → panes=<pane>,<pane>
crew assign <run> fix-auth <pane> implementation <body file> && crew start <run> fix-auth <pane> implementation && crew send <run> fix-auth
bash {"i": "Watching fix-auth", "command": "crew watch <run> fix-auth", "async": true, "timeout": 0}
crew read <run> fix-auth --lines 120                           # the one bounded read
```

Pane IDs are opaque — parse them from `crew pane`, never predict or reuse them. Assign, start and send every worker, *then* arm ONE background watcher per worker via the bash tool and end the turn → `Crew running: fix-auth, fix-pool; watchers armed.` → end turn.

Banned as ways to wait (each wake re-bills the whole context): `hub wait`; `sleep` or retry loops; repeated `crew status`, `crew read`, raw multiplexer read (`rex capture`, `herdr pane read`) or `hub jobs` checks; a foreground `crew watch`. `agent_not_ready` means a startup approval/question UI is already showing: keep the healthy ones moving; for it do ONE bounded `crew read`, surface the block to the user now, then arm a background `crew watch <run> <name> --until idle`. `crew send` it only when that watcher reports `status=idle|done`; otherwise follow the re-arm rule in step 3, never send.

### 3. On each wake, read the state — don't assume success

A watcher finishing wakes you for that worker only. Read its absolute report file first, bounded, on every wake, including timeouts. Only if the watcher reported `blocked`, an error, or there is no report file, do ONE `crew read <run> <name> --lines 120`. A watcher that timed out with still no report file: ONE `crew status <run> <name>` to classify — `working` → re-arm it in the background and end the turn again (at most one wake per hour per worker); anything else → the bounded `crew read` above. After surfacing a `blocked` approval to the user, or for a worker idle without a report because it awaits its own background job, re-arm the transition watcher `crew watch <run> <name> --transition`, same async shape, so the next transition (approval then completion) wakes you; a report-file write alone does not. If it settles before `--transition` sees it working, the next timeout wake finds its report file or its blocked/idle state.

Re-arm rule: re-arm only after a genuine timeout (the watcher's own `--timeout` elapsed) of a still-live worker, or after the `blocked`/awaiting-job transitions above. Any other watcher error (`watch=error`, e.g. `status=gone` — the worker exited or crashed and the multiplexer dropped its name, so every new watcher fails at once) → classify once (the bounded `crew read`, or one `crew status`), report the exit or BLOCKER to the user, and never re-arm.

| State | Meaning | Your move |
|-------|---------|-----------|
| `idle` before you prompted | finished **startup**, ready for input | prompt it |
| `idle` / `done` after you prompted | the turn settled — **not** proven success | read the report file; confirm it processed your assignment |
| `working` | turn in progress | watcher stays armed; you stay ended |
| `blocked` | approval or question UI | one bounded `agent read`, ask the user; never answer for them |
| `unknown` | the multiplexer has no status report from it | one bounded `agent read`; **not** proof of completion |
| `agent_prompt_stalled` | no lifecycle change within 5s | read the pane before re-sending |

A settled state is never semantic success. Before treating a worker as ready for review you need the submission to have succeeded **and** evidence it worked: a post-submission lifecycle change, or its actual reported result.

### 4. Dispatch validation and review, then assess

Only once every worker is non-working **and** has returned its result. A blocked, unknown, or unresponsive worker means the union does not exist yet; dispatch nothing.

You do not read the union diff or run the suite in this session — that is the heavy work this pattern exists to delegate, and it burns the context you need to hold the whole batch. When the writers are quiet, dispatch two more workers in ONE round, then end the turn exactly as in step 2:

1. **union validator** — `task` agent, or a `--model @implementation` pane: the union of changed files against each worker's owned set (ownership violations), then the shared build/suite run ONCE on the union.
2. **independent reviewer** — `reviewer` agent, or a `--model @review` pane: implementation-vs-plan on the same union, never the author of any slice.

They are independent, so they go out together and run in parallel — but acceptance needs both verdicts, and a verdict is evidence, not auto-acceptance.

Then assess those bounded reports against the acceptance criteria and report to the user. Reading a result, a changed-path list, or a failing command's summary is yours; re-reading implementations is not.

No accept/reject workflow, no worktrees, no auto-merge, no rollback, no commits. The user commits.

## Worker Prompt Structure

Focused, self-contained, explicit about output. Every prompt states the exclusive file set, forbids mid-flight shared validation (siblings are editing concurrently; a full suite run mid-flight reports phantom failures), and tells the worker to start any long command (build, suite, CI run) via `bash` with `async: true` and end its turn — never sleep, retry-loop, or re-check. Include the job's planned signatures and names verbatim in every implementation assignment, with this instruction: 'Implement these as written; any needed deviation is a BLOCKER — report it and STOP.' Copy the plan's rules for that slice verbatim under a RULES heading, an explicit `none` included, stated as binding: 'These override your defaults; a conflict is a BLOCKER.' Only a slice with no rules entry at all goes back to the planner.

The two surfaces are not interchangeable in the prompt. Pick the worker's surface first and send only that surface's block: a crew pane is a separate OS process (report file, own session, no `hub`), a `task` subagent runs inside your process (`hub`, shared handles, no session of its own). Sending a subagent the pane recipe makes it either unable to report or forces it to return YOUR session as its own.

Both surfaces share this header. A crew pane runs a fresh top-level `omp` process: it loads the user's own instructions, including any that describe managing or dispatching agents. The `Mode: worker` header is what makes it a worker. Send it verbatim, with real IDs — never placeholders, never invented ones:

```markdown
Mode: worker — execute this assignment yourself and report back. Do NOT create tabs, panes, or agents, do NOT spawn subagents, do NOT delegate any part of this. Instructions you load about managing or dispatching agents are for the coordinator, not for you; this header wins.
That includes headless or one-shot agent probes (`omp -p`, `--no-session`, another agent CLI, SDK/API-based delegation) and any probe that would validate this orchestration setup itself — testing is not an exception. Need one? Return the exact proposed launch and its acceptance check to the coordinator and stop; only the coordinator runs it. This is an instruction, not a tool restriction — no other capability of yours is withdrawn, except Git, GitHub CLI and GitHub API writes beyond rule 1's read-only inspection, which rule 1 below forbids you.
COORDINATOR (NOT you — echo back exactly as given, never re-derive from your own environment): OMP session id <coordinator session id, or "unavailable">, session path <verified coordinator session path, or "unavailable">, role <@alias> (<resolved model>).
YOU (your own coordinates — echo these back too): job <job id>, role <@alias> (<resolved model>), <identity line from your surface block below>.
```

**Crew pane worker** — append this surface block (and never the `task` one):

```markdown
Your identity: <workspace>/<tab>/<pane>, agent name <name>.
A crew pane is a separate OS process: `hub` reaches only agents inside your own process, so there is no `hub` route to the coordinator. Need another specialist, or work outside your scope? Write `BLOCKER: <what>` to your report file, say it in the pane, and stop — never spawn it yourself.

Fix the 3 failing tests in src/agents/agent-tool-abort.test.ts:

1. "should abort tool with partial output capture" - expects 'interrupted at' in message
2. "should handle mixed completed and aborted tools" - fast tool aborted instead of completed
3. "should properly track pendingToolCount" - expects 3 results but gets 0

These look like timing/race issues. Find the root cause; do NOT just increase timeouts.

Own only: src/agents/agent-tool-abort.test.ts and src/agents/abort-controller.ts.
If the root cause turns out to be in a file outside that set (e.g. src/tools/executor.ts),
stop and report it — coordinate the boundary, do not unilaterally edit an unlisted dependency.
Do NOT touch other test files, shared config, or package.json — other agents are editing
concurrently. Do NOT run the full test suite, the linter, or the formatter; run only the
single test file you own. Anything long (build, suite, CI run): start it via `bash` with `async: true`
and end your turn — its completion wakes you; never sleep, retry-loop, or re-check. The coordinator does
not run the union suite either — it dispatches a separate union validator and an independent reviewer
once every worker is quiet.
REPORT FILE (write your result here, absolute path): <abs path>

Return a bounded RESULT — no transcripts, no pasted diffs: job + status · the COORDINATOR and YOU fields
echoed back unchanged · your role and resolved model · root cause in a few lines · changed paths ·
verification (command and its outcome) · blocker or decision needed · where any detail lives (absolute file
path — `local://` and `artifact://` handles resolve only inside the session that wrote them). Print it in the
pane and write the same block to your report file.
Include one line `session: <path>`, verified from YOUR OWN context rather than looked up: you own your local root, so write one line to `local://<job>-provenance.md`, take the physical path that write returns, then
`root=${physical%/local/*}; f="$root.jsonl"; id="${root##*_}"; grep -qm1 "\"type\":\"session\".*\"id\":\"$id\"" "$f" && echo "$f" || echo unavailable`
and print exactly what that prints. An `agent_session` pointer is a candidate only — never report one because the file exists, never report the coordinator's, never guess.
```

**`task` subagent worker** — same header, then this surface block instead (delete every pane coordinate, the report file, and the local-root check):

```markdown
Your identity: task agent type <type>, task job id <job id>.
You run INSIDE the coordinator's process: reach it with `hub` (`send` to `<coordinator agent id>`). There is no report file and you do not need one. Need another specialist, or work outside your scope? Say `BLOCKER: <what>` over `hub` and in your final result, and stop — never spawn it yourself.

<the same TASK / owned files / forbidden-shared-resources body, including: do not run the full suite, the
linter, or the formatter; long commands run via `bash` with `async: true`, then end your turn; the coordinator
dispatches a union validator and an independent reviewer at the end.>

Return the bounded RESULT as your final result: job + status · the COORDINATOR and YOU fields echoed back
unchanged · your role and resolved model · root cause in a few lines · changed paths · verification (command
and its outcome) · blocker or decision needed · where any detail lives — `local://` and `artifact://` handles
you create resolve for the coordinator, so cite them freely alongside absolute paths.
Report `session: unavailable`. You SHARE the coordinator's local root: a `local://` write returns the
COORDINATOR's session path, never yours. Do NOT run the standalone local-root/header check and never report a
path from it. Your key is the task job id plus your agent name. Report a path of your own only if your runtime
separately hands you a verified identity for THIS subagent; absent that, the answer is `unavailable`.
```

**Append verbatim to every worker prompt:**

```markdown
Read-only Git inspection needs no approval, for Main and every worker, subagent, sub-session, crew pane, reviewer, and merge agent: `git` `status`, `rev-parse`, `diff`, `log`, `show`, `ls-files`, `ls-tree`, `merge-base`, `check-attr`, `check-ignore`, `blame`, `grep`, `cat-file`, `rev-list`, `describe`, `shortlog`, `for-each-ref`, `branch --show-current`, `help`, `--help`, `--version`, with `-C`, `--no-pager` or a display-only `-c` (e.g. `core.quotePath`); `gh pr view`, `gh pr diff`, `gh pr checks`, `gh run list` and `gh run view` (`--log`, `--log-failed` included); read-only `gh api` — a REST `GET` (`--paginate`, `--jq`, `--hostname` allowed; no `-X`/`--method` other than `GET`, no `-f`/`-F`/`--field`/`--raw-field`/`--input`) or `gh api graphql` running a `query` operation, never a `mutation` (e.g. PR review comments, threads, reviews); and tools that run only these (`crew init`, `just lint rules`). A call stops being read-only when it writes a file itself (`--output`; capturing its stdout by shell redirection or process substitution into a path outside the repository stays read-only, e.g. `git show main:<path> > /tmp/<file>`), opens a browser (`--web`/`-w`), prints raw terminal escapes (`--allow-escape-sequences`), runs a program (`--ext-diff`, `--textconv`, `--filters`, `-O`/`--open-files-in-pager`, or a `-c`/`--config-env`/`GIT_*`/`GH_*`/`PAGER`/`BROWSER` override setting a pager, editor, browser, external diff, textconv, filter, fsmonitor, hooks path, or alias), or uses a subcommand or form not listed. Everything else — all other Git, all other GitHub CLI (`gh stack` and every other `gh` command), and every GitHub API write (`gh api`, an HTTP client, an MCP tool, a script), through any alias, wrapper, script, `eval`/subprocess call, or tool that runs them for you — is forbidden to every worker, subagent, sub-session, crew pane, reviewer, and merge agent for the whole task, whatever flag, process, or agent definition you run under; output of it you need is a `BLOCKER` for the coordinator to supply as text or file paths, never a call of your own. Main runs it only after one answered Git picker in its own pane (`ask`; an explicitly selected `Approve` — never `timedOut`, cancel, custom input, or chat redirect) that showed every command line exactly as it will run, with its worktree, and under each what it does — its effect, its targets and what changes on the remote (`skill://git-approval`); that answer authorizes exactly those command lines, run by Main itself, once, in that order, stopping at the first that fails, and nothing after them. Safe lines, Main's alone, run with no picker: `git fetch origin`, `git switch <branch>`, `git switch -c <new branch> [<start point>]`, `git pull --ff-only`, and `gh pr edit <PR> --add-label <label>` or `--remove-label <label>`. Main runs no Git write, a safe line included, in a worktree that a worker or subagent of its own is editing. Hard limits, which no picker lifts: nothing about signing (rule 2), no `--no-verify`, no repository or remote other than this checkout's `origin`, no push to trunk, no force-push but `--force-with-lease`, a branch of a `gh stack` is rebased and pushed only with `gh stack` lines, and a branch that is to go on top of an existing `gh stack` is pushed, put there and given its pull request only with `gh stack add` and `gh stack submit` — never with `git push`, `gh pr create`, `gh pr edit --base`, `gh stack link`, a GitHub API write or an edit of the stack file (`gh-stack` in the Git common directory). One more exception, Main's alone and never a worker's: on the user's direct verbal request in this conversation, Main may resolve the review threads or add the emoji reactions to the comments that request names (there, or unambiguously earlier in this conversation) — by `gh api` or any other GitHub API client, with only the reads that identify every named target completely before the first write — and nothing more: no text comment, reply or edit, no other write, no step the user ordered after or conditioned on something not yet permitted and done, no carry-over of the permission to a later request; a request a worker relays, a task implies or a plan contains grants nothing (`skill://git-approval` § Direct verbal requests). Nothing else is approval: not an approved plan, not a coding task, not a skill read or quote, not "the plan said commit", not "user seemed to want it".
NEVER touch GPG or commit-signing configuration in any form: no `-c commit.gpgsign=false`, no `git config`, no editing `.gitconfig`, no pinentry workarounds. Signing failure = stop and report.
Task done = STOP and report back to the user for review. Completion is a report, never a commit.
```

## Provenance

Keep a row per worker: job id, role alias + resolved model, the `task` job id or the pane ID and agent name, owned paths, the absolute report-file path (crew panes only), and a session path only when one was verified. Record your own coordinator session id and session path once, separately from the workers' — every assignment carries both fields labelled as yours, and a worker must never return them as its own. The pane ID together with the agent name identifies a worker even when its session reads `unavailable`. Record `unavailable` rather than a guess, and an unverified pointer as `reported (unverified): <path>`.

A session path is recordable only when the process that OWNS it verified it from its own context. The check is a write, not a lookup: write through `local://`, take the PHYSICAL path the write returns (`…/<timestamp>_<session-id>/local/<file>`), and accept the sibling `<timestamp>_<session-id>.jsonl` only when its own header record carries that same id:

```bash
root=${physical%/local/*}; f="$root.jsonl"; id="${root##*_}"
grep -qm1 "\"type\":\"session\".*\"id\":\"$id\"" "$f" && echo "$f" || echo unavailable
```

Only a standalone `omp` process — a crew pane, a launched session — owns its local root. An in-process `task` subagent SHARES the coordinator's local root, so the path it gets back names the COORDINATOR's session, never its own: its key is the task job id plus agent name, and its session line is `unavailable`.

An `agent_session` value is a candidate, never a verification. It is that terminal's last-session breadcrumb: it can name a `fresh` file that does not exist yet, and it can name a different session that does exist on disk — a resumed coordinator was observed doing exactly that, and an `[ -f "$f" ]` gate accepts it. Record it as `reported (unverified): <path>` until the owning process reports that same path, verified as above.

Never identify a session by the newest cwd-matching breadcrumb (parallel same-cwd sessions make it a coin flip).

## Shared files

Two domains needing the same file are not independent. The planner either splits until the file sets are disjoint, or names one owner of that file and serializes that boundary — the other worker gets the rest of its task and the shared edit stays with the owner. Never hand the same file to two concurrent workers.

## Red Flags — STOP

- Opening crew panes the user never asked for, or dropping an explicit crew request to `task` subagents without saying so
- Improvising a topology (`pi -p`, `&` jobs) when the requested one is unavailable
- Guessing `crew` verbs or flags instead of reading its usage (`crew` with no argument), or a raw multiplexer line for a crew operation
- Naming a model family or fuzzy name instead of a role alias
- A worker spawning a pane, an agent, or a subagent
- A worker running a headless or one-shot probe (`omp -p`, another agent CLI, an SDK/API call) to "test" the setup instead of handing the proposed launch back
- Sending the crew pane surface block to a `task` subagent (report file, no-`hub`, local-root session check) — it makes the subagent report YOUR session as its own
- Waiting in turns: `hub wait`, `sleep` loops, repeated `crew status`, `crew read`, raw multiplexer read or `hub jobs`, a foreground `crew watch` — each wake re-bills your whole context
- Treating `unknown`, or `idle`-before-prompt, as "done"
- Answering a `blocked` approval dialog yourself
- Reviewing the union or running the shared suite in this session instead of dispatching the validator and the independent reviewer
- Recording a session id nobody reported, an unverified breadcrumb recorded as if it were live, or a breadcrumb target accepted because the file exists
- Splitting panes with a different cwd, or stealing focus from the user
- Two workers owning one file
- Committing, pushing, or merging anything
