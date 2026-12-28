---
name: pr-description
description: Use when writing or rewriting a pull request description or body (gh pr create, gh pr edit --body, gh stack submit), or a commit body that becomes one.
---

# PR description

Write for a teammate who has not seen the work. Simple words, short sentences, one idea per bullet. No internal codes (P1, Q4, F1), no job or worker names, no file-by-file changelog.

## Format

```markdown
## What this does

One or two sentences: what the user or the system can do after this PR that it couldn't before. Say which half this is, the backend or the app, by the name the repository gives it, when the feature spans PRs.

Why it is needed, in one short paragraph, when that isn't obvious.

## How it works

A mermaid `sequenceDiagram` or `flowchart` when more than two parties or steps are involved; otherwise skip the diagram.

- 2–4 bullets: the shape of the change (new endpoint or action, what it reuses, limits).

## Safety            ← only when the PR touches money, keys, auth or user data

- **Bold claim.** One sentence on why it holds.

## Other changes

- Each side change in one line, including any contract or error-format change a client could notice.

## Tests

- What the tests prove, not which files hold them.

## Not in this PR

- Follow-ups and open checks, each one line; link their tickets.

Linear: [<issue id>](<the issue's own URL, as Linear or an earlier PR of the repository gives it>)
```

## Rules

- Drop a section that would be empty; never write "None".
- Name types, endpoints and error codes in backticks only where a reader needs them to find the code.
- Keep bot footers (gh-stack's and any other) that are already in the body: replace only the text above the first `---` line.
- Show the rendered description to the user before posting it; the post itself goes through the Git picker (`skill://git-approval`).
