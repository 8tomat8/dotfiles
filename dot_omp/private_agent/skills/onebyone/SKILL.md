---
name: onebyone
description: Use when the user invokes /onebyone (or /obo), requests a one-at-a-time discussion of findings or ideas, or resumes that discussion after compaction.
---

# One by one

Help the user discuss one topic at a time without losing the larger goal or any items. A topic is an item: the ledger and obo say item.

## Start or resume

Read `local://onebyone.md` first. If it exists, resume the saved topic; do not rebuild or reset the list. If it exists without `local://onebyone.json`, it is a legacy ledger: see Legacy ledger, below.

Otherwise, collect all relevant findings, comments, questions, or plan points from the available conversation. Group closely related items before numbering, preserving every underlying point and its evidence. If the scope is unclear or information is missing, ask one focused question rather than guessing.

Save the full list (`<obo> init`, Ledger commands below) before presenting the first topic. Do not dump the list into chat.

## Present and discuss

Use this structure, omitting fields that add nothing:

```text
### 5/12 — Topic title
Point: What we are discussing.
Context: Relevant evidence, reasoning, or uncertainty.
Why it matters: How this affects the main goal.
To discuss: The question or decision for this topic.
Related: Other item numbers, with a short explanation if useful.
```

Present only the current topic, then wait. Answer follow-up questions clearly and record corrections without advancing. Keep the current progress heading during the discussion. Reviewing or agreeing with an idea does not authorize implementation.

| User intent | Action |
|---|---|
| Next / continue | Mark current topic discussed; advance to the next pending topic, then any needing revisit |
| Question / correction | Stay on this topic; answer and update the notes |
| Back / jump to N | Move to that item without changing other items' status |
| Skip / later | Mark deferred, not deleted; move on |
| Pause / stop | Save the position and leave this mode |
| Resume / `/onebyone` | Read the saved record and continue there |

Keep item numbers stable. Progress is the current item's number out of the total, not a completed count. Append new topics and announce the new total. Record changed decisions and their reasons; flag affected earlier topics for revisit. Do not silently drop or renumber items.

When no pending or revisit items remain, report that the pass is finished and identify any deferred or unresolved item numbers. Do not call them resolved.

## Ledger commands

`<obo>` = `~/.omp/agent/skills/onebyone/bin/obo "$(realpath local://onebyone.json)"`. Text goes in with `--text '<short>'`, or with `--file <path>` / `--file -` (stdin, quoted heredoc) for anything holding quotes, backticks, `$` or newlines. Addresses: `header`, `<n>` (item), `<n>.<c>` (cycle). One `<obo>` call at a time: never two in parallel tool calls or in the background (there is no lock).

The ledger has three levels — the header, items, and an item's cycles. A level is a list of fields in the order they were first written, each rendered `Label: text`. A field written with `row` is a row list: numbered lines `Label <i> · text` that can only be appended. A cycle is `Cycle <n>.<c> — Decision: …` with its own fields and rows. The view starts `Status: active|paused|finished · item <i>/<T>`; that item is `Active`. obo owns these labels: header `Status`, `Archived to`, `Legacy ledger`; item `Status`, `Key`; cycle `Decision`; `History` anywhere. Every other label is yours.

| Action | Command |
|---|---|
| Save the first list | `<obo> init --json <file\|->` (init JSON below) |
| Show the current item, one item, the list | `<obo> show` · `<obo> show <n>` · `<obo> show summary` |
| Next / continue | `<obo> next` — marks the Active item discussed, moves Active to the next pending item, then to one needing revisit; prints it, or `pass finished` |
| Skip / later | `<obo> skip` — the same with deferred |
| Back / jump to N | `<obo> goto <n>` |
| Question / correction, notes | `<obo> set <n> <Label> --file -` replaces the field; `--append` adds a line to it; `--history <tag>` keeps the replaced line as a `History` row |
| Flag an item for revisit | `<obo> set <n> Status --text revisit` |
| A decision, or a changed decision with its reason | `<obo> cycle <n> --file -` — appends `Cycle <n>.<c> — Decision: …` and marks the item discussed. It does not move Active and authorizes no implementation. Its fields: `<obo> set <n>.<c> <Label> …` |
| Something that must only grow (a receipt, attempts) | `<obo> row <address> <Label> --file -` appends a row and prints its number; `--append` extends the last row with ` · text` |
| New topic | `<obo> item --json <file\|->` — `{"title": "…", "fields": {…}}`; prints the new total |
| Goal, scope, other header fields | `<obo> set header <Label> …` |
| Pause / resume | `<obo> set header Status --text paused` / `--text active` (`finished` is derived: no pending or revisit item) |
| A decision or incident that spans items | `<obo> log --file -` |
| Several writes that belong together | `<obo> batch --json <file\|->` — a JSON array of command lines, each an array of strings as typed after `<obo>` (`set row next skip goto item cycle log`); all are saved together or none |
| Archive | `<obo> archive` — the ledger moves to an unused `local://onebyone-archived-<ISO>` name. `<obo> archive --to <prefix> --file -` — creates the first unused `local://<prefix>-<k>/`, records `Archived to: local://<prefix>-<k>/ — <text>`, moves the ledger and its `Legacy ledger` file there, prints the directory |

```bash
<obo> init --json - <<'EOF'
{"title": "ABC-1003 sub-tasks",
 "header": {"Goal": "agree the sub-tasks; after the pass: create the approved ones", "Scope": "findings of the fee research", "Resume": "read this file and continue the Active item; never advance automatically"},
 "items": [
  {"title": "Daily cap bypass", "fields": {"Point": "the new-window branch skips the cap check", "To discuss": "reject a single cost above the cap?"}},
  {"title": "Exact fee metering", "fields": {"Point": "flat 10k is wrong for 3-signature transactions"}},
  {"title": "Prefund aggregate cap", "fields": {"Point": "transfers are checked one by one"}}]}
EOF
<obo> show
<obo> set 1 Context --append --file - <<'EOF'
user: a slight overspend is fine — `ON CONFLICT` stays, costs $0
EOF
<obo> cycle 1 --text 'no ticket — "merge it into item 3"'
<obo> next
<obo> skip
<obo> goto 1
<obo> set 2 Status --text revisit
<obo> row 3 Sources --text 'local://abc1003-fees.md'
<obo> item --json - <<'EOF'
{"title": "Rent re-funding", "fields": {"Point": "close-then-refund farming"}}
EOF
<obo> batch --json - <<'EOF'
[["set", "3", "Related", "--text", "1 (shared reservation point)"],
 ["set", "header", "Status", "--text", "paused"],
 ["log", "--text", "paused by the user before item 3"]]
EOF
<obo> set header Status --text active
<obo> show summary
<obo> archive
```

Init JSON — `title` and `items` are required, the rest is optional; a value is text, or an array of texts for a row list:

```json
{"title": "…", "Active": 1,
 "header": {"Status": "active", "Goal": "…; after the pass: …", "Scope": "…", "Resume": "…"},
 "items": [{"title": "…",
            "fields": {"Status": "pending", "Key": "…", "Point": "…", "Context": "…", "Why it matters": "…", "To discuss": "…", "Related": "…"},
            "cycles": [{"Decision": "…", "<Label>": "…", "<Row label>": ["…", "…"]}]}],
 "Decisions & incidents": ["…"]}
```

Rules obo enforces in every ledger: item, cycle and row numbers are positions and never change; nothing is deleted; `Key` cannot change and is unique among items; a `Decision` cannot be edited; rows only grow; a field of an earlier cycle may still change, and obo keeps the replaced line in that cycle's `History`; `Active` moves only with `next`, `skip`, `goto`.

Exit 0 = saved; the written line is printed. 1 I/O error, nothing saved · 2 usage · 3 no such ledger, item or cycle · 4 refused, the message names the rule · 5 the files were changed outside obo, nothing saved · 6 **saved**, one follow-up command named in the message.

### Recovery

- Exit 6: the write is saved. Run the command the message names (`<obo> render`, or the printed `mv`/`rm` lines after an archive). Never repeat the command that returned 6.
- Exit 5: nothing was saved; `onebyone.md` or `onebyone.json` was changed outside obo, or a write was interrupted. (1) `<obo> render` — it moves the file it found, unchanged, to `local://onebyone-view-<ISO>.md`, prints `kept <path>`, and writes the view from the ledger. (2) `diff` the kept file against `local://onebyone.md`. (3) Make the ledger say what should stand with obo commands; a difference obo refuses (a changed `Key` or `Decision`, a removed row) is not forced: `<obo> log` it and tell the user. (4) Repeat the command that returned 5. No remote or irreversible action between the exit 5 and step 3.
- A command that ended without an exit code (killed, timed out): `<obo> show <n>` first; repeat it only if its line is not there.
- `obo` did not start (a message that does not begin `obo:`): a failed save; say so.

### Legacy ledger

`local://onebyone.md` without `local://onebyone.json` was written by hand before obo existed. If it is only to be archived: `<obo> archive`. To continue it:

1. Read it in full. `write` its content as init JSON to `local://onebyone-init.json`: every item in order with its title, `Status` and fields; every `Cycle` with its `Decision` and fields; every line that must never change (a receipt, an attempt, an authorization) as a row; `"Active"` = the current item. Copy every `Key`, `Decision` and row character for character.
2. `<obo> init --import --json "$(realpath local://onebyone-init.json)"`. obo checks the JSON first — every `Key`, `Decision` and row must occur verbatim in the legacy file — and on a refusal nothing is touched. On success the ledger is saved, the legacy file is moved unchanged to `local://onebyone-legacy-<ISO>.md`, and the header records it as `Legacy ledger`.
3. Compare the new `local://onebyone.md` with the legacy file item by item: number, title, `Key`, `Status`; per cycle its `Decision`, every field, and every row under the same cycle; the header fields; the Active item. Not the counts. Correct a difference with obo commands. One that obo cannot correct (a row under the wrong cycle): `<obo> archive`, `mv` the `onebyone-legacy-<ISO>.md` file back to `onebyone.md`, start again at 1.
4. `<obo> log` the conversion; tell the user in the next reply. No remote or irreversible action before step 3 is done.

## Keep a durable record

The ledger is `local://onebyone.json`, written only by `obo` (Ledger commands above). `local://onebyone.md` is its generated, read-only view, rewritten by every command; read it, never write it. Never change either file with `edit`, `write`, `sed`, `perl`, `python` or a redirect, and never grep to confirm a write: a command prints the line it wrote. The ledger must contain:

- The session's main goal, scope, and what work resumes after this discussion.
- Whether the review is active, paused, or finished; the current item and total.
- Every numbered topic, including constituent points, details, sources, and uncertainty—not just titles.
- Each item's status: pending, discussed, deferred, or revisit.
- Decisions, user corrections, why decisions changed, open questions, and related item numbers.
- A short resume instruction: read this file and continue the current topic without advancing automatically.

Save updates before replying or navigating. A non-zero exit of `<obo>` is a failed save unless it is 6 (saved; Recovery above). If saving fails, say so; do not claim the notes or progress were saved. Discussion notes may be edited; unrelated work requires the user's request.

`local://` is stored with the current OMP session and survives compaction and resuming that session. After compaction, read the file before continuing; `/onebyone` resumes it. Include its path, the main goal, and current item in any compaction handoff. Do not rely on memory or a last-minute automatic snapshot.

A new session does not share this record: resume the original session or use a record the user supplies. Never guess another session's file. If explicitly starting a new review in the same session, archive the old ledger first (`<obo> archive`). In `--no-session` runs, warn that storage is temporary.
