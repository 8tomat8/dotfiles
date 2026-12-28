---
name: bank-questions
description: Use when you need the user's answer to anything (bank the question instead of asking in the middle of work), when the user asks what is waiting for them (/qq, "questions", "anything open for me?"), when a worker, planner, nested coordinator or chef reply hands you a question for the user, or after compaction while a questions ledger exists.
---

# Bank questions

Every question to the user lives whole in one file per session, the questions ledger, and is displayed from that file: never from memory, never by a reference. The rule is APPEND_SYSTEM "Questions to the user"; this skill is how.

## Ledger

`<bank>` = `~/.omp/agent/skills/onebyone/bin/obo "$(realpath local://questions.json)"` — obo, the ledger tool of `skill://onebyone`, on a ledger of its own. `local://questions.md` is its generated view; its first two lines say `onebyone.json` and "One by one": obo's fixed text. "Ledger commands" and "Recovery" of `skill://onebyone` hold here as written: only `<bank>` writes either file; one call at a time, never in parallel or in the background; exit codes as there. `local://onebyone.json` (`/onebyone`, `/review-get`, `/review-check`) is another ledger: its items are not banked again.

An item is one question. Its title is `<kind> — <short title>`, the kind first:

- `blocking` — work the user asked for cannot go on without the answer.
- `optional` — you went on with a default; the answer may change it.

| field | holds |
|---|---|
| `Point` | what is being decided, in one or two sentences. The first sentence is the question's row in the table (Display): plain words that stand alone, at most 90 characters, with no label, id or option letter in it |
| `Context` | which project or job, why it comes up now, the evidence |
| `Options` | one line per option: `A — <the actual wording, value, command or layout>: <what choosing it changes>` |
| `Recommendation` | your pick and why; `none` when you have none |
| `Views` | what the user has to see: the text, diff or table itself; an image or rendering as an absolute file path, one per line |
| `Blocks` | `blocking` only: the job, phase or step that waits |
| `Default taken` | `optional` only: what you did meanwhile |
| `Source` | a passed-on question only: the job, its tab reference and report file; or the project, relay id and reply file |
| `Key` | a passed-on question only: `<job or project>/<short title>`, or `<job or project>/<n>/<short title>` when the heading of its block gives the source's own number `<n>` (Passed on); obo refuses a second item with the same `Key` |
| `Displayed` | `<ISO time> at rest`, `<ISO time> on request` or `<ISO time> on an unclear answer` — when it was last displayed, and at which moment (Display, Answer); `no` — it changed since then and is displayed again at rest |

Status is obo's: `pending` — not answered; `discussed` — answered; `deferred` — the user said later; `revisit` — answered, and the answer no longer fits.

A question that changes after it was banked — a field, its kind, its status back to `revisit` — gets `Displayed` set to `no` in the same `<bank> batch` as the change. obo changes only the field it is told to: without that, a changed question that was displayed once comes back in the count and never in a display at rest. In a batch a text goes in as `--text` (a JSON string holds quotes and newlines) or `--file <path>`; `--file -` is refused there.

## Bank

Before a question is shown anywhere. The first question creates the ledger, every later one is an item (`item` exits 3, `no ledger` → use `init`); each call ends with the summary:

```bash
<bank> init --json - <<'EOF' && <bank> show summary
{"title": "Questions for the user — settings",
 "header": {"Resume": "display questions only at rest or when the user asks; count them in the questions line"},
 "items": [{"title": "blocking — Pop-up wording",
   "fields": {"Point": "Which wording does the passkey pop-up use?",
              "Context": "project settings, PR #42; job ui-copy ships the pop-up and waits for this.",
              "Options": "A — \"Save changes?\": the wording the settings screen already uses\nB — \"Keep your edits?\": softer; a second wording in the app",
              "Recommendation": "A — one wording across screens",
              "Views": "/abs/path/popup-a.png\n/abs/path/popup-b.png",
              "Blocks": "job ui-copy"}}]}
EOF
<bank> item --json - <<'EOF' && <bank> show summary
{"title": "optional — Layout of the passkey list",
 "fields": {"Point": "Is the passkey list shown as rows or as cards?",
            "Context": "project settings, PR #42; job ui-list built the list as rows and goes on. The design file has no passkey list. A change after the job costs one more job.",
            "Options": "A — rows: one line per passkey, its name left and \"Remove\" right; no last-used date\nB — cards: one card per passkey, \"Last used <date>\" under its name and \"Remove\" at the bottom; about three times the height",
            "Recommendation": "A — the devices list on the same screen is rows",
            "Views": "A — rows:\n  MacBook Pro               Remove\n  iPhone 15                 Remove\nB — cards:\n  +------------------------+\n  | MacBook Pro            |\n  | Last used 2 Dec        |\n  | Remove                 |\n  +------------------------+\n  (one such card per passkey)",
            "Default taken": "A (rows) — job ui-list built it that way",
            "Source": "job ui-list · /abs/path/ui-list.report.md", "Key": "ui-list/Layout of the passkey list"}}
EOF
```

- The same passed-on question again (a rewritten RESULT, a second wake): exit 4, `Key already in the ledger (item <n>)` → nothing to add. Its content changed → one `<bank> batch`: `set <n> <Label> --history <tag> --text <T>` per changed field, and `set <n> Displayed --text no`.
- An image, or a drawing first made in chat: `write` it to `local://questions-views/<name>.<ext>` and put `realpath` of that into `Views`.
- An `optional` question that starts to hold work back: one `<bank> batch` — `set <n> title --text 'blocking — <short title>'`, its `Blocks`, and `set <n> Displayed --text no`.
- Then go on with every piece of work that does not need the answer.

## Questions line

While an item is `pending`, `revisit` or `deferred`, every message that ends your turn ends with this one line, counted from the last `<bank> show summary`:

`Questions for you: <N> (<b> blocking · <o> optional · <d> deferred) — /qq`

`<b>` and `<o>` count the `pending` and `revisit` items by kind, `<d>` every `deferred` item, `<N>` is their sum. A part that is 0 is left out; no such item → no line. Anywhere else — a wake report, a status table, a `todo` item, a reply to a reminder — a question is named `question <n> — <short title>` at most: never restated, never asked.

## Display

Two moments, and the reply to an answer that was not clear (Answer); no other:

1. **At rest** — your turn ends and nothing you started for the user's requests is still running: no worker, no watcher on a worker, no relay waiter, no background command. A standing watch for other people's requests (`chef watch`, of `skill://chef`, a local skill that is not in the public dotfiles) does not count. Displayed, when at least one `pending` or `revisit` item has a `Displayed` that is missing or `no`: the table, and no question whole. No such item → no table.
2. **The user asks** what waits for them — `/qq`, or any wording —, at any moment, in the middle of a run too. Displayed: the table, under it the first question, whole; from there one by one.

How:

- From the ledger, never from memory. The rows of the table, in one sequential bash call — per item its number, status, title, the first line of `Point`, and `Displayed`:

  ```bash
  <bank> show summary && jq -r '.items | to_entries[] | select(.value.fields.Status != "discussed") | [(.key + 1), .value.fields.Status, .value.title, ((.value.fields.Point // "") | split("\n")[0]), (.value.fields.Displayed // "no")] | @tsv' "$(realpath local://questions.json)"
  ```

  `jq` only reads the ledger; `<bank>` stays its only writer. A question whole: `<bank> show <n>`, or what `<bank> goto <n>` prints.
- **The table** — one row per `pending`, `revisit` and `deferred` item: `blocking` first, then `optional`, then `deferred`, by number within each. Nothing else of a question:

  ```markdown
  | # | Severity | Question |
  |---|---|---|
  | **2** | **blocking** | **Which wording does the passkey pop-up use?** |
  | 1 | optional | Is the passkey list shown as rows or as cards? |
  | 3 | deferred | Which icon does the empty passkey list show? |
  ```

  `#` is the item's number. `Severity` is its kind, or `deferred` for a `deferred` item. `Question` is the first sentence of its `Point`, in the ledger's words; longer than 90 characters → cut at a word, with `…`. A row is bold when its question is new or changed: `pending` or `revisit`, with `Displayed` missing or `no`. When the table has bold and plain rows, one line under it: `Bold: new or changed since you last saw it.` No options, no context, no views and no answer line with the table: it lists the questions, it does not ask them.
- **One by one** — the pace of `skill://onebyone` on this ledger, each question as a `skill://show-me` view (read its "Visuals" and "Highlighting" before the first one). One question per message:
  - Which one: `/qq`, or the user asks in words → the first row of the table that is not `deferred`. `/qq <n>`, "back to <n>", a number → that one. No ledger (exit 3), or no row → say so in one line.
  - Its shape: the heading as obo prints it (`### <n>/<T> — <kind> — <short title>`); `Point`; `Options` as a table, one row per option — its letter, the option, what choosing it changes —, with the ledger's words in the cells; `Recommendation`; each of `Views` as the show-me visual that fits it — a diff as a `diff` fence, a comparison as a table, a layout or code in a fence of its language, an image as `<img src="<absolute path>" alt="<what it shows>">` alone on its line; `Context`; `Blocks` or `Default taken`. Whole: show-me shapes the fields and drops none. Then the line `Answer in your own words or by letter · "later" defers it · "next" shows the next one · anything else, and they all stay banked.`
  - Moving: after an answer or "later" (Answer), the next `pending` or `revisit` row in the table's order, the same way. "Next" with no answer: the same move, and nothing is marked. Every move is `<bank> goto <n>` — never `<bank> next` or `<bank> skip`, which mark the question they leave. One `<bank> batch` can hold the record of an answer, the `goto` and the `Displayed` of the question it prints. No such row after it → say in one line that this was the last one; the questions line says what is still open.
  - A message that is none of these ends the pace: nothing is marked, and every question stays as it is (Answer). You never wait for an answer, and an answer to one question leaves the others as they are.
- An `ask` form instead of a question in chat — one by one only, for a question whose options are fixed: the form holds that whole question. Only while nothing you started for the user's requests is still running (the test of moment 1): an `ask` holds your turn until the user submits or cancels. While work runs, every display is text in chat — the one the user asks for, and a question shown again for an unclear answer (Answer). Never on your own at rest: there the table is the display. A picker whose shape a skill fixes is not this form and keeps its own moment (APPEND_SYSTEM "Questions to the user"). A form the user cancels, or one that timed out (`timedOut`), is no answer, whatever it had preselected (Answer).
- After a display, at either moment and one by one too, in the same turn: one `<bank> batch` that sets `Displayed` on each item it showed — a bold row of the table, a question shown whole — to `<ISO time> at rest`, or to `<ISO time> on request` when the user asked. Nothing else of the item changes: no status, no cycle. Without it a row the user saw stays bold, and the table comes back, unchanged, at the next rest.

## Answer

- An answer: `<bank> cycle <n> --file -` with `<the chosen option, written out> — user: "<the user's words for this question, verbatim>"`. "Keep the default" is an answer. Then act on it. A changed answer is a new cycle.
- A passed-on question: after the cycle, hand the user's words to its `Source` by that source's own channel (crewit section 9a; chef §7 Relays) — verbatim, and with them what they answer: the source's own number for the question when its `Key` holds one (`<job or project>/<n>/<short title>`), the question's short title as the source wrote it, and the line of `Options` the answer names, quoted. A number in the user's words is this ledger's: the source numbers its own questions, so `3: A` alone can pick another question there. A chef writes all of it into the chef note under the user's words; a crew coordinator into the assignment, under the user's words.
- An answer that reaches you that way — a relay with a chef note, an assignment whose TASK begins `USER (verbatim):` — belongs to the item it names, when that item is open (`pending`, `revisit` or `deferred`): the item with that number in your own ledger, when the note or the body gives your number and that item's short title is the one named with it; the open item with that short title, when no number is given. Never to the item a number in the user's words would give. Look at the item before the cycle (`<bank> show <n>`): obo records a cycle on a closed item too. The item it names is closed (`discussed`) — withdrawn, or answered already → no cycle, and you do not act on the answer: your reply or RESULT says how the question was closed and quotes its last `Decision`. A withdrawn question is not opened again by an answer that was on its way. Only words that say they change an answer given before are a changed answer (a new cycle, above). Nothing named, a number and a title that are not one item's, or a title alone that two open items carry → not clear (below).
- "Later", said of a question: `<bank> set <n> Status --text deferred`.
- No answer — the user drops the questions, or some of them, and turns to something else: at any point (after a display, in the middle of answering, in the one-by-one pace, after you showed a question again for an unclear answer, on an `ask` form) and in any wording ("drop it", "not now", or simply another request). Nothing is recorded: no cycle, no status change, no `next`, no `skip`. Those items stay as they are, banked and counted in the questions line. Take up what the user turned to, and go on with every piece of work that is already clear. Do not wait, do not ask again, do not repeat the questions: they come back when the user asks (`/qq`), and as rows of the table at the next rest that has a new or changed question. A `blocking` question holds back only what its `Blocks` names, never the rest of the work.
- Not clear which question or option the user means: no cycle — the item stays open, and so does every item the answer may mean. One `<bank> batch`: on that item, or on each item the answer may mean, `set <n> Context --append --text 'Unclear answer — user: "<the user's words, verbatim>"; in doubt: <the options in doubt, written out>'`; on the one item your reply shows whole, `set <n> Displayed --text '<ISO time> on an unclear answer'`. Your reply shows that question at once, whole and in the shape of One by one (Display), from the ledger (`<bank> show <n>`), with that line in its `Context`: the one display outside the two moments. An answer that may mean more than one item: the first of them in the table's order is the one shown whole; under it, one line for each of the others — `question <n> — <short title>: <what in the user's words may point to it>` —, never a second question whole. Once per unclear answer, in the middle of work too: you do not wait for the reply and do not ask a second time — the work that is clear goes on, and the item stays open and counted until the user answers it (no answer, above).
- No longer needed: `<bank> cycle <n> --text 'withdrawn — <reason>'`. Answered, but the ground changed: one `<bank> batch` — `set <n> Status --text revisit`, each changed field with `--history <tag>`, and `set <n> Displayed --text no`; it is displayed again at the next rest.

## Passed on

The question block is the same labels as text:

```
### Question — <blocking|optional> — <short title>
Point: <what is being decided>
Context: <which project or job, why now, the evidence>
Options: <one line each: A — <the actual wording, value, command or layout>: <what choosing it changes>>
Recommendation: <your pick and why, or none>
Views: <the text, diff or table itself; an image as an absolute file path>
Blocks: <blocking only: the job, phase or step that waits>
Default taken: <optional only: what you did meanwhile>
```

- You write one — as a worker, a planner, a nested coordinator, or in a `chef reply`: the block, whole, in your RESULT, plan or reply. A nested coordinator and a project coordinator bank it in their own ledger first — a copy they pass on is banked already — and write that item's number into the heading: `### Question <n> — <blocking|optional> — <short title>`. The number is the question's return address: two of their questions can carry one short title, and the receiver's `Key` and the answer on its way back go by it. A worker and a planner have no ledger: their blocks in one report carry different short titles.
- You receive one: bank it as written, with `Source` and `Key`. A report that puts a question to the user by one line or by a reference only: the job goes back to its author as rework — unless that report already holds all the user has to see; then you write the question yourself. A BLOCKER you settle yourself (a specialist to dispatch, a scope or plan change) is no question: nothing is banked, and nothing goes back for a missing block (crewit section 9a). A relay reply with such a gap: bank what is there, and `Context` says what is missing.
- A copy is closed when the user's answer went back to its source, or when the source reports it settled: `<bank> cycle <n> --text 'answered at the source — <where>'`.

## Resume

After a compaction, a resume or a restart, before your first turn ends: `<bank> show summary`. Exit 3 (`no ledger`) → nothing is banked. A compaction handoff names `local://questions.md` and the questions line.

## Red flags

- A question shown, or an option named, by reference only (`BC1 or BC2?`, `option 2`, `D1–D6`).
- Stopping, or an `ask`, in the middle of work for a question that could be banked; waiting for an answer, or asking again, after the user turned to something else; work that no question blocks held back because one is open; a cancelled or timed-out `ask` form taken as an answer; `next` on a question that was not answered.
- A question's text in a wake report, a status table or a `todo` item; a display repeated after every turn; a whole question at rest, where only the table belongs; two whole questions in one message.
- A display from memory; a turn that ends without the questions line while an item is `pending`, `revisit` or `deferred`.
- `questions.json` or `questions.md` changed by anything but `<bank>`.
- An answer handed to its source by this ledger's number alone (`3: A`); a changed question left with its old `Displayed`; a question shown again for an unclear answer more than once, or anywhere but in the reply to that answer; a BLOCKER you settle yourself banked as a question.
