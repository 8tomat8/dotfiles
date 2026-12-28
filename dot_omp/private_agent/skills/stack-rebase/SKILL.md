---
name: stack-rebase
description: Use when a user-role message begins "/stack-rebase invoked by the user — arguments:". Runs `gh stack rebase` on the checked-out branch's stack, resolves every conflict stop, stages and continues until done. Never pushes.
---

# stack-rebase

The typed `/stack-rebase` is the whole authorization (rule 7 of `~/.omp/agent/APPEND_SYSTEM.md`): Main runs `gh stack rebase`, `git add`/`git rm` of resolved paths and `gh stack rebase --continue` **itself**, at once — no Git picker, no per-step approval, no pre-flight audit, no helper scripts. A chef project coordinator does the same.

If the loaded rule 7 does not name `gh stack rebase`, the session predates this version: say "restart this session (`/restart`) and type `/stack-rebase` again", run nothing.

## Arguments

|Arguments|Command|
|---|---|
|empty|`gh stack rebase`|
|`upstack` / `downstack` / `no-trunk`|`gh stack rebase --upstack` / `--downstack` / `--no-trunk`|
|`remote <name>` (combinable with the above)|adds `--remote <name>`|
|`continue`|resume a stopped rebase at step 2|
|`abort`|`gh stack rebase --abort`, then report|
|anything else|one question, run nothing|

## Flow

1. **Start.** Run the command (bash, generous timeout). The only pre-check: `git status --porcelain` must be empty — if not, list it and stop (never stash). Exit 0 with no stop → step 4. Non-conflict failure → report gh's output verbatim and stop.
2. **Conflict stop.** Conflicted paths = `git diff --name-only --diff-filter=U`. Also note paths gh/Git printed as resolved by `rerere` ("Resolved … using previous resolution") — check them like the rest.
   - **Generated file** (the repo has a recipe that writes it — `just --list` or its `AGENTS.md` names it —, e.g. the OpenAPI file and the client types generated from it): resolve its source conflicts first, then run the recipe.
   - **Anything else**: one `merge` task for all conflicted paths of this stop. Its prompt restates rules 1–3 verbatim (rule 4) and says: edit files only, no Git writes, read sides with `git show :1:<p>` / `:2:<p>` / `:3:<p>` (ours = rebased stack so far, theirs = the commit being replayed), keep both intents; report each path resolved or `BLOCKER semantic` with both intents.
   - **`BLOCKER semantic`** → one question to the user showing both intents and the options; apply the answer.
3. **Stage and continue — immediately, no approval.** Verify no conflict markers remain (`git diff --check` clean for those paths; `grep -nE '^(<<<<<<<|=======|>>>>>>>)'` empty). Then `git add -- <paths>` (`git rm -- <path>` for a resolved deletion) and `gh stack rebase --continue`. Stops again → step 2. A stop that is not a conflict (empty commit, hook refusal, signing failure) → report verbatim and stop; signing: rule 2, no workaround.
4. **Done.** Report per layer: branch, old → new head (`git rev-parse`), conflicts and how each was resolved, any question answered. Last line: `Push is yours: gh stack push --remote <remote>` (Main runs it after its Git picker, rule 1). Stop (rule 3).

## Never

`gh stack push`/`sync`/`submit`, raw `git rebase`/`commit`/`reset`/`stash`/`clean`/`checkout`, `--no-verify`, signing or config changes, `gh stack rebase --abort` unless the user asked, Git writes by workers.
