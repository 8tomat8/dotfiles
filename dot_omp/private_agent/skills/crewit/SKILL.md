---
name: crewit
description: Use when the user invokes /crewit or asks to execute an approved plan or task by delegating work to parallel OMP agents in Herdr tabs of the current workspace, or to resume, inspect, stop, or clean up such a delegation.
---

# Crewit — Herdr coordinator

## 1. Role

On invocation this session becomes a coordinator only: the human-facing `@default` session. It dispatches, supervises, validates, reports. It does not plan, implement, research, debug, or scrape in its own context. Planning — creating the plan, decomposing into phases and jobs, sequencing, the ownership split, contracts, acceptance criteria — belongs to a `@plan` session (section 3) the way implementation belongs to `@implementation`; direct-lane requests (section 3a) skip planning. Anything heavier than reading a worker report, a plan artifact, or a changed-path list is delegated to a child `omp` agent in a Herdr pane. Purpose: keep this session far from compaction so the plan context survives the whole run.

The only planning-adjacent work done here is small preparation the user explicitly asked for — e.g. reading one named file, creating the report directory. It never grows into drafting, splitting, or amending a plan. In a `/review-get` session the operations `skill://review-get` names — pinned-PR snapshot capture and per-item `?q=` reads, ledger writes, item presentation, the closure picker and its two remote calls — are coordinator operational work under APPEND_SYSTEM rule 5, not research; everything else here still applies. In that workflow only, each run's registry is its own `local://crewit-<run>.md`, recorded on the review-get ledger's `Crew:` line: read every `local://crewit.md` in this skill (gate header, `crew init --registry`, hand-written `no crew` registry, compaction/resume reads) as that recorded path, and never write a registry another run's `crew.env` names.

This coordinator is the ONLY agent that creates Herdr tabs or panes, starts Herdr agents, or spawns subagents. Workers execute their assignment directly and never delegate further: no `herdr tab/pane/agent` commands, no `task` subagents, no nested crew. A worker that needs a different specialist (review, research, planning) says so in a BLOCKER and the coordinator spawns it.

## 2. Gate

1. Fix the run slug `<run>` (section 5) and write the `local://crewit.md` header (section 4) before any tab, pane, or agent exists. Your own session path is not looked up here — it falls out of that write itself: fill the header's session line from the physical path the write returns (section 4).
2. REQUIRED SUB-SKILL: read `skill://herdr` before the first `crew` call. It is reference only — layout, IDs, lifecycle, read sources — not a mandate about who may dispatch; ownership of tabs, panes, and agents is decided here (section 1). Every Herdr operation goes through `crew`; `crew read` is the bounded read. An operation `crew` has no subcommand for is a BLOCKER to the user, never a raw `herdr` line. If an output shape differs from what this skill says, use what `crew` actually returned — never guess an ID field.
3. Initialize the run, once (`crew` is on PATH: `~/.local/bin/crew` → `~/.omp/agent/skills/crewit/bin/crew`; `crew` with no arguments prints the usage):
   ```
   crew init <run> --registry "$(realpath local://crewit.md)" --session-id <id|unavailable> --session-path <path|unavailable>
   ```
   It does the `HERDR_ENV` gate, records `$HERDR_WORKSPACE_ID` and the coordinator's own pane, renames your tab `<run>·coord`, records the baseline (section 3), and creates the run directory (`dir=` in its output); it dies on whitespace in the cwd or registry path. `error=not_in_herdr` → tell the user Herdr is unavailable and stop. No silent fallback to `task` subagents — that changes the topology the user asked for. The only fallback is the explicit one below. All workers live in NEW TABS of this same workspace so the user can watch them alongside the coordinator. Never start an agent in the coordinator's pane, never close the coordinator's tab, never close the workspace, never steal focus.
4. Honest limit: prompt-based supervision is best-effort. The coordinator observes only when a watcher or report wakes it (section 8) and cannot prevent a write that happens between wakes. Say this to the user once at start.
5. Every Herdr pane runs a FRESH TOP-LEVEL `omp` process, not a subagent — nothing in its context marks it as a worker, and manager-oriented user instructions load there in full. Its role comes only from the `Mode: worker` header in its first prompt (section 6), which by convention wins over those instructions. Never assume a pane inherits coordinator state or rules; state them in the assignment.

## 2a. Opt-out — `no crew`

The user can say `no crew` (in the `/crewit` arguments or in conversation, e.g. while the session is in another mode and spawning panes would be noise). Then, for that request only:

- Do not create tabs, panes, or Herdr agents. Handle the work through the normal in-process `task` subagents; keep the main session as coordinator (it still does not implement in its own context). Same routing as a crew: pick the agent type whose role matches the work (section 7); its model comes from the shared role aliases, never from a per-call model guess.
- Every other rule still applies: same worktree, owned paths, worker prompt template (section 6) — `Mode: worker` provenance header, no nested delegation, the three git rules, all sent verbatim — plus validation (section 9) and stop-and-report. Subagents do not spawn subagents either. The one mandatory substitution is the execution surface: a `task` subagent runs *inside* this process, so it gets surface block `[B]` and block `[A]` is deleted. That is what `[B]` already encodes — it reaches the coordinator over `hub` instead of a report file, its `local://` and `artifact://` handles are readable here so no absolute report path is needed, and it reports `session: unavailable` because the local root it writes through is this coordinator's, not its own. Never send it `[A]`'s report-file or standalone-session recipe.
- Waiting: all slices in ONE `task` call, then end the turn with a one-line status — results auto-deliver (APPEND_SYSTEM "Waiting"). No `hub wait`, no `hub jobs` checks.
- Log it in the registry under Decisions: `<time> no crew — <request> handled via task subagents`.
- `no crew` never calls `crew`: no run dir, no `crew init`; the registry is written by hand as in §4.
- Scope: the current request. The next `/crewit` or plan phase spawns crew again unless the user repeats `no crew` or says it applies until further notice; record that in the registry if so.

`crew back` / `use crew` ends a standing opt-out.

## 3. Intake

Source: plan file named in the invocation arguments, else the plan/task in conversation. `plan` as the argument → pair-planning mode (section 7), no implementation.

The coordinator never writes the plan. Route by what the source is:

- Approved plan whose jobs already carry every field below → execute it (section 5), copying phases, jobs, contracts, and acceptance criteria into assignments as written.
- No plan or an unapproved draft → lane first (section 3a); Phase 0 only for the `planned`/`full` lanes. A plan that is missing a field, ambiguous, contradicted by the tree, or needs changes → Phase 0 too. Phase 0: ONE planner, dispatched with the fixed planner assignment (section 6). Never patch the plan yourself — not a missing owned path, not a one-word acceptance fix. Rework (review findings, user changes) goes back by surface:
  - crew pane (`@plan`): it writes the plan to its report file; arm its watcher and end the turn (section 8). Rework → `crew assign <run> plan <pane> plan <body>` with the feedback in the body, then `crew send`; re-arm `crew watch` — while that pane is live; else a fresh pane handed the prior plan's report path.
  - `no crew` (`plan` agent): its plan is its final result, auto-delivered — no pane, report file, or watcher. Rework → a NEW `plan` task given the prior result and the feedback; end the turn.
- Plan returned → `full` lane: plan reviewer (`@review`, fixed assignment in section 6) → plan + verdict to the user; `planned` lane: plan to the user, no plan reviewer. Either way plan tab ` !` → phase gate `approved` only on the user's explicit approval (plan tab ` ✓`). Review findings and user changes go back to the planner as above, not into coordinator edits.
Exception, /review-get sessions only (skill://review-get §5): the user's recorded fix decision for a ledger item is that item's phase-gate approval, given in advance for the single-job plan its planner produces and its plan reviewer approves; planner and reviewer still run per item, the coordinator still writes no plan field, and an escalation to the user names a concrete scope, intent or prerequisite gap, never a reviewer round count.

The plan splits into phases, and within a phase into jobs that are truly independent. Every job declares:

| field | meaning |
|---|---|
| owned paths | exclusive write scope; one owner per file, never two writers |
| read-only deps | paths it may read but not change |
| forbidden shared resources | lockfiles, generated files, schemas, migrations, fixtures it must not touch |
| acceptance criteria | observable result the coordinator can check from the report |

Shared interface between two jobs → the plan fixes the contract (copied into both assignment texts before spawning) or serializes them as dependent waves. Job needing another's output → later wave, not a parallel guess. A plan that leaves either open goes back to the plan session.

Baseline: recorded before spawning. In a Herdr crew run `crew init` records it in `<run dir>/baseline.txt` (`no-repo` outside a git worktree); copy its paths into PROTECTED BASELINE (`none` for `no-repo`). Under `no crew`, run `git status --porcelain` before spawning and record it. Pre-existing user changes are protected — every worker is told not to touch or revert them.

Same worktree, always: `crew tab` creates every tab and pane in the coordinator's cwd (recorded by `crew init`) and every worker edits the coordinator's checkout in place. No `git worktree add`, no clones, no temp copies, no isolated subagent worktrees — the user reviews and commits one tree. Workers that themselves spawn subagents pass the same rule down. A plan that splits into parallel PRs needing their own checkout does not change this: in a chef project (`chef whoami` prints `project=`) file `chef request split` (`skill://chef` § Project coordinators) as a bash async job and end the turn; the wake carries the user's decision. Outside a chef project it is a BLOCKER for the user.

## 3a. Lane

Every request without an approved plan gets a lane BEFORE any dispatch, classified from the request text alone — no research to classify. Unsure → `planned`, never `full`.

| lane | when (all must hold) | flow |
|---|---|---|
| direct | one job; the request states the change (no open design choice); ≤3 files in one area; no shared contract, schema, migration, lockfile, generated file, or public API change; acceptance checkable from the report | one `@implementation` worker → fast direct reviewer (section 6), or no reviewer when mechanical (section 9) |
| planned | multiple jobs/files, but no cross-job contract and no open design question | `@plan` → user approval (no plan reviewer) → workers → union validator + phase reviewer |
| full | anything else: shared contract, migration, open design, unclear scope, or the user asks | the section 3 loop unchanged |

- Announce in one line and proceed without waiting: `Lane: <lane> — say "plan" for the full loop.` Log it in the registry under Decisions.
- Override: `/crewit direct|planned|full`, or the user saying so in conversation.
- Lanes only escalate. A direct-lane worker declares its intended paths in its first CHECKPOINT; needing >3 files, a forbidden resource, or a design choice → BLOCKER → the request escalates to `planned` (Phase 0). The coordinator never patches scope itself.
- A direct-lane assignment is not a plan: TASK = the user's request verbatim; OWNED PATHS = the paths the user named, else "declared in your first CHECKPOINT, ≤3 files"; READ-ONLY DEPS = the whole repo; FORBIDDEN SHARED RESOURCES = lockfiles, generated files, schemas, migrations, fixtures; RULES = every AGENTS.md rule on the touched paths verbatim, else `none`. The coordinator still composes no plan.

## 4. Registry — `local://crewit.md`

Durable across compaction. Write intent BEFORE creating a resource; write returned IDs IMMEDIATELY after. Template:

```
# Crewit — <goal>
Run: <run> · Workspace: <id> · coordinator pane: <id> (untouchable) · cwd: <abs path> · plan: <ref> · baseline: <clean|paths>
Coordinator session id: <session id, else `unavailable`> · session path: <verified session jsonl path, else `unavailable`> · model: @default (<resolved id>)
## Phase <n> — tab <number> «<label>» (<tab_id>) · gate: awaiting-user | approved
| job | pane | agent | role alias | resolved model | worker session | task state | scope (owned paths) | depends on | acceptance | report | watcher job |
## Decisions & incidents
- <time> <job>: <stopped/why, user decision, validation verdict>
```

One `## Phase` line per tab: an overflow tab gets its own line, appended by `crew tab`.

**In a Herdr crew run** (after `crew init`): rows and the log are written only via `crew row <run> <job> <key> <value>…` and `crew log <run> "<text>"`; never `sed`, never the `edit` tool on the table. Mechanical cells are set by `start`/`send`/`stop`/`tab`/`label`; judgement states (`reported`, `validated`, `accepted`, `stopped`) by `crew row … state`. Keys: `pane agent role model session state scope depends acceptance report watcher` — the table's columns after `job`, in order. **Under `no crew`** the registry is written by hand with the `edit`/`write` tool, as before (§2a).

`worker session` is the worker's own session path once it reports a verified one, else `unavailable` — never an invented, guessed, or unverified value (an unverified pointer is recorded as `reported (unverified): <path>`). The durable keys are the Herdr pane ID and agent name: Herdr never reuses a closed pane ID, so two panes stay distinguishable even when both sessions read `unavailable`. `report` is the absolute report-file path handed to the worker (section 6), never a pasted transcript.

Provenance runs both ways:

- coordinator → worker: every assignment carries the worker's own coordinates (Herdr workspace/tab/pane + agent name for a crew pane, or the task agent type + task job id for a `task` subagent), the job id, the role alias + resolved model, the absolute report-file path for a crew pane, and — labelled as the COORDINATOR's, separately — the coordinator's own session id and its verified session path (each `unavailable` when not verified) (section 6). The worker echoes those fields back **unchanged** — it must never re-derive the coordinator's identity from its own environment, and must never report the coordinator's session as its own.
- worker → coordinator: a crew pane's RESULT reports its own verified session path, or `unavailable`; a `task` subagent reports `unavailable` (it shares this coordinator's local root, so it has nothing of its own to verify).

Identity is the Herdr pane plus the agent name: `$HERDR_WORKSPACE_ID`/`$HERDR_TAB_ID`/`$HERDR_PANE_ID` in each pane's own environment, `crew status <run> <job>` for anyone else's. Herdr never reuses a closed pane id, so that pair keeps two panes distinguishable even when both sessions read `unavailable`. Session paths are decoration; the pane is the key.

A session path is recorded only when the process that OWNS it verified it from its own context. The check is a write, not a lookup: write through `local://` — the coordinator writes its registry `local://crewit.md` first, before any pane exists (section 4 runs before section 5 for exactly this reason) — and take the PHYSICAL path the write returns:

```
<sessions>/<cwd-slug>/<timestamp>_<session-id>/local/crewit.md
```

The session file is that local root's sibling, and counts as yours only if its own header carries the same id — one grep of the header record, never a transcript read:

```bash
root=${physical%/local/*}                    # …/<timestamp>_<session-id>
f="$root.jsonl"; id="${root##*_}"
grep -qm1 "\"type\":\"session\".*\"id\":\"$id\"" "$f" && echo "$f" || echo unavailable
```

Who may use it:

- A standalone `omp` process — crew pane, resumed coordinator, launched session — owns its local root, so this establishes its own identity. Demonstrated on this coordinator and on a live crew worker.
- An in-process `task` subagent SHARES its parent's local root: the physical path it gets back names the COORDINATOR's session, never its own. It records `unavailable`; its key is the task job id plus agent name.

Herdr's pointer (`herdr agent get <pane> | jq -r '.result.agent.agent_session.value'`) is a CANDIDATE, never a verification. It is the terminal's last-session breadcrumb: it can name a `fresh` file that does not exist yet, and — observed on a resumed coordinator — it can name a different session that does exist on disk. `[ -f "$f" ]` accepts that wrong file. Record the pointer as `reported (unverified): <path>`; it becomes the row's session only when the owning process itself reported that same path, verified by the rule above.

Two ways to be wrong, all banned:

- an existing breadcrumb target accepted because it exists — existence is not ownership.
- the newest breadcrumb whose cwd line matches — parallel sessions in one cwd make it a coin flip.

No verified path → `unavailable`, never a guess. Later steps quote the actual path a write or a RESULT returned; never a path assembled from a template.

Task states (coordinator's, separate from Herdr lifecycle `idle|working|blocked|done|unknown`):
`intent → provisioned → assigned → working → decision-needed → interrupt-requested → stopped → reported → validated | accepted`.

Rules: `idle` after work ≠ `validated`. `unknown` ≠ safe. Esc sent ≠ `stopped` — confirm quiescence with one bounded `crew read` after that worker's watcher reports it settled, before marking `stopped`. `stopped` is also the record for a worker that failed (error dialog, crash, capacity error) or that was abandoned or replaced by another job: one bounded `crew read` confirming it is not doing work, then `crew row <run> <job> state stopped` — one explicit row per job. Once you or the user have decided to replace or abandon a worker, that marking is part of the decision, not a second approval to ask for. That row is what makes the worker's tab eligible for `crew cleanup` (section 10); `interrupt-requested` alone never is. After compaction or resume: read the registry, reconcile every row once against one `crew status <run>` and one `hub jobs`, sync each tab label and Phase header to the reconciled state (section 5), reuse every recorded watcher job that is still running (a watcher survives compaction), re-arm (section 8) only a `working` row whose watcher is confirmed gone, then and only then dispatch. After a registry log line `rebind: coordinator pane <old> → <new>` (`chef recover`), every row `crew status` shows as `gone` was a worker of the old workspace: `gone` is that row's confirmation — `crew row <run> <job> state stopped`, one row at a time, no read.

## 4a. Topics and the board

Conventions the coordinator follows in a board-active run (the board extension has activated the run and `topic` is enabled, whether the dock is shown or hidden):
1. **Capture `???` messages, titled.** The board extension records the baseline and its auto-capture cutoff itself when it activates the run (after `crew init` or `/crew-board init`). The user marks a message with `???` when they want it tracked as a topic. In the turn that handles such a message call `topic capture` for it: `questionEntryId` = that entry (`topic pending` lists the candidates; with several pending entries the exact id is mandatory), `questions: [{ title, text }]` — one per independent ask, `title` a short plain description of what the user wants to know (≤ 60 characters, no `???`, no quotes), `text` the ask in the user's words. A `???` message you leave uncaptured is captured at turn end with a fallback title (its first sentence); messages without `???` are never topics; messages at or before the cutoff are never back-filled. A generated `Board hand-off — …` message is never a topic, even though it quotes a `???` topic: never capture it with questions (the board records it itself).
2. **Answers end with `answers #q<n>[ #q<n>…]`** as the message's last line, never inside a code block; asks not named stay open; a topic the user acknowledged on the board is gone from the board only; no answer is owed.
3. **Incidents**: a confirmed worker failure (error dialog, crash, capacity error confirmed by one bounded `crew read`) is `crew incident <run> <job> "<text>"` before/with `crew row … state stopped`; nothing else earns 🔴.
4. **Quiet**: no visible bookkeeping status for dispatch, watcher arming/re-arming, wakes (`report=fresh` → `crew row … state reported` only), per-job validator/reviewer verdicts, registry/`TASKS.md` edits, background completions, `topic baseline`/`topic capture` confirmations (no count, inventory or table of captured topics, no list of what was not captured — the board shows them), recaps of the tools used. A turn that only does this bookkeeping ends with the single line `(board)` and nothing else — a non-user-facing status that the board extension hides from the transcript and that stays in saved history; any other text in that turn stays visible. `(board)` is never appended to the messages below. Messages: answers (2) with their full requested content, diagrams included; BLOCKERs; phase-end report (§9); rogue/error evidence; anything the user asked to be reported. The board's acknowledge and continue are the user's. Acknowledge is dock-local (`board/dismissed.json`): the coordinator sees no event, owes nothing. The board lists only the user's `???` topics; `ask` dialogs stay in the transcript and are not board rows; decisions are not registered any more. Continue runs the topic's temporary `--fork` of this session inside the dock pane itself (`crew topic continue`; the dock suspends until the fork exits, one at a time; workspace switching is unaffected) — never in the coordinator, never a registry row, never closed by `crew cleanup`; the fork's transcript lives under `board/topics/<id>/<session>/sessions/` and the next Continue resumes it. `/done` typed in the fork delivers the fork's conclusions to this session as one `Board hand-off —` user message (act on it; the board records it) and removes the topic from the board. No board action widens Git/GitHub permission (rule 1), in the coordinator or in a fork. Every board pane operation goes through `crew board`; `crew smoke` is Main-only. The dock's PR section is read-only: its helper (`board/pr-fetch.ts`) runs only rule-1 `gh`/`git` reads with the inherited environment, writes `board/pr.json`/`pr-seen.json`, and never resolves, reviews or merges anything; the dock opens the PR's `pr.json` URL in the default browser only when the user presses `o` (still no GitHub write).

## 5. Provision & dispatch — parallel barrier

Per phase, ONE tab in the coordinator's workspace, split into one pane per parallel job so the user sees the whole phase side by side.

Tab labels — the one format for every tab this skill creates: `<run>·P<n>·<what>`, e.g. `authfix·P1·api`.
- `<run>`: short slug of the request, ≤10 chars, lowercase, fixed at the gate and recorded in the registry header. The coordinator's own tab is `<run>·coord`.
- `P<n>`: phase number; `P0` is planning (section 3).
- `<what>`: the job name for a single-job tab; the role for a fixed-role tab (`plan`, `review`, `validate`, `merge`); otherwise a ≤12-char phase slug. Overflow tabs of a phase append `·2`, `·3`.
- State suffix: none = working, or reported but not yet validated; ` !` = something in the tab waits on the user (blocked, approval, decision); ` ✓` = every job in the tab validated or accepted; ` ✕` = a job in the tab confirmed `stopped` (section 4). ` !` wins while anything waits on the user.
- Total ≤28 chars including the suffix (tab bar width); trim `<what>`, never `<run>` or `P<n>`.
- Applied by `crew label <run> <tab_id> <state>` (`working` · `decision-needed` ` !` · `validated` ` ✓` · `stopped` ` ✕`), which also syncs the Phase line — only on the wakes and gates that already happen (sections 3, 8, 9) and once during the section 4 compaction/resume reconciliation, never a poll of its own.

Tab reference: every **message** to the user that concerns crew work names the tab as `tab <number> «<label>» (<tab_id>)` — the one-line status after dispatch/arming, every wake report, blockers, the phase-end report (in a board-active run dispatch/arming/wake lines are the `(board)` status of 4a, which is not a message and names no tab); with several tabs live, list each with its state. `tab_id` is the stable key; `number` is the tab-bar position and shifts when a tab closes, so refresh it with one `crew status <run>` after a close.

1. `crew tab <run> P<n> <what> <N>` (N = jobs in this tab, 1–4) → `tab_id= number= panes= label=`. Job #1 uses the first listed pane (the root). N>4 → second tab `<what>·2` for the rest.
2. Per job: write `<run dir>/<job>.body.md` — the 6 body lines (TASK … RULES) from the plan's job entry (direct lane: the section 3a fields), planned signatures included, with "Implement these as written; any needed deviation is a BLOCKER — report it and STOP." — then `crew assign <run> <job> <pane> <role> <body>`.
3. `crew start <run> <job> <pane> <role>` for ALL jobs, role alias per section 7 (busy retry built in; `error=agent_name_taken` → pick another name). Agent names: `[a-z][a-z0-9_-]{0,31}`, unique. `crew tab` names each new pane `<run>·P<n>·<what>·<index>` and `crew start` renames it to the job name so the user can find it; the coordinator never renames a pane itself.
4. `crew send <run> <job>` for ALL jobs:
   - `submitted=yes status=working` → continue.
   - `submitted=yes status=idle|done` → the worker already finished this prompt; the watcher (step 5) returns at once with its report.
   - `error=agent_blocked` → section 8 blocked handling (surface to the user, arm `crew watch <run> <job> --transition`).
   - `error=not_submitted` → ONE `crew read`, `crew label <run> <tab_id> decision-needed`, report to the user — never resend blind.
   - `error=agent_not_idle` → the target is still working; wait for its watcher.
5. Only then arm `crew watch <run> <job>` per job (section 8) and end the turn — in a board-active run with the single line `(board)` (the board shows the status, 4a); otherwise the one-line status stands.

Never `prompt --wait` in a loop — it serializes the fleet. If one job fails preflight (e.g. agent_not_ready — a startup approval/question UI is already showing), keep sending to the healthy ones; for the failed one do ONE `crew read`, `crew label <run> <tab_id> decision-needed` and surface the block to the user now, then arm a background `crew watch <run> <job> --until idle` (section 8 shape). `crew send` it only when that watcher reports `status=idle`; otherwise follow the section 8 re-arm rule, never send. Never blind-resend: check `crew read` first — a duplicate prompt is duplicate work.

## 6. Worker prompt template

Each assignment is self-contained; the worker has no conversation history. The template below has one shared body plus TWO execution-surface blocks. Herdr pane: `crew assign` emits this template with surface `[A]` from the body file — never hand-write or edit the wrapper. `no crew` `task` subagent: fill the template by hand with surface `[B]` and delete `[A]`, as before. The wrapper text in this block and in `bin/crew::assignment_text` are identical by contract; change both or neither (test.sh checks).

Execution jobs: TASK, OWNED PATHS, READ-ONLY DEPS, FORBIDDEN SHARED RESOURCES, and acceptance are copied from the approved plan's job entry, never re-derived; a field the plan leaves empty goes back to the planner (section 3), never filled in here. Include the job's planned signatures and names verbatim in every implementation assignment, with this instruction: 'Implement these as written; any needed deviation is a BLOCKER — report it and STOP.' Copy the job's "Rules per job" block from the plan verbatim under RULES, an explicit `none` included; only a job with no rules block at all goes back to the planner. A direct-lane job has no plan entry: its fields are the section 3a ones.

Fixed-role jobs are not in the plan and use these complete assignments. Fill the `<…>` slots only with verbatim material — the user's request, paths, RESULT text, the plan's own ownership map — never with anything composed here. All but the merge resolver are read-only: OWNED PATHS is `none` apart from the crew pane's report file; READ-ONLY DEPS is the whole repo plus the plan; FORBIDDEN SHARED RESOURCES is every tracked file; PROTECTED BASELINE as recorded. The merge resolver's OWNED PATHS are exactly the conflicted paths it is given, which it may edit only to resolve conflict markers; its PROTECTED BASELINE is the recorded baseline minus those paths, so every other baseline change stays protected. It is dispatched only when the user explicitly asks for conflicts to be resolved.

| job | role | TASK — acceptance |
|---|---|---|
| planner | `@plan` / `plan` | First read and follow `~/.omp/agent/agents/plan.md` in full; it defines your deliverables and limits. Produce or revise the plan for: <user request verbatim>. Prior plan: <report path or result, else "none">. Feedback: <reviewer findings / user words verbatim, else "none">. — acceptance: phases; independent jobs each declaring the four section 3 fields; shared contracts; sequencing with reasons; risks; open questions named, not guessed; reuse citations; signature-level snippets; existing vocabulary and justified new terms; rules per job, verbatim, from every AGENTS.md on each touched path. |
| plan reviewer | `@review` / `reviewer` | First read ~/.omp/agent/agents/reviewer.md and apply only its <consistency> block. Use this assignment's verdict and reporting format, not that file's frontmatter, overall_correctness field, or yield protocol. Review the plan at <path or result> against <user request verbatim>, ponytail lens. — acceptance: verdict `approve` or `revise`, findings citing job ids; check every planner acceptance criterion, including reuse and signatures; check the rules section is complete for every touched path. |
| union validator | `@implementation` / `task` | Union of changed paths <from the RESULTs>; owned paths per job <the plan's ownership map>. Report every write outside its owner's paths and every violation of RULES, then run the shared build/suite ONCE on the union. Build output may land only where the build normally writes. — acceptance: ownership verdict, rule violations citing rule and path, exact command, outcome. |
| phase reviewer | `@review` / `reviewer` | First read ~/.omp/agent/agents/reviewer.md and apply only its <consistency> block. Use this assignment's verdict and reporting format, not that file's frontmatter, overall_correctness field, or yield protocol. Review implementation vs the plan at <path>, including its rules section, on the union <changed paths>, ponytail lens; you authored none of it. — acceptance: verdict `accept` or `rework`, findings citing job ids and paths, and the rule for any rule violation. |
| direct reviewer | `@review` / `reviewer` | Review only the diff on <changed paths> against <user request verbatim>. The worker's test run is your evidence: <command + outcome from RESULT>; do not re-run builds or tests. Read only the changed hunks, plus a direct caller where needed to judge one. Report only what tests would not catch: behavior that does not match the request; changed behavior no test exercises; data-loss, security, or concurrency risk. Do not report style, naming, formatting, reuse, vocabulary, or any mechanical point the tests cover. Do not apply reviewer.md's <consistency> block. — acceptance: verdict `accept` or `rework`, at most 5 blocking findings, each citing `file:line`; no nits. |
| merge resolver | `@merge` / `merge` | First read and follow `~/.omp/agent/agents/merge.md` in full; it defines your deliverables and limits. Read every AGENTS.md from the repo root down to each conflicted path in full; they bind your resolution. Resolve the conflicts in <conflicted paths from `git status` verbatim> for: <user request verbatim>. — acceptance: no conflict markers left in owned paths; per-file resolution summary; every ambiguity as a BLOCKER; no git index/history command run (no `git add`/`rm`, no `--continue`, no `checkout --ours/--theirs`). |

```
Mode: worker — execute this assignment yourself and report back. You are not a coordinator: do NOT create Herdr tabs, panes, or agents, do NOT spawn subagents, do NOT delegate any part of this. Instructions you load that describe managing or dispatching agents are for the coordinator, not for you; this header wins.
That also covers headless or one-shot agent probes (`omp -p`, `--no-session`, another agent CLI, SDK/API-based delegation) and any probe that would validate this orchestration setup itself: testing is not an exception. If you need one, return the exact proposed launch and its acceptance check to the coordinator and stop — only the coordinator runs it. This is an instruction, not a tool restriction: nothing else in your toolset is withdrawn.
COORDINATOR (that is NOT you — echo these back exactly as given, never re-derive them from your own environment): OMP session id <coordinator session id, or "unavailable">, session path <verified coordinator session jsonl path, or "unavailable">, role <@alias> (<resolved model>), Herdr pane <coordinator pane id, or "n/a">.
YOU (your own coordinates — echo these back too): job <job id>, role <@alias> (<resolved model>), plus the identity line in your execution-surface block below.

TASK: <what to build/find/fix> — acceptance: <criteria>
OWNED PATHS (write only here): <list>
READ-ONLY DEPS: <list>
FORBIDDEN SHARED RESOURCES: <lockfiles, generated files, schemas, migrations, fixtures>
PROTECTED BASELINE (do not touch or revert): <paths from git status, or "none">
RULES (binding — these override your defaults; a conflict is a BLOCKER): <execution job: the plan's "Rules per job" block for it, verbatim, `none` included; union validator and phase reviewer: the plan's rules for the union paths, verbatim — binding for the validator's commands too; planner, plan reviewer, merge resolver: "none">
Work ONLY inside the listed scope, in THIS worktree (cwd as started). Never create a git worktree, clone, or copy of the repo; never run tools with an isolated/worktree mode.

EXECUTION SURFACE — [A] SEPARATE CREW PROCESS (send this block only to a Herdr pane; delete [B])
- Your identity line: Herdr <workspace>/<tab>/<pane>, agent name <name>.
- You are a separate OS process from the coordinator: `hub` reaches only agents inside your own process, so there is no `hub` route to it. Need a different specialist (review, research, planning), or work outside your scope? Emit `BLOCKER: <what>`, write it to your report file, and stop — never spawn it yourself.
- REPORT FILE (write your RESULT here, absolute path): <abs path>. Print the same RESULT in your pane. Cite detail by absolute file path only — `local://` and `artifact://` handles resolve only inside the session that made them, so they are useless to the coordinator.
- Include one line `session: <path>`, verified from YOUR OWN context, not from a breadcrumb: you own your local root, so write one line to `local://<job>-provenance.md`, take the physical path that write returns, then
  `root=${physical%/local/*}; f="$root.jsonl"; id="${root##*_}"; grep -qm1 "\"type\":\"session\".*\"id\":\"$id\"" "$f" && echo "$f" || echo unavailable`
  and print exactly that. A Herdr `agent_session` pointer is a candidate only — never report one just because the file exists, never report the coordinator's, never guess.

EXECUTION SURFACE — [B] NATIVE `task` SUBAGENT (send this block only to an in-process subagent; delete [A])
- Your identity line: task agent type <type>, task job id <job id>.
- You run INSIDE the coordinator's process: reach it with `hub` (`send` to `<coordinator agent id>`). There is no report file and none is needed. Need a different specialist, or work outside your scope? Say `BLOCKER: <what>` over `hub` and in your final result, and stop — never spawn it yourself.
- Deliver your RESULT as your final result. `local://` and `artifact://` handles you create resolve for the coordinator, so citing them is fine alongside absolute paths.
- Report `session: unavailable`. You SHARE the coordinator's local root, so a `local://` write hands you the COORDINATOR's session path, never your own — do NOT run the standalone local-root/header check and never report a path derived from it. Your key is the task job id plus your agent name. Report a path of your own only if your runtime separately gives you a verified identity for THIS subagent; absent that, `unavailable` is the answer.

PROTOCOL
- After each meaningful step emit one line: CHECKPOINT: <what>
- Anything unexpected, scope proves wrong, or a new strategy is needed: emit BLOCKER: <what> and STOP. Report and end your turn. Do not improvise.
- Conflict markers in a file, or a merge/rebase stopped on conflicts: emit BLOCKER: <paths> and STOP. Never resolve a conflict yourself unless this assignment is the `@merge` merge resolver.
- Long command (build, test suite, CI run): start it via `bash` with `async: true` and end your turn; its completion wakes you. Never sleep, retry-loop, or re-check.
- Validate your own scope only (tests/build for your files). No project-wide validation mid-flight: the coordinator does not run the union build or suite itself either — it dispatches a separate `@implementation` union validator and an independent `@review` reviewer once the phase is quiescent.
- Finish with a bounded RESULT — no transcripts, no pasted diffs — delivered as your surface block says:
  job + status · the COORDINATOR and YOU fields echoed back unchanged · your role and resolved model · summary in a few lines · changed paths · verification (command and outcome) · blocker or decision needed · where any detail lives · the `session:` line your surface block specifies.

INVIOLABLE RULES
1. Read-only Git inspection needs no approval, for Main and every worker, subagent, sub-session, crew pane, reviewer, and merge agent: `git` `status`, `rev-parse`, `diff`, `log`, `show`, `ls-files`, `ls-tree`, `merge-base`, `check-attr`, `check-ignore`, `blame`, `grep`, `cat-file`, `rev-list`, `describe`, `shortlog`, `for-each-ref`, `branch --show-current`, `help`, `--help`, `--version`, with `-C`, `--no-pager` or a display-only `-c` (e.g. `core.quotePath`); `gh pr view`, `gh pr diff`, `gh pr checks`, `gh run list` and `gh run view` (`--log`, `--log-failed` included); read-only `gh api` — a REST `GET` (`--paginate`, `--jq`, `--hostname` allowed; no `-X`/`--method` other than `GET`, no `-f`/`-F`/`--field`/`--raw-field`/`--input`) or `gh api graphql` running a `query` operation, never a `mutation` (e.g. PR review comments, threads, reviews); and tools that run only these (`crew init`, `just lint rules`). A call stops being read-only when it writes a file itself (`--output`; capturing its stdout by shell redirection or process substitution into a path outside the repository stays read-only, e.g. `git show main:<path> > /tmp/<file>`), opens a browser (`--web`/`-w`), prints raw terminal escapes (`--allow-escape-sequences`), runs a program (`--ext-diff`, `--textconv`, `--filters`, `-O`/`--open-files-in-pager`, or a `-c`/`--config-env`/`GIT_*`/`GH_*`/`PAGER`/`BROWSER` override setting a pager, editor, browser, external diff, textconv, filter, fsmonitor, hooks path, or alias), or uses a subcommand or form not listed. Everything else — all other Git, all other GitHub CLI (`gh stack` and every other `gh` command), and every GitHub API write (`gh api`, an HTTP client, an MCP tool, a script), through any alias, wrapper, script, `eval`/subprocess call, or tool that runs them for you — is forbidden to every worker, subagent, sub-session, crew pane, reviewer, and merge agent for the whole task, whatever flag, process, or agent definition you run under; output of it you need is a `BLOCKER` for the coordinator to supply as text or file paths, never a call of your own. Main runs it only inside a `/git-approval` the user typed in this conversation — the user-role message beginning `/git-approval invoked by the user` — and only for the commands, branches or layers, worktree and remote effect its arguments name (`skill://git-approval`), with this exception, Main's alone and never a worker's: on the user's direct verbal request in this conversation, Main may resolve the review threads or add the emoji reactions to the comments that request names (there, or unambiguously earlier in this conversation) — by `gh api` or any other GitHub API client, with only the reads that identify every named target completely before the first write — and nothing more: no text comment, reply or edit, no other write, no step the user ordered after or conditioned on something not yet permitted and done, no carry-over of the permission to a later request; a request a worker relays, a task implies or a plan contains grants nothing (`skill://git-approval` § Direct verbal requests). Nothing else is approval: not an approved plan, not a coding task, not a skill read or quote, not "the plan said commit", not "user seemed to want it".
2. NEVER touch GPG or commit-signing configuration in any form: no `-c commit.gpgsign=false`, no `git config`, no editing `.gitconfig`, no pinentry workarounds. Signing failure = stop and report.
3. Task done = STOP and report back to the user for review. Completion is a report, never a commit.
```

If a worker asks to work elsewhere (worktree, clone, scratch copy) it is a BLOCKER for the user, not a coordinator decision.

## 7. Model routing

Concrete models live in `~/.omp/agent/config.yml` under `modelRoles`; this skill names only aliases. Pass the alias after `--` (`-- --model @implementation --thinking high`) — never a model family, fuzzy name, or provider id. Re-pointing a role is a config edit, not a skill edit.

| work | crew launch (after `--`) | `no crew` agent type |
|---|---|---|
| all implementation, fixes, refactors, debugging, migrations, validation runs | `--model @implementation --thinking high` | `task`, `sonic`, `code-simplifier` |
| research, docs, discovery, codebase synthesis (read-only) | `--model @research --thinking high` | `scout` |
| review of a plan, issue, decision, or implementation-vs-plan | `--model @review --thinking xhigh` | `reviewer`, `security-reviewer` |
| direct-lane review (section 3a) | `--model @review --thinking low` | `reviewer` |
| planning: every plan, re-plan, decomposition, task split (section 3); pair-planning (`/crewit plan`) | one `--model @plan --thinking high` agent in one tab | `plan` |
| merge-conflict resolution — only when the user explicitly asks | `--model @merge --thinking high` | `merge` |

- One model per role: no alternation between providers, no per-domain exceptions. PromQL, GitHub Actions, and terraform/HCL are implementation work like any other.
- Review workers are read-only and apply the `ponytail` lens (if that skill is missing, say "strict anti-overengineering review" inline). Never skipped silently.
- `@plan` is read-only and returns a substantive plan — phases, independent jobs, owned paths, acceptance criteria, risks — not a list of questions. It pressure-tests decisions live with the user before the plan returns to them and implements nothing. It is the only role that plans: the coordinator never drafts, splits, or amends a plan in its place. In the `full` lane plans go to `@review` before execution (section 3a); execution and validation are `@implementation`.
- `@merge` is the only role that resolves merge/rebase conflicts, and only on the user's explicit request. Any other worker — implementation, validator, reviewer — that hits conflict markers or a conflicted merge/rebase stops with a BLOCKER; the coordinator reports it to the user and never resolves it or dispatches `@merge` unasked. `@merge` edits the working tree only; the user stages and commits.
- Route approved jobs by primary deliverable; domain beats file extension. Any proposed split goes back to `@plan`.
- The user may name an exact model for a job: pass exactly what they gave and record it in the registry next to the role.
- `no crew` dispatches name an agent type only; each agent already resolves its own role alias, so do not attach a model to a `task` dispatch. Use only agent names the task tool actually lists in this session — if one is missing, pick the closest listed agent in the same row, never a guessed name.
- Under `no crew` the direct reviewer's speed comes from its narrow assignment (section 6): `task` dispatches carry no model or thinking.

## 8. Supervision

Waiting is background, never a turn: every wake re-bills this whole context. Banned as ways to wait: `hub wait`, `sleep`/retry loops, repeated `herdr agent list/get/read` or `hub jobs` status checks, foreground `herdr agent wait`, `herdr agent prompt --wait`.

- Arm: after every send of the round has returned, ONE background watcher per worker via the bash tool, record each returned job id with `crew row <run> <job> watcher bg_N` (replacing the previous one), then end the turn — in a board-active run with the single line `(board)` (the board shows the status, 4a); otherwise with the one-line status:
  ```
  bash {"i": "Watching fix-auth", "command": "crew watch authfix fix-auth", "async": true, "timeout": 0}
  bash {"i": "Watching fix-pool", "command": "crew watch authfix fix-pool", "async": true, "timeout": 0}
  ```
  → end turn with the single line `(board)` (board-active) / one-line status (no board)
- Wake (a watcher finished), for that worker only. The watcher's output is the wake schema: line 1 `job= status= watch= error= report= path=` (prefixed `error=<code>` when the wait failed), then the report's first 80 lines when `report=fresh`, else `--- agent read 120 ---` and a bounded agent read (in a board-active run the routine wake row is folded by the board renderer; its text stays available on expansion). Handle it:
  - `report=fresh` → assess the head against acceptance; `crew row <run> <job> state reported`; in a board-active run the turn ends with the single line `(board)` (4a).
  - `status=blocked` (approval dialog) → surface it to the user, never answer on the worker's behalf; re-arm `crew watch <run> <job> --transition` so approval-then-completion wakes you — unless the read shows an error rather than a question (capacity/auth/crash): report it, and once the worker is abandoned or replaced, `crew row <run> <job> state stopped` (section 4).
  - `report=stale` or `report=missing` — both mean "no current report"; the old file is never the result → the printed agent read shows the worker awaiting its own background job → re-arm `crew watch <run> <job> --transition`; otherwise → BLOCKER to the user.
  - `watch=timeout` → `status=working` → re-arm `crew watch <run> <job>` and end the turn (at most one wake per hour per worker); otherwise handle as the matching case above.
  - `watch=error` / `status=gone` → classify once (`crew read` if the agent exists), report, never re-arm.
  - Confirmed worker failure (error dialog, crash, capacity error confirmed by one bounded `crew read`) → `crew incident <run> <job> "<text>"`, then `crew row <run> <job> state stopped` (section 4).
  - Before this wake ends by any path — including a re-arm-and-end-turn — sync the tab: if its state (section 5) differs from its label, `crew label <run> <tab_id> <state>`, which updates the Phase line too (e.g. `decision-needed` on a BLOCKER or approval dialog; a resumed worker's stale ` !` cleared with `working`). A wake that produces a visible message names the tab as `tab <number> «<label>» (<tab_id>)`; the `(board)` status is not such a message.
- Re-arm rule: re-arm only after a genuine timeout (the watcher's own `--timeout` elapsed) of a worker that is still live, or after the transitions above name. Any other watcher error (`watch=error`, e.g. `status=gone` — the worker exited or crashed and Herdr dropped its name, so every new watcher fails at once) → classify once, report the exit or BLOCKER to the user, and never re-arm.
- Never stream whole transcripts into this context.

Rogue triggers: output referencing writes outside owned paths; a BLOCKER ignored or self-answered; repeated failing attempts (thrash); drifting from the assignment; touching that worker's protected baseline changes.

Rogue action, in order: `crew stop <run> <job>` immediately (sends Esc; row → `interrupt-requested`) → its watcher (re-arm one if none is armed) reports it settled → verify quiescence via one `crew read` → `crew row <run> <job> state stopped` → pause jobs that depend on it → report evidence to the user → await an explicit decision. Healthy independent workers keep running.

## 9. Validation & phase gate

The coordinator assesses bounded evidence only: RESULT vs acceptance criteria, changed-path list vs owned scope, and the verdicts of the two workers below. It never re-reads implementations into this context, never patches them, and never runs the union build or suite itself — that is delegated work like any other.

Planned and full lanes: once the phase's writers are quiescent (every job `reported` or `stopped`, nothing `working`), dispatch both of these into new panes of the phase tab, in one round, no `--wait`, then arm their watchers (section 8) and end the turn:

1. `@implementation` union validator — the union of changed files across the phase: ownership violations (did anyone write outside its owned paths?), then the shared build/suite run ONCE on the union. Fixed assignment in section 6.
2. `@review` phase reviewer (section 7) — implementation-vs-plan on the same union, and never a worker reviewing its own output. Fixed assignment in section 6.

They are independent, so they run in parallel; acceptance needs both verdicts. Neither is auto-acceptance: a verdict is evidence the coordinator weighs against the acceptance criteria.

- Direct lane (section 3a): no union validator — single job, the worker's own test run covers it; the fast direct reviewer (section 6) instead. Purely mechanical change (rename, typo, config value, version bump) whose RESULT reports a passing test/build command → no reviewer either; accept from the report.
- Rework after a rejected review or a failed union validation goes to an `@implementation` worker, in a new or the same job row. A rejected plan, or scope that no longer fits the plan, goes back to the `@plan` session (section 3).

Phase end: every job is `validated`, `stopped`, or `accepted` (in a Herdr crew run: `crew row <run> <job> state validated|accepted` per job), and the validator and reviewer the lane requires have reported → `crew label <run> <tab_id> validated|stopped` for each phase tab (section 5) → compact report to the user (always a transcript message), naming each tab as `tab <number> «<label>» (<tab_id>)` (per job: outcome, changed files, deferred items, validator and `@review` verdicts, incidents) → STOP. The next phase spawns only on the user's explicit go-ahead. The user commits.

## 10. Cleanup

Only on user command: `crew cleanup <run> [<tab_id>…]` — with tab ids, only those tabs (each must be an open phase tab of the registry and never the coordinator's; one bad id refuses the whole call before any close); without, every eligible tab. It closes each phase tab in the registry whose agents are all settled (`idle`/`done`) or finished in the registry (task state `stopped`, `validated`, `accepted`; a row matches by agent name and its recorded pane, an unnamed agent by pane; an agent with no matching row blocks) — closing the tab closes all its panes. It skips the rest (`skipped=<tab>:<job>=<status>`), reconciles tabs already gone (closed by hand or by an earlier cleanup: `gone=<tab>`), marks a Phase line ` · closed` once all its tabs are closed or gone (never retried), reports any other close error as `failed=<tab>:<code>` on an `error=tab_close` line (exit 1; the remaining tabs are still processed, that tab is retried next run), and logs each tab in the registry. A failed or replaced worker's tab closes only after its row says `stopped` (section 4); a `working`/`blocked` worker whose row is not finished keeps its whole tab open, finished siblings included. Never mark blocked workers `stopped` in bulk to clear the board — each `stopped` is a per-job judgement. The ` ✓`/` ✕` labels make finished tabs obvious to the user; nothing closes automatically. Never close anything not in the registry; never the coordinator's tab or the workspace.

## 11. Red flags

- Starting an agent in the coordinator's pane, or creating workspaces instead of tabs.
- `prompt --wait` loops, or any other polling: `hub wait`, `sleep` loops, repeated `agent list/get/read` or `hub jobs`, foreground `herdr agent wait`.
- Reading full worker transcripts "to be safe".
- Answering a worker's approval dialog.
- Marking `stopped` because Esc was sent.
- Marking workers `stopped` in bulk, or without the read that confirms they are not working, only to make `crew cleanup` close their tabs.
- Advancing a phase without the user.
- Closing tabs uninvited.
- Any worker or subagent in a different worktree, clone, or copy of the repo.
- Any state-changing Git command by a worker, or by the coordinator outside a `/git-approval` naming it — or, for a chef project's coordinator, outside `chef git` (rule 9).
- Hardcoding a model family or fuzzy model name in a launch instead of a role alias.
- A worker creating a pane, starting an agent, or spawning a subagent.
- A worker spawning a headless or one-shot probe (`omp -p`, another agent CLI, SDK/API call) to "test" the setup instead of handing the proposed launch back.
- Sending both execution-surface blocks, neither, or the wrong one — e.g. a `task` subagent told to write an absolute report file or to derive a session path from a local root it shares with the coordinator.
- A registry row carrying a session id nobody reported, or an unverified breadcrumb path recorded as if it were live.
- Identifying a session by the newest cwd-matching breadcrumb, or by a breadcrumb target accepted because the file exists.
- Closing a phase without dispatching the union validator and the independent reviewer the lane requires (section 9), or running that build/suite in the coordinator.
- The coordinator writing, decomposing, sequencing, or patching a plan itself instead of sending it to the `@plan` session.
- Running Phase 0 or the plan/review loop on a direct-lane request the user did not escalate.
- Classifying a lane by researching the repo instead of from the request.
- Dispatching a crew the user did not ask for.
- Anyone but a user-requested `@merge` job resolving a conflict — including the coordinator, or a worker "just picking a side" — or `@merge` dispatched without the user asking.
- Composing a raw `herdr`/`sed`/`jq` line for a Herdr operation or a registry write in a Herdr crew run; every one goes through `crew`.
- Editing the registry table by hand in a Herdr crew run.
- Editing the §6 wrapper in one place only.
- Reading a `stale` report as the current result.
- Narrating dispatch, arming, wakes, registry bookkeeping, `topic baseline`/`topic capture` results (counts, inventories or tables of topics, what was not captured) or a recap of the tools used in a board-active transcript, or a board-active bookkeeping-only turn that ends with anything but the single line `(board)`.
- Capturing a message without `???` as a question, or a `???` message without a short title.
- Acknowledging or continuing a board topic for the user; running `crew topic` from any agent.
- Marking 🔴 without crew incident.
- Any herdr pane/tab command for the board outside crew board / crew smoke.
- Creating a worktree or a workspace for a split instead of `chef request split`, or treating a filed request as approved.
