---
name: c4-architecture
description: Use when writing a plan's architecture section, discussing system design (how parts fit, what's inside, where it runs), or drawing C4/architecture diagrams.
---

Read `skill://c4-architecture/mermaid-c4.md`; apply its section-14 checks. **Copy supplied names verbatim; never rename.**

## 1. Starting level, every turn

No fixed default; never carry a level over.
1. Name the software system in scope.
2. Change or question, first match: person or outside system → System Context; container added/removed or 2+ containers' code edited → Container; **a component's code structure → its Code View only;** one application's code or insides → its Component View, **even if an arrow into it changes**; runtime → one Dynamic fence, ≤8 messages; hosting → Deployment. Vague → highest level the facts fill, or ask **exactly one question**.
3. Start at the highest listed level; nothing above unless asked.

Write: `Starting level: <View>: <scope> in <software system> — <reason>`

Zoom out by asked-about peers: our containers → Container View; outside systems, even proposed → System Context.

## 2. Readiness list

First append to `local://c4-model.md` (each turn and zoom; never rewrite) a row per person, outside system, container, **relationship among them, container → container too**, drawn or not, **all the facts supply, even with no diagram**, and component of a touched or opened container:

```text
- <name>; <kind, membership>; <technology>; <duty>; <tag> — <evidence>
- <from> → <to>; <intent>; [<protocol>] or [protocol unknown]; <tag> — <evidence>
```

Tag, first match:
1. `known — user: "<quote>"` or `known — <repo path>`: stated, even if changed (`~`); the quote alone names this element; deduced duty/technology adds `; deduced: <part>`, never location.
2. `proposed — this design: <reason>`: membership, caller, writer, hosting, new element, kind lacking a kind word (`"a <X> component"`); an owner phrase (`"the <org>'s <X>"`) gives owner only: `known — …; kind proposed — <reason>`. Names alone → nothing `known`.
3. `unknown — <what is missing>`.

## 3. Plan hook

Lowest rung that fits; draw exactly its views:
1. Change inside one component → no diagram: `Architecture: unchanged — touches <Application> / <Component> (<path>)`.
2. Several components, or a new one, in one application → `Component View: <Application>` slice.
3. Container added/removed, 2+ containers' code edited, or an inter-container arrow added, removed or re-protocolled → Container View (+ Component View of changed internals).
4. Person or outside system added/removed → System Context View + Container View; no Component View unless asked.
5. Deployment changed → add that environment's Deployment View.

`## Architecture` precedes the steps: `Starting level:` with rung and reason; one target-state view per level, **one unsplit fence each, every element one box** (mermaid-c4.md §13). **Marks** in fence and table, one `<mark> <name> — <decision>` line per marked element:
1. `+` each new element and arrow, people and outside systems too.
2. `-` each removed one: drawn, never only in `Not shown:`.
3. `~` each changed arrow, and each element whose own code, duty, data, contract, technology or hosting changes — never for an arrow alone or outside our team.

## 4. Common mistakes

| Mistake |
|---|
| Starting at a fixed level instead of assessing where the change is |
| Container layout or System Context drawn for a change inside one application |
| `C4Context`; words on arrows; protocol-less relationship; mixed levels; layers as levels; Java+MySQL as one container; components by JAR; Docker as container; hosting on Container View; no title/key; "business logic"; unexplained acronym; missing/invented technology; `Uses`; dashed = "guessed" |
