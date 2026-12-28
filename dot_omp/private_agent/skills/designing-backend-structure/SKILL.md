---
name: designing-backend-structure
description: Use when designing, planning or reviewing the code structure of a backend service feature — service methods, an external provider integration, domain types, state machines, tables, webhooks, background tasks, error mapping, API shapes — before the plan or code is written, or when a design is hard to trace, repeats DB fetches or provider calls, has needless loops or states, helper types, free functions, side stores or per-feature error enums.
---

# Designing backend structure

## Overview

A feature is readable when every value has one owner, one type and one name, each layer does only its own job, and each trigger reads what it needs once. **Map the entities and triggers first** to find the IO, loop and state problems while they cost nothing. Then design the owners and types, and the functions fall out. Fewer layers, fewer types, fewer checks: the service trusts its own state, and the provider checks its own rules.

The repo's written rules (`AGENTS.md` or equivalent) still apply. This skill is the order in which to apply them at design time. Cite rule ids in the plan if the repo has them. **If a step here conflicts with a written rule, the rule wins.** Name the conflict in the plan's open questions.

## The design pass (in order; write each answer down)

**0. Can the provider do it?** Read the provider's SDK or OpenAPI spec for the exact calls and fields before designing. If the feature can't be expressed, that is the plan's first open question, not a workaround.

**1. Relation map: draw it before choosing structure.** Cover the existing code the feature touches plus the planned parts. For planned parts, use function names where there is no file:line yet. Neighbours that run in the same loop (other handlers in a `for product in …`) count toward IO totals, but their own issues go under *Outside scope*.
- **Triggers:** every entry point: client HTTP, provider webhook, background task tick/retry, event sink, another service's call into this one, startup.
- **Entities:** every struct, enum, table and provider object involved. Mark each as *persisted* (column, JSON key, task step) or *derived*. List variants only for persisted state enums and for derived enums a branch decides on; skip pure return/decision enums.
- **Edges:** follow each trigger down to the boundary (DB or external API). Label each edge `call | trait | task | event | webhook | push`. Flag single-caller functions in the touched code only.
- **IO per trigger:** DB loads, DB writes and external calls, in order. Cite the line where the IO happens, plus the call path from the trigger when it sits deeper. Assume the state that makes the most IO and say which one it is.
- **Fetch-once:** for each entity loaded more than once per trigger, name the one load point: the top of the entry function, or the value the webhook handler already holds. Also name the type passed down and the inner functions that become pure (no IO). A live re-read stays only where data leaves the service (submit to a partner, share with a third party) or where a documented design needs it (cite it). State why for each one you keep.
- **State audit:** for every persisted state enum, note:
  - who sets each variant, and which variants are terminal;
  - no-op arms (a decision mapped to `Unchanged`);
  - variants every match handles the same way;
  - fields derivable from other fields;
  - JSON keys that pick the flow;
  - polls and loops that can never reach an output;
  - two entry points that drive one state machine;
  - states or offers shown to the user that nothing backs (a status with no request behind it, an option that always fails when picked).
- **Concurrency:** for every write, list every writer of that row, inside or outside the diff. Flag writes without an `updated_at`/version check that can undo another writer. Flag any caller that re-reads a value it already holds.

Draw it as a Mermaid `flowchart TD`: a `Triggers` subgraph, one node per layer listing its functions, DB rows as cylinders, and numbered edges with IO counts in the labels. With more than ~5 triggers, draw one chart per trigger group and number the edges per chart. For a change to existing code, draw current and proposed with `+`/`-`/`~` marks. Add a count table: functions in the touched modules, single-caller functions, persisted state variants, loops, and external calls per trigger.

```mermaid
flowchart TD
  subgraph T["Triggers"]
    wh["Provider webhook"]; http["GET status"]
  end
  h["handle_webhook: live fetch + write"]; f["follow"]; v["verified_at → live fetch"]
  db[("profile row")]
  wh-->|"1 live #1"|h; h-->|"2 write"|db; h-->|"3 follow"|f
  f-->|"4 live #2 (duplicate)"|v; http-->|"5 load ×8 per request"|db
```

| Trigger | Step | DB load | DB write | External | Where | Issue |
|---|---|---:|---:|---:|---|---|
| Provider webhook | `verified_at` | 1 | 0–1 | 1 | `<file>:<line>` | duplicate live call: use the value the handler holds |

**Issues:** write one line each, in simple words: `what — where — fix (exact function) — keep/drop (reason)`. Keep one concern per line. Sort them by cost:
1. lost updates / data loss;
2. duplicate external calls;
3. duplicate DB loads of one entity;
4. loops with no possible output;
5. user-visible states nothing backs;
6. duplicated or derivable state;
7. cosmetics.

Drop an issue with its reason when:
- it needs an engine or framework change outside the feature;
- it is deliberate: a doc comment or a user decision (cite it);
- it is outside the feature's scope (list it under *Outside scope*).

**Gate:** no implementation until every kept issue has a decision in the plan. Steps 2–9 then design against the fixed map. In a review with no plan, the sorted issue list is the deliverable.

**2. Owners: one struct per job.**
- API: models (schema, declarative validation), conversions (`From`/`TryFrom`), thin handlers.
- Service: domain logic plus its own DB module. Other services only through their public methods, never their DB.
- Provider: one struct per external provider. It holds the client(s) and owns **every** provider call, request/body building, header, const, wire↔domain mapping and provider-error classification. The service calls `self.provider.get_group(..)` and never builds a provider body itself. Use the client the struct already holds. Add a call to a lower-level client only when that client can't send it, and record that as a decision.
- Build fixed dependencies once in the constructor and keep them as fields.
- Check: no free functions beside a type, and no `relay/`, `settle.rs` or `helpers` module. A function that takes a client as an argument belongs on the struct that holds the client.

**3. Types: state the entity carries.**
- Mutually exclusive cases are one enum on the entity, always present, e.g. `owner: Owner::{User, Group(OwnerGroup)}`.
- `Option<T>` is fine when absence is a real value ("no limit"). It is a **mode toggle**, and so an enum, when `None` vs `Some` picks a different flow, when two fields must be read together to know the state, or for `Option<Option<T>>` and bool pairs.
- Parse once into the typed value (a public-key type, typed provider account data). Derive the wire encoding at the provider boundary and keep only one representation.
- Eligibility is read from what the entity already is: its owner variant, whether the service itself signs for it, its provider account. No new per-feature `allows_<feature>()` list. Each feature states its own rule in those terms.
- With one provider, add no provider enum, trait or metadata for it.

**4. State: one source of truth, no side stores.**
- The DB is the truth. Read the provider when the operation needs its current state to build a correct request (e.g. the current signers), and write back only on a difference. Name that step `reconcile_*`. Don't read it back just to refresh what you display.
- Multi-step flows (prepare → sign → apply) are stateless. The client sends back its **inputs + expiry + signatures**, and the service rebuilds the same provider request from those and its DB. No cache/pending tables, echoed request bodies or opaque references.
- For a provider object that has to exist before signing (an id inside the signed body), first prefer re-deriving it at apply from the same inputs, e.g. an idempotent create keyed on them. Otherwise store its id on the owning table, with no pending/attached status flags. Put the choice in the plan.
- Persist relationships with FKs, unique constraints and a transaction, not locks or existence pre-checks.

**5. Trust and validation: check once, at the owner.**
- Request shape lives in the schema (required fields, typed ids and timestamps), not in manual `missing` guards.
- Don't re-prove what the provider enforces (signature validity, key match, quorum rules). Check only what the service decides: ownership, eligibility, and that the **required signatures are present**, one per current member, taken from the member list rather than counted with arithmetic.
- Don't re-check what an earlier filter or type already guarantees.
- Real broken state is an error, never filtered out: a stored reference that is missing is an internal error.

**6. Errors: reuse the service enum.**
- Map to the existing invalid-input / forbidden / not-found / provider error.
- Classify provider responses inside the provider struct (e.g. a provider 401 on a signed request → invalid input). If the lower-level error drops the status needed for that, carry the status there.
- Add no feature error enum. A new variant is only for a cause the client handles differently. Edge cases stay generic.
- The API layer still applies the repo's status-code and validation-error rules.

**7. Names: the concept's word, one name per concept.**
- When the provider's word *is* the concept you store, use it unchanged (a provider "policy" → `policies`, `Policy`).
- Don't translate it into synonyms (`owner_ref`, `group_ref`), and don't prefix it with the provider name.
- A value keeps its source name across every layer.
- Verbs say the effect (`reconcile`, not `attach`).

**8. Functions: the shape falls out.**
- Steps that are always called together form one function. A second helper that only takes the first one's result means the two should be merged.
- Use `filter().map().collect()` over bespoke partition and selection helpers. A selection repeated at call sites becomes a query or method that returns the list.
- Batch reads for one user and match in memory; no query in a loop. No wrapper for a single call site.
- Authorization rules follow the real member list (`threshold = members.len()`), with no special case for the first state only: a member swap `[U,A]→[U,B]` must work.

**9. Tests and comments.**
Extend or add one E2E flow through the API. Write no unit-test file for plumbing. Comments say *why*, never *what*.

## Red flags: stop and redesign

| Seen in the design | Fix |
|---|---|
| `fn foo(client: &ProviderClient, ..)` beside a service | method on the provider struct |
| `FeatureError` enum with many variants | existing service error variants |
| Cache/pending row or echoed request for prepare/apply | rebuild from inputs + DB |
| `Option<…>` that means "mode" | enum on the entity |
| `allows_<feature>()` type list | derive from existing typed state |
| `is_conforming`, `verify_*` re-checking provider rules | delete it and let the provider reject |
| Locks before an FK-backed write | transaction + constraints |
| Helper B always called after helper A | one function |
| `Provider::new(..)` inside a method | constructor field |
| A new noun for an existing concept | the owner's or the provider's name |
| Same entity loaded twice for one trigger | load once at the top, pass it down, inner fns pure |
| Live provider fetch of data already in hand (webhook payload, just-stored row) | reuse it; re-read only before data leaves the service |
| Write that changes nothing | skip it, unless it is a documented version bump |
| Poll/retry loop that can never produce an output | drop it or filter that case out |
| Enum variants handled identically everywhere | merge them |
| A stored field derivable from another | derive it |
| JSON key deciding the flow | a typed column / enum |
| Caller re-reads from the DB a value it already holds | pass the value in |
| Two entry points driving one state machine | one; the other becomes read-only |
