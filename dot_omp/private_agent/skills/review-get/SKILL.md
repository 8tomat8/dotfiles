---
name: review-get
description: Use when the user invokes /review-get, asks to go through the review comments or threads of the current branch's pull request, or resumes that walkthrough after compaction.
---

# Review get

One PR, one item at a time; discuss, fix, close are three separate steps. GitHub reads and per-item closures are authorized by rule 5 of ~/.omp/agent/APPEND_SYSTEM.md — exactly its listed operations, on the pinned PR, nothing else; no Git mutation, ever. Workers never receive rule 5. REQUIRED SUB-SKILL: skill://onebyone (ledger, navigation, resume) · skill://show-me (item views) · skill://crewit (fix pipeline; its §1 and §3 review-get sentences). Notation: `<Q>` = `"$(realpath skill://review-get/review-get.graphql)"`; `<L f>` = `"$(realpath local://f)"`; `<host>/<owner>/<repo>/<N>` = parsed from the pinned `.url` (`https://<host>/<owner>/<repo>/pull/<N>`); item `n`, cycle `c`, attempt `a` (every remote request of a cycle — Reply, Resolve, comment, retry — takes the next `a`).

## 1. Pin

Read `local://onebyone.md` first: a review-get ledger → §10 (resume); another onebyone ledger → archive it under a unique `local://` name (onebyone) before pinning.

```bash
git rev-parse --show-toplevel; git branch --show-current; git rev-parse HEAD; git status --porcelain     # rule 1
gh pr view --json url,headRepository,headRepositoryOwner,headRefName,headRefOid     # rule 1; unqualified: the checkout's own PR (identity check)
gh pr view <arg> --json url     # rule 1, not captured; only when the invocation names a PR number/URL
gh pr view <canonical url> --json number,url,state,title,id,headRefName,headRefOid,baseRefName,isCrossRepository,headRepository,headRepositoryOwner > <L review-get-pr.json>     # rule 5(a) pin capture
```

Target PR = the `<arg>`'s URL, else the checkout's own PR. Canonical identity = `host/owner/repo/number` from `.url`. The pin capture runs only for a PR accepted as the pinned one — the first pin (no ledger), the unchanged pin on refresh, or an accepted switch (§10) — and always by canonical URL, so `review-get-pr.json` never holds a PR other than the ledger's `PR:`. Failure classes: exit 4 → auth problem, stop; exit 1 "no pull requests found" → with no ledger: "no PR for this branch", ask for one; with a ledger and no `<arg>`: keep the pinned PR (§10), never an implicit re-pin; any other exit 1 → report the error verbatim, keep the ledger, claim nothing.

Worktree identity (recorded in the ledger `Worktree:` line): `matches pinned PR: yes` ⇔ the unqualified `gh pr view --json url` returns exactly the pinned canonical URL **and** `git rev-parse --show-toplevel` equals the recorded `Worktree` root. `HEAD ≠ headRefOid` → `differs`, refined only by `git merge-base --is-ancestor` in both directions → a notice, never a block. No `git config`, no checkout. `no`, `none` or `error:` → discussion and closure continue; a fix decision is still recorded and its cycle gets `Fix: blocked: checkout is not <url> (<reason>)`, with "fix needs the checkout of `<headRefName>` of `<url>` in this worktree (a checkout is a Git change → `/git-approval`)", and the walk moves on as for any fix decision; once a refresh shows `yes`, a new decision opens a new cycle. Recheck immediately before every planner send, fix launch, waiting-release and rework send (§6); a failed recheck → the same `blocked:` note, nothing launched.

## 2. Snapshot

```bash
gh api graphql --hostname <host> -f operationName=Viewer -F query=@<Q> > <L review-get-viewer.json>
gh api graphql --hostname <host> --paginate --slurp -f operationName=Threads  -f owner=<o> -f name=<r> -F number=<N> -F query=@<Q> > <L review-get-threads.json>
gh api graphql --hostname <host> --paginate --slurp -f operationName=Comments -f owner=<o> -f name=<r> -F number=<N> -F query=@<Q> > <L review-get-comments.json>
gh api graphql --hostname <host> --paginate --slurp -f operationName=Reviews  -f owner=<o> -f name=<r> -F number=<N> -F query=@<Q> > <L review-get-reviews.json>
gh api graphql --hostname <host> --paginate --slurp -f operationName=ThreadComments -f id=<Key> -F query=@<Q> > <L review-get-thread-<n>.json>   # thread with >100 comments, or reply reconciliation (§9)
```

`-f` for every string variable; `-F number` is the only typed one; `-F query=@<Q>` sends the document. Shell redirection into the fixed session files is the only capture route — no `eval`, no other file. Before overwriting any fixed session file (`review-get-pr.json` included; refresh, reconciliation), `cp` it to `…-prev.<ISO>.json`. Completeness (hard): each connection `fetched == totalCount`; each thread `comments.fetched == comments.totalCount` — for a shortfall run `ThreadComments` (n = the number the thread gets in §3 order) and count from that file. Any remaining shortfall → `complete: BLOCKER <what>` in the ledger, no items built, user told. Minimized comments are shown as minimized, never dropped. Checks and per-item reads go through `read` with a jq filter (no shell quoting), e.g. `read local://review-get-threads.json?q={fetched: ([.[].data.repository.pullRequest.reviewThreads.nodes[]]|length), total: .[0].data.repository.pullRequest.reviewThreads.totalCount}`, `…?q=[.[].data.repository.pullRequest.reviewThreads.nodes[] | select((.comments.nodes|length) < .comments.totalCount) | .id]`, `…?q=.[].data.repository.pullRequest.reviewThreads.nodes[] | select(.id=="<Key>")`.

Session files (`local://`; physical paths via `realpath`; never edited after the receipt that references them): `onebyone.md` (ledger, §3); `review-get-pr.json` (pin); `review-get-viewer.json` (`{login}` of the authenticated user); `review-get-{threads,comments,reviews}.json` (page arrays); `review-get-thread-<n>.json` (`ThreadComments`); `review-get-msg-<n>.<c>.md` (`write` tool, exact user text, one per cycle, never reused or edited); `review-get-req-<n>.<c>.<a>.json` (`jq -n --rawfile …`, one per attempt, the `--input` body); `archive-review-get/<host>-<owner>-<repo>-<N>-<k>/` (one unused namespace per re-pin, §10); `crewit-<run>.md` (each crew run's own live registry, §6 step 2 — stays at its path, never moved, reused by another run, or overwritten); and in the crew run dir `plan-<n>-c<c>-r<r>.{body,report}.md`, `review-<n>-c<c>-r<r>.{body,report}.md` (one per stage round, §6), `fix-<n>-c<c>.report.<a>.md` — reports are `cp` of `<run dir>/<job>.report.md` right after the stage's settled wake, never onto an existing file: immutable handoffs.

## 3. Ledger — `local://onebyone.md`

Items in this order: unresolved threads by (path, line) → PR comments → reviews. A thread already resolved at snapshot time is not an item (it still counts toward completeness); it becomes one only if a later refresh finds it unresolved again (§10). A review whose state is `COMMENTED` and whose body is empty is only the container of its inline threads, not an item (it still counts toward completeness); every other review — one with a body, or an `APPROVED`/`CHANGES_REQUESTED`/`DISMISSED` decision — is an item. A thread item names its review (root comment's `pullRequestReview`); a review item's `Related:` lists the thread items of that review. Save the whole ledger before presenting item 1, and before every reply or navigation (onebyone).

```markdown
# One by one — review-get <host>/<owner>/<repo>#<N>
Goal: walk every review item of <canonical url>; after the pass: <what resumes>.
Status: active|paused|finished · item <i>/<total>
Resume: read this file; run §10 of skill://review-get first; continue the Active item; never advance automatically.

## review-get
PR: <host>/<owner>/<repo>#<N> · <canonical url> · state · head <headRefName>@<headRefOid> · base · cross-repo yes|no · viewer <login>
Worktree: <git rev-parse --show-toplevel> · branch <…> · HEAD <sha> · current-branch PR (unqualified gh pr view url): <url|none|error: …> · matches pinned PR: yes|no (<reason>) · HEAD vs head: equal|differs|ancestor-of-head|head-is-ancestor
Fetched: <ISO> · threads <n>/<totalCount> (<j> resolved, not items) · comments <n>/<totalCount> · reviews <n>/<totalCount> (<k> containers) · complete: yes|BLOCKER <what>
Active: item <i> (discussion)
Closure target: none | #<n>.<c>
Input target: none | closure #<n>.<c>: option | closure #<n>.<c>: reply-ask | closure #<n>.<c>: message | closure #<n>.<c>: reconcile
Pending: <queued human-facing prompts (closure / reconciliation pickers), oldest first>
Queue: plan [#…] · review [#…] · fix-waiting [#… behind <job>|validation]
Crew: <run> · root <crew_root> · registry <realpath of local://crewit-<run>.md> | none yet · validation: not scheduled | requested | running (<jobs>) | <verdicts> for <jobs> | stale (<job>)
Archived: <archive namespaces of earlier pins, if any>

## Items
### 3/6 — src/pay/ledger.rs:42 — <first line of root, ≤60>
Key: PRRT_… · Kind: thread|comment|review · Review: <databaseId> <state>|none · Root: <databaseId> · Resolved: no|yes (<login>) · Outdated: no|yes · Can resolve: yes|no · Comments: <fetched>/<totalCount>
Expected: comments {<ids>} · resolved <bool>
Status: pending|discussed|deferred|revisit
Point / Context / Why it matters / To discuss / Related
Cycle 3.1 — Decision: fix — "<verbatim>" | no-fix — "<verbatim>"
  Fix: none | planning plan-3-c1-r1 (queued|sent) | plan-review review-3-c1-r1 on plan-3-c1-r1 (queued|sent) | waiting-on fix-2-c1|validation (<paths>) | dispatched fix-3-c1 (plan-3-c1-r1, approved by review-3-c1-r1) | reported fix-3-c1 (unverified, unpushed) | rework fix-3-c1 (attempt <a>) | blocked: <BLOCKER text> | validated
  Closure: open | asked | authorized | replied <url> <ISO> | resolved <ISO> | done (local) | done (already resolved) | uncertain: <what> | declined | revoked (<why>)
  Auth: PR <canonical url> · node <Key> · cycle 3.1 · asked <ISO> [· re-asked <ISO>…] · answered <ISO> action resolve|reply+resolve|reply [· …] · message local://review-get-msg-3.1.md sha256 <…>|none · status pending|done|revoked
    attempt <a> · <Reply|Resolve|comment> · <ISO> · since <ISO − 60 s> · pre-ids {<ids>} · outcome <receipt|failed: …|uncertain: …>
  Message: none | local://review-get-msg-3.1.md (first line: "…")
Cycle 3.2 — … (only after a new decision; earlier cycles are never edited)

## Decisions & incidents
```

Invariants: item numbers and `Key` never change; receipts and `Auth` records are append-only; one `Auth` row per cycle; a new decision = a new cycle; `Expected` (comment ids + resolved state) is the only item-header field a receipt updates.

| axis | states |
|---|---|
| discussion | onebyone's; `pending → discussed` on `next` **or on a recorded Decision**; `revisit` on an unexplained remote change (§10) or failed validation (§6) |
| execution | `Fix: none → planning (queued → sent) → plan-review (queued → sent) → dispatched \| waiting-on <job\|validation> → reported (unverified, unpushed) → validated \| rework (attempt a) \| blocked: <BLOCKER>` |
| remote | `Closure: open → asked → authorized → [replied <url>] → resolved \| done (local) \| done (already resolved)`; `asked → open` on Other/timeout/cancel (target kept); `authorized → uncertain` on an unparseable Reply/comment/Resolve outcome; any → `revoked (user\|re-pin)` |

## 4. Present

onebyone block (`### n/T — …`, Point / Context / Why it matters / To discuss / Related) plus a show-me view: the thread's `diffHunk` as a `diff` fence, replies as a table (author, time, body; minimized ones marked minimized with their reason), and the review it belongs to. Present only the current item, then wait.

## 5. Decide

| user act | authorizes | not |
|---|---|---|
| typed `/review-get [arg]`, `refresh`, resume | rule-1 reads; rule 5(a) reads + fixed-file capture for the pinned PR | mutations, other PRs, Git mutations |
| recorded fix decision (verbatim) | that item-cycle's planner → reviewer → fix worker; worker edits in the verified worktree | posting/resolving; commits; other items |
| closure picker option 1 for `(PR, Key, cycle)` | one `Resolve` (thread) / local `done` (comment, review, resolved thread) | a reply |
| closure picker option 2 + reply text (`customInput` of the matching `reply-<n>-<c>` prompt, or the chat message after `Use my next chat message` was explicitly chosen) | one `Reply` from that file then one `Resolve` (thread) / one `Reply` alone (thread already resolved) / one `gh pr comment` (comment, review) | resolve without a reply receipt; nothing more — the text is bytes, not consent |
| Other / custom / chat / timeout / cancel | nothing | — |

A decision is recorded verbatim as a new `Cycle n.c` and sets `Status: discussed`. no-fix → the closure picker (§8) now, in the same turn. fix → §6 step 1 (or the §1 `blocked:` note on a foreign checkout); the reply also presents the next pending item; no further routine question about this fix. Discussion never waits on execution. Bare `next` records nothing and triggers nothing. "resolve them all" is not a picker answer: pickers go one by one.

## 6. Pipeline (crewit mechanics + crewit §3's review-get sentence)

1. Recorded fix decision for item n → `Cycle n.c`, `Status: discussed`, `Fix: planning plan-n-c<c>-r1 (queued)`; reply `Fix accepted for #n → planning queued/started (no code changed yet)` **and the next pending item in the same reply**.
2. First fix of the pass: crewit gate with this run's own registry `local://crewit-<run>.md` in place of `local://crewit.md` (header written there first, `crew init <run> --registry "$(realpath local://crewit-<run>.md)" …`, baseline); `no crew` per crewit §2a when the user said so, its hand-written registry named the same way. Crew root: `crew_root="${CREWIT_HOME:-$HOME/.omp/crewit}"`, evaluated once in the coordinator's shell. Resume the run the ledger `Crew:` line records only if the current `crew_root` equals its recorded root **and** `( . "$crew_root/<run>/crew.env" && [ "$REGISTRY" = "<recorded registry>" ] )` succeeds — then no `crew init`; `crew status <run>` reconciles that recorded registry (crewit §4). A recorded run failing that check is never resumed or reused: log `run <run> at <root> unreachable (<why>)`, items whose jobs lived there → `Fix: blocked: run <run> unreachable` (a new decision opens a new cycle), and pick a new slug. New slug: the first of `rg<N>`, `rg<N>b`, `rg<N>c`, … for which neither `"$crew_root/<slug>"` (`crew init` reuses an existing directory and overwrites its baseline) nor `local://crewit-<slug>.md` exists; record run, root and `realpath local://crewit-<slug>.md` in the ledger `Crew:` line and the registry header before `crew init`. Every earlier registry — another PR's `crewit-<run>.md`, or a `/crewit` run's `local://crewit.md` — is never written, moved or reused: its run's `crew.env` still names it, and `crew status`/`crew cleanup <that run>` read exactly that file. Fixed role jobs for the pass, started once: `plan` (tab `rg<N>·P0·plan`, `@plan`) and `review` (tab `rg<N>·P0·review`, `@review`). Starting a role or fix job follows crewit §5 (tab, assign, start, send, watch); a later stage to the live role job is crewit §3's rework path (assign, send, watch). Stage rounds: within cycle n.c every planner send is the next `plan-n-c<c>-r<r>` and every reviewer send — overlap re-checks included — the next `review-n-c<c>-r<r>` (r = 1, 2, … per stage). Queues: a stage is **sent** to its role job only when that job's last watcher reported `status=idle|done` and the previous stage's report was copied to its immutable file; otherwise it stays `(queued)` in `Queue:`. Per stage: write `<run dir>/<stage>.body.md` → assign → send → `crew watch <run> plan|review` (async) → on the settled wake `cp <run dir>/plan|review.report.md <run dir>/<stage>.report.md`. Under `no crew`: one `plan`/`reviewer` task per stage; their results, saved under the same round names, are the immutable artifacts.
3. Planner body = crewit §6 planner row; request = root comment + replies + `Decision` verbatim + location (path:line, PR url); constraint "single job; owned paths = only files this fix needs; signatures; rules per job; read-only deps"; prior plan / feedback = the exact earlier round files. Reviewer body = crewit §6 plan-reviewer row on one exact `plan-n-c<c>-r<r>.report.md`, recorded as `review-… on plan-…`.
4. Reviewer `approve` → reservation check: the plan's owned paths ∩ (owned paths of every job not yet `reported`-and-settled, plus baseline-protected paths) = ∅ and validation is not `requested|running` → `fix-n-c<c>` job in a new tab `rg<N>·P1·fixes[·k]`, body = the crewit §6 execution template filled verbatim from the plan round that `approve` reviewed, `Fix: dispatched fix-n-c<c> (<plan round>, approved by <review round>)`; else `Fix: waiting-on <job>|validation (<paths>)` in `Queue: fix-waiting` (a baseline-protected path, which no job releases → `Fix: blocked: <paths> hold pre-existing user changes`). Release of a waiting fix: only when the blocking job's wake shows `status=idle|done` **and** `report=fresh` **and** the RESULT head names that job and its current assignment (`job + status` line of the crewit §6 PROTOCOL) → `crew row … state reported`; a wake with `working|blocked|unknown|gone`, `report=stale|missing`, or a RESULT for an earlier assignment never releases; a fix waiting on validation is released when the verdicts arrive. Before the delayed launch: §1 precondition again; if the finished writer's changed paths intersect this plan's owned paths or read-only deps → queue the next `review-n-c<c>-r<r>` re-check of the same plan round against the current tree (automatic), launch only on its `approve`. Reviewer `revise` → the next planner round (body quoting the findings; same `plan` job), up to 3 rounds; still `revise` → `Fix: blocked: <findings>` reported in the next reply as an item note (not a question) — the user may re-decide. A planner/reviewer `BLOCKER` naming an intent, scope or prerequisite gap → the same `blocked:` note with the gap verbatim. Nothing in this step asks the user.
5. Fix wake, settled (`idle|done` + `fresh` + RESULT for `fix-n-c<c>` attempt a) → `crew row <run> fix-n-c<c> state reported`, `cp` the report to `fix-n-c<c>.report.<a>.md`, `Fix: reported (unverified, unpushed)` → closure picker (§8) → restate the `Active` heading. A fresh report for the current assignment while the worker is still `working` is not completion: the job keeps its write ownership and stays `dispatched` (no `reported` row, no release, no picker, an item note only); keep its watcher if one is still armed, otherwise — the watcher that woke has ended — arm one `crew watch <run> <job> --until idle` (crewit §5 shape) and record it with `crew row <run> <job> watcher bg_N`. Never poll. Other unsettled wakes (blocked, timeout, stale/missing report) → crewit §8 handling, an item note, no picker, no release.
6. Union validation (crewit §9: union validator + phase reviewer, on the union of every fix job of the pass) never overlaps a fix writer:
   - Automatic final validation runs once the discussion pass has finished (no `pending`/`revisit` item, onebyone) **and** `Queue:` is empty, no item is in `planning|plan-review|waiting-on|dispatched|rework`, every fix job is `reported|stopped`, and no watcher is armed → `validation: running (<jobs>)`.
   - `validate` typed earlier → `validation: requested`: no new fix execution starts from then on (dispatches, waiting releases and rework sends queue as `waiting-on validation`; discussion, planning and plan review continue); validation runs as soon as every launched fix job is `reported|stopped` and no fix watcher is armed. While `running`, launches stay queued the same way.
   - Verdicts → ledger `<verdicts> for <jobs>`, then the queued launches proceed under step 4. Any fix launched or reworked after a verdict makes it `stale (<job>)`; the automatic final validation then runs again on the whole union. An item reads `validated` only under a passing, non-stale verdict covering its job.
   - A failing job → `Fix: rework (attempt a+1)` on the same job row (assign + send when idle; prior report kept as `.report.<a>.md`), item `revisit`; a thread already resolved stays resolved — the revisit cycle lets the user decide.

Wording — never overstate: planning → "planning queued" / "planning started (no code changed yet)"; dispatched → "`fix-n-c<c>` started (<paths>)"; reported → "`fix-n-c<c>` reports: <summary> — unverified, not pushed, validated after all fixes settle"; validated only after both crewit §9 verdicts pass; never "fixed", never "pushed".

## 7. Wakes and turn entry

Entry check, at the start of every turn (user message, wake, resume after compaction), in this order:
1. Orphaned prompt: an `Input target` of `closure #n.c: option`, `…: reply-ask` or `…: reconcile` means that `ask` never returned an answer — a cancel aborts the turn, and an answered `ask` is handled in its own turn. Clear it as §8 (c): `Input target: none`, `Closure: open` (`uncertain` stays `uncertain` for `reconcile`), `Closure target` and the pending `Auth` kept, nothing captured, nothing remote; note "#n closure prompt was cancelled — `close #n` re-opens it". This consumes nothing: the turn's own message is still routed in step 2.
2. The turn's own user message, if any, through §8 input routing — while `closure #n.c: message` stands it is that capture's control or payload, before anything queued runs.
3. Wake bookkeeping, at once and even while an `Input target` is set: `crew row` states, report copies, `Fix:` states, waiting releases, queued stage sends, launches and validation scheduling (§6). It opens no picker, asks nothing, and never touches `Input target` or `Closure target`.
4. `Pending` — only once `Input target` is `none`: oldest first, stopping when one sets an `Input target`.

Only human-facing prompts are queued in `Pending` (a closure trigger, a reconciliation picker); worker bookkeeping is never frozen behind an open input. A wake never advances the walk and never changes `Active`, and no wake, timeout or cancel creates consent. Report a wake in one line, then restate the `Active` heading.

## 8. Closure picker

Trigger = `Decision: no-fix` recorded, or a settled `Fix: reported` wake. Closure is `ask`-only: without an `ask` surface record `Closure: open (no picker surface)`, say so, do nothing remote. Before the call write `Closure target: #n.c`, `Input target: closure #n.c: option`, and the cycle's `Auth` row with `status pending` (action filled in on answer). Payload (exactly two authored options; the runtime adds Other / `Chat about this`; never author a third):

```json
{"questions":[{"id":"close-<n>-<c>","header":"#<n> <path:line | comment by @x | review by @x>","recommended":0,
  "question":"#<n> — <no fix: <decision> | fix reported by <job>: <summary> — unverified, not pushed, validated after all fixes settle>. Close the thread?",
  "options":[{"label":"Resolve, no message","description":"Resolves this thread on GitHub now; posts nothing."},{"label":"Resolve with my message","description":"You enter the exact reply text next; it is posted as entered, then the thread is resolved."}]}]}
```

Labels by `Kind`/state: thread already resolved → `Mark done (already resolved)` / `Reply with my message (thread stays resolved)` (reply posted, no resolve); `comment|review` → `Mark done, no reply` / `Reply with my message` (reply = a new PR comment; nothing resolvable), question ending "Close this item?".

Answers (`Input target: none` once handled):
- explicit option 1, no `timedOut` → `action resolve` (thread) → §9; comment/review/resolved thread → `Closure: done (local)` / `done (already resolved)`, `Auth` done, nothing remote.
- explicit option 2, no `timedOut` → `action reply+resolve` (unresolved thread) or `reply`, then the reply-text prompt below in the same turn.
- Other / custom input / `chatRedirect` / `timedOut` / cancel → discussion: `Closure: open`, `Closure target` kept, no reply prompt opened, nothing remote; say "`close #n` re-opens the picker".

Reply-text prompt (after an explicit option 2; it collects bytes only and is never a second approval). Set `Input target: closure #n.c: reply-ask`, then one `ask` (no `recommended`):

```json
{"questions":[{"id":"reply-<n>-<c>","header":"#<n> reply text",
  "question":"Reply for #<n>. Type or paste the exact text under Other — it is sent as entered (`next`, `stop`, a slash command, `true` included). Or choose how else to provide it.",
  "options":[{"label":"Use my next chat message","description":"Your next chat message becomes the reply. There, a bare control word or slash command is a command, not the reply."},{"label":"Return to discussion without sending","description":"Nothing is posted; the closure stays open and can be re-opened with close #n."}]}]}
```

- (a) `customInput` returned **by this `reply-<n>-<c>` prompt while `Input target` = `closure #n.c: reply-ask`** → it is the message: `write` the string exactly as the input surface returned it to `local://review-get-msg-<n>.<c>.md` (no trimming, no reconstruction, no assumed normalization; multi-line text arrives by paste — what the surface returns is what is sent), `shasum -a 256 <L review-get-msg-<n>.<c>.md>` into `Auth`, `Input target: none`, then §9. No refusal, no rewording, no confirmation question — control-looking text is payload here.
- (b) explicit `Use my next chat message` → `Input target: closure #n.c: message`; the reply ends: `Reply text for #n — your next chat message is posted exactly as written (a bare control word or a slash command is treated as a command; \`close #n\` re-opens the text box).`
- (c) explicit `Return to discussion without sending` → `Input target: none`, `Closure: open`, `Closure target` kept, `Auth` stays pending for `close #n`.
- (d) `timedOut` (any auto-selected option), cancel (§7 entry check), or `chatRedirect` → exactly as (c): no capture enabled, no payload, nothing posted. A `customInput` from any other prompt, or while `Input target` is not `reply-ask` for that cycle, is never a message.

`close #n` uses the open cycle's existing pending `Auth` row — never a second row: with a recorded `reply…` action and no message it re-opens the reply-text prompt; otherwise it re-offers the closure picker (append `re-asked <ISO>`; an explicit answer before the first receipt appends `answered <ISO> action …`; after a receipt only the remaining operation of the recorded action is left). `cancel` / "stop that" while an `Auth` is pending → `revoked (user)`. When a closure ends (`resolved`, `done …`, `declined`, `revoked`): `Closure target: none`, `Input target: none`, then handle `Pending`.

Input routing, checked in this order on every chat message:
1. A slash command, or a message exactly equal to one of onebyone's control words (`next`, `continue`, `back`, `jump to N`, `skip`, `later`, `pause`, `stop`, `resume`, `refresh`, `cancel`, `close #N`, `validate`), is a control, never payload. If `Input target` was `closure #n.c: message`, the capture ends (`Input target: none`, `Auth` stays pending) and the reply says `close #n` re-opens the text box.
2. `Input target` = `closure #n.c: message` → the message is the payload: `write` it byte-exact to `…-msg-<n>.<c>.md`, sha256 into `Auth`, `Input target: none`, then §9.
3. Otherwise, `Closure target` set and the message is about that item → discussion of the closure target (saved under that item), `Active` untouched.
4. Otherwise → discussion of `Active`. `Active` never changes because of a picker.

## 9. Remote calls

Before every call re-read the `Auth` row and refuse unless: PR = the pinned PR; `Key` is present in the pinned snapshot (`?q=` membership check); the cycle is the open one; status = pending. Before every request append its `attempt a · <op> · <ISO>` line; for `Reply` / `gh pr comment` add `since <ISO − 60 s as YYYY-MM-DDTHH:MM:SSZ>` and `pre-ids {<thread comment ids (Kind thread) | PR comment ids (comment|review)>}` from the current snapshot / last `ThreadComments`.

```bash
jq -n --rawfile query <Q> --rawfile body <L review-get-msg-<n>.<c>.md> --arg threadId <Key> '{query:$query, operationName:"Reply", variables:{threadId:$threadId, body:$body}}' > <L review-get-req-<n>.<c>.<a>.json>     # rule 5(b): body built losslessly from the message file, sent as-is
gh api graphql --hostname <host> --input <L review-get-req-<n>.<c>.<a>.json>     # no --jq: the whole response (data and any errors) stays in the tool output
jq -n --rawfile query <Q> --arg threadId <Key> '{query:$query, operationName:"Resolve", variables:{threadId:$threadId}}' > <L review-get-req-<n>.<c>.<a>.json>
gh api graphql --hostname <host> --input <L review-get-req-<n>.<c>.<a>.json>     # no --jq, as above
gh pr comment <canonical url> --body-file <L review-get-msg-<n>.<c>.md>          # Kind comment|review
```

- Order: `Reply` → receipt `replied <url> <ISO>` written (and its id added to `Expected`) → `Resolve` → receipt `resolved <ISO>` (`Expected` resolved true) → `Auth` done, closure ends (§8). Never resolve before the reply receipt. Thread already resolved: `Reply` alone → `done (already resolved)`. Comment/review: `gh pr comment` (stdout = the comment URL) → `replied <url> <ISO>` → `done (local)`.
- Success is exactly: `Reply` exit 0 and printed JSON with `data.addPullRequestReviewThreadReply.comment.id` (receipt fields `id databaseId url createdAt` from it); `Resolve` exit 0 and `data.resolveReviewThread.thread.isResolved` `true`; `gh pr comment` exit 0 printing the comment URL. A printed comment id is a receipt even if `errors` accompany it.
- Write each receipt to the ledger as soon as its success is read, before any further call or action; record the raw outcome of every attempt (exit code, and the response or error text as printed) on its attempt line.
- Every other outcome is uncertain — whatever its exit code, error text or JSON shape (including `Resolve` printing `isResolved` `false`); no outcome is classified as a safe-to-retry rejection. It always goes through the action-specific reconciliation below before anything is sent again: `Reply` / `gh pr comment` → the comment reconciliation and, for zero or several candidates, its picker; `Resolve` → the `Threads` `isResolved` read. `retry` or `close #n` while `uncertain` runs that reconciliation again first, never a plain repost. This is the exceptional failure path, not a routine approval.
- Uncertain `Reply` / `gh pr comment` → `Closure: uncertain` → reconcile: run `ThreadComments -f id=<Key>` (thread) or `Comments` (comment/review) under rule 5(a), then select candidates against the submitted string (the message file is the `variables.body` that was sent, and the `--body-file` content):

  ```bash
  jq --rawfile m <L review-get-msg-<n>.<c>.md> --arg v <viewer> --arg since <since> --argjson pre '<pre-ids as JSON array>' '[.[].data.node.comments.nodes[] | select(.id as $i | ($pre | index([$i])) == null) | select(.author.login == $v and .createdAt >= $since and .body == $m) | {id, databaseId, url, createdAt}]' <L review-get-thread-<n>.json>     # comment|review: .[].data.repository.pullRequest.comments.nodes[] on review-get-comments.json
  ```

  Exactly one candidate → receipt with its id/url, continue. Zero or several → `uncertain: <k> candidates`, nothing resent or resolved; set `Input target: closure #n.c: reconcile` and ask the reconciliation picker below (it waits in `Pending` while another input is open). These are genuine ambiguities, not routine approvals. Another author's identical body is never evidence.

  Reconciliation picker — the one exception to the two-option shape of §8: 2–5 authored options, no `recommended`; the runtime adds Other, so never author an Other-like option. Zero candidates:

  ```json
  {"questions":[{"id":"recon-<n>-<c>-<a>","header":"#<n> reply uncertain",
    "question":"#<n> — attempt <a> got no definite answer and no reply by you with exactly this text has appeared since. Nothing is sent unless you choose.",
    "options":[{"label":"Post again","description":"Sends the same message once more, as a new attempt."},{"label":"Leave unposted","description":"Nothing is sent; the closure stays uncertain and close #n checks again."}]}]}
  ```

  Two or more candidates (sorted by `createdAt`, oldest first; the question lists all k URLs numbered, the options show one page): up to 4 `Mark as posted: <url>` options, then `More candidates (<next>-<last> of <k>)` while candidates remain beyond this page, otherwise `Leave unresolved` — so k = 2–4 fits one page and k ≥ 5 pages through every match without dropping any. No `Post again` here: replies with exactly this text by you already exist. Example, k = 2:

  ```json
  {"questions":[{"id":"recon-<n>-<c>-<a>-p1","header":"#<n> reply uncertain",
    "question":"#<n> — attempt <a> got no definite answer; 2 replies by you with exactly this text appeared since: 1 <url1>, 2 <url2>. Choose the one this attempt posted. Nothing is sent.",
    "options":[{"label":"Mark as posted: <url1>","description":"Records this existing reply as the receipt; nothing is sent."},{"label":"Mark as posted: <url2>","description":"Records this existing reply as the receipt; nothing is sent."},{"label":"Leave unresolved","description":"Nothing is recorded or sent; close #n checks again."}]}]}
  ```

  Mapping, each only on an explicit selection without `timedOut`: `Post again` → the next attempt of the same operation under the same pending `Auth` (fresh `since`/`pre-ids` from the reconciliation file); `Mark as posted: <url>` → receipt `replied <url> <createdAt> (marked by user)` from that candidate, then the rest of the recorded action (`Resolve` for `reply+resolve`); `More candidates` → the same picker on the next page; `Leave …`, Other, `chatRedirect`, timeout, cancel → `Input target: none`, `Closure: uncertain` kept, `Auth` pending, nothing sent or recorded.
- Uncertain `Resolve` → `Closure: uncertain: resolve` → reconcile with `Threads` only (rule 5(a), `-prev` copy first; its other changes are merged as in §10), then `read local://review-get-threads.json?q=.[].data.repository.pullRequest.reviewThreads.nodes[] | select(.id=="<Key>") | {isResolved, resolvedBy}`: `true` → receipt `resolved <ISO> (reconciled, by <login>)`, `Auth` done; `false` → `failed: not resolved`, `Auth` pending, `retry` re-runs `Resolve` only. An existing reply receipt is kept; no message comparison and no `Post again` for a `Resolve`, including a silent resolve.
- A receipt, once written, prevents any replay.

## 10. Refresh / resume

On `refresh`, `/review-get` with an existing review-get ledger, or after compaction: §7 entry check, then the §1 rule-1 reads (nothing captured yet). Compare the target with the ledger `PR:`:
- no `<arg>`, and the checkout has no PR or the pinned one → keep the pin (`Worktree` records `none`/`yes`).
- target equal to the ledger `PR:` → keep the pin.
- target different (an `<arg>`, or the checkout's own PR) → stop, show both, ask once. Keep, or no explicit answer → the pinned PR stays (nothing of the other PR is captured; `Worktree: matches pinned PR: no`) and the refresh continues as "keep the pin". Switch → every pending `Auth` → `revoked (re-pin)`, archive the old PR (below), then a fresh §1 pin capture for the new canonical URL, §2, and a new ledger with `Crew: none yet` and an `Archived:` line listing every earlier namespace plus this one.

Keep the pin → §1 pin capture by the pinned canonical URL (after its `-prev` copy), §2 reads (rule 5a), merge.

Before a switch revokes or moves anything: switching is blocked while the old PR still has fix work in flight — any item in `planning|plan-review|waiting-on|dispatched|rework`, validation `requested|running`, or a watcher armed. Say "switch to <new url> waits until fix work for <old url> settles"; the pinned PR stays, discussion continues, and the switch is asked again when the user repeats it after that work settles.

Archive, before anything of the new PR is written — one unused namespace per switch, host included, so A→B→A→C never overwrites earlier evidence. Three separate steps, in this order:

1. Reserve the destination (one shell call) and note the printed path `<a>`:

   ```bash
   d="$(dirname "$(realpath local://onebyone.md)")"; s=<old host>-<old owner>-<old repo>-<old N>; k=1; while [ -e "$d/archive-review-get/$s-$k" ]; do k=$((k+1)); done; mkdir "$d/archive-review-get" 2>/dev/null; mkdir "$d/archive-review-get/$s-$k" && echo "$d/archive-review-get/$s-$k"
   ```

2. With the `edit` tool, add this line under the old ledger's title (`<s>-<k>` = the last path component of `<a>`): `Archived to: local://archive-review-get/<s>-<k>/ — local:// is session-rooted and moving does not rebind URIs, so every local://onebyone.md and local://review-get-… reference in this file means the same name under that prefix. The Crew: registry is not remapped: it is the run's live registry, still at its recorded path for crew status/crew cleanup <run>; crewit-<run>.copy.md in this archive is a read-only snapshot taken at archive time and is never passed to crew.` (With `Crew: none yet`, end the line after the first sentence.)
3. Move the owned runtime files and snapshot the registry (one shell call; `<a>` from step 1, `<registry>` = the absolute path on the old ledger's `Crew:` line):

   ```bash
   a=<a>; d="$(dirname "$(realpath local://onebyone.md)")"; ( cd "$d" && shopt -s nullglob && for f in onebyone.md review-get-{pr,viewer,threads,comments,reviews}.json review-get-{pr,viewer,threads,comments,reviews}-prev.*.json review-get-thread-[0-9]*.json review-get-msg-[0-9]*.[0-9]*.md review-get-req-[0-9]*.[0-9]*.[0-9]*.json; do if [ -e "$f" ]; then mv "$f" "$a/"; fi; done ) && cp <registry> "$a/crewit-<run>.copy.md"     # omit the cp with Crew: none yet
   ```

Only these runtime files move — never a `review-get-*` sweep: plans, baselines, review or validation reports and directories that share the prefix stay where they are, and so does every crew registry. Whoever reads an archived ledger (resume, a user question about history, the next archive) expands its `local://onebyone.md` / `local://review-get-…` references with the recorded prefix and never reads the session-root name, which may by then hold another PR's file; its `Crew:` registry path is used as written. Message bytes are never edited.

Merge by `Key`: new comments/reviews and unresolved threads not yet in the ledger (new, or reopened since they were skipped as resolved) → appended items with new numbers + "total is now T" (a node matching one of this session's receipts by id or url, a review container (§3), or a thread that is still resolved, is not a new item). Existing items: delta against `Expected` → explained entirely by receipts → no status change; otherwise (new ids by others, resolution flipped not by us, thread reopened) → `Status: revisit`, new Context lines, a new cycle on the user's next decision. Receipts are never replayed.

## Red flags

- A gh call outside §1/§2/§9, for another PR, or by a worker; any Git mutation; any `eval`/alternate capture route; capturing a pin for a PR not yet accepted.
- Treating timeout, silence, Other, `chatRedirect`, "resolve them all", or a control word as a picker answer; treating a chat control word as a reply payload; treating `customInput` from any prompt other than the pending `reply-<n>-<c>` as a message; enabling chat capture without the explicit `Use my next chat message` choice; keeping a cancelled prompt's `Input target`.
- Authoring a third option on the closure picker or the reply-text prompt (only the §9 reconciliation picker has its own shape); editing a message file; re-posting or re-resolving without reconciliation, or treating any error (body, code or JSON shape) as proof nothing happened; resolving before the reply receipt; counting `isResolved: false` as resolved; message reconciliation or `Post again` for a `Resolve`.
- Releasing a waiting fix, or marking a job `reported`, on a fresh-but-working wake; leaving a dispatched job without a watcher; launching a fix while validation is requested or running; validating while anything is queued or before the pass ends (unless `validate`); saying "fixed"/"validated" for a report, or "started" for planning.
- Overwriting a stage report, an archive namespace, or a run another root or session owns; giving a new run another run's registry path, or writing, moving or replacing an earlier run's registry; pointing crew at an archive copy; archiving anything beyond the listed runtime files; reading an archived ledger's references at the session root; switching PR while fix work is in flight.
- Classifying an unsuccessful mutation as a rejection that permits a direct retry; filtering a mutation response with `--jq`.
- Draining `Pending` before the turn's message or while an `Input target` is set; holding worker bookkeeping behind an open input.
- Advancing on a wake; changing Active because of a picker; building items from an incomplete snapshot; renumbering.
