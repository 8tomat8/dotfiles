---
name: dispatch-requires-vocabulary-check
description: "Every task dispatch must require reusing existing domain names, with new terms allowed only when the plan names them"
condition: "(?<![\\s\\S]*[Vv]ocabulary[\\s\\S]*)# Acceptance"
scope: "tool:task"
---

**Stop. This assignment has no vocabulary check.** Add one before `# Acceptance`, then dispatch.

The main domain model name drives every identifier for that entity through the whole call stack, so a reader can trace where a value came from.

Add this block to the assignment, or to the batch `context`:

- **Vocabulary:**
  - Every new variable, function, argument, const, field and type must reuse the existing domain name of the entity it holds. Grep or `find` the module and its callers first.
  - Use qualifiers, not new nouns. For `User`, that means `UserRow` (DB layer), `UserDto`, `created_user`, `banned_user`, `users`, `user_id`, `requesting_user`.
  - The entity must never become a synonym (`person`, `client`, `caller`, `customer`, `principal`, `actor`, `account`) or a vague noun (`entity`, `record`, `item`, `data`, `info`, `obj`, `payload`).
  - A value keeps the name it had at its source when it is passed on as an argument, parameter, field or return binding.
  - A new term is the last resort. It is allowed only if the plan's signatures or `Rules per job` name it. Otherwise the worker raises a `BLOCKER` instead of inventing a name.
- **Acceptance** must include: "no new domain term outside the plan; names stay the same across layers."

Planner and reviewer assignments need the same check: the plan names every new term, and the review flags any synonym drift.