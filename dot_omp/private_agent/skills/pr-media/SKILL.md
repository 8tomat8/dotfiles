---
name: pr-media
description: Use when adding a demo video, GIF or screenshot to a GitHub PR description or comment, or when an upload to github.com/user-attachments fails (browser "Page not found", no omp browser relay)
---

# PR media

`gh` uploads images and videos to `github.com/user-attachments` itself: `--attach` on `gh pr create`, `gh pr edit` and `gh pr comment`. A video renders as a native player. No browser, no orphan `pr-media` branch, no GIF conversion, no asking the user to upload by hand.

Check first: `gh pr edit --help | grep -q -- --attach`. Missing → the user upgrades `gh` (`brew upgrade gh`); do not fall back to a workaround.

| Goal | Command |
|---|---|
| Append to the current body | `gh pr edit <PR> --attach ./demo.mp4` |
| Place it inside the body | put `![](./demo.mp4)` where it belongs in the body file, then `gh pr edit <PR> --body-file <file> --attach ./demo.mp4` — the reference is rewritten to the asset URL |
| New PR | `gh pr create … --attach ./demo.mp4` |
| Comment | `gh pr comment <PR> --body-file <file> --attach ./demo.mp4` |
| Image alt text | `--attach './after.png#Activity after the fix'` (video takes none) |

Up to 50 files per command; repeat `--attach`.

## Rules

- Every line above is a GitHub write: Main runs it only after the Git picker that shows it exactly (rule 1, `skill://git-approval`). A worker never runs it; it returns the files and the proposed line.
- `--body-file` replaces the whole body. Build it from `gh pr view <PR> --json body -q .body` and keep bot footers verbatim.
- Partial failure exits non-zero but still updates the PR with the uploads that worked. Read the body back (`gh pr view <PR> --json body`) before any retry, or files get attached twice.
