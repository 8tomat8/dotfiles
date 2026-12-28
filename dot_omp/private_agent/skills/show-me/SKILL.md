---
name: show-me
description: Use when the user invokes /show-me (or /sm), says "show me", or calls a reply too long, dense, or jargon-heavy; also when explaining code shape, control flow, a diff, or a design before implementing it.
---

# Show me

Explain the current topic visually, like a screenshot. No preamble. Pick the smallest view that makes the point.

## Target

- With an argument: that file, route, service, PR, diff, question, or text to restate.
- Without one: restate your last reply or the open discussion point. Never ask what to show.

## Read-only

Read code only as needed to be accurate. Do not edit, run builds, or create files. The visual is the reply.

## Shape

Each section: `## <two-to-four-word heading>`, at most one prose line, then one visual. Comments (`# …`, `// …`) carry detail; prose does not.
Keep only the calls, files, props, states, and boundaries the question needs. One to three sections; never all shapes.

## Highlighting

OMP colors a fence only when its label has a grammar: `python`, `tsx`, `ts`, `diff`, `mermaid`, `rust`, `bash`, `sql`, …. A `text`, `tree`, `pseudocode`, or missing label renders as one flat color.

- Never fence a visual as `text` or leave it unlabeled.
- Never label non-code as a language just to get color; use a table or list, which OMP renders natively.
- A `├──` box-drawing tree has no grammar and stays monochrome under any label. Use the list, table, or `diff` shapes below.

## Visuals

Logic or algorithm → Python-shaped pseudocode in a `python` fence. It need not run; real keywords and `#` comments get colored:

```python
def on_save(content):
    if content == cached.content:   # unchanged
        return cached.result
    write(content)
    return fresh_result()
```

Comparison across cases → table, never space-aligned columns:

| Kind     | Push            | Frame only   |
| -------- | --------------- | ------------ |
| Transfer | received        | sent         |
| Card     | spend, decline  | settlement   |

Runtime call tree → nested list; inline code colors the names:

- `submitForm`
  - `createSession`
    - `persistPrompt`
    - `launchAgent`
  - `navigateToSession`

UI structure → component tree in `tsx`, boundaries in JSX comments:

```tsx
<SessionPage>            {/* routes/session.tsx, useSessionEvents() */}
  <SessionToolbar>
    <RunSkillButton />   {/* packages/ui */}
  </SessionToolbar>
</SessionPage>
```

File responsibility → table of paths:

| Path             | Owns           |
| ---------------- | -------------- |
| `src/commands/`  | user actions   |
| `src/sessions/`  | session state  |
| `src/transport/` | API requests   |

Files a change touches → `diff`: `+` added, `-` deleted, plain context for edited (context stays uncolored):

```diff
 src/
+  events/mod.rs           # decision logic
   events_publisher.rs     # publish new frame
-  workers/legacy_push.rs  # replaced by events/
```

Interaction, control flow, or data flow → Mermaid (OMP draws it as a boxed diagram; keep it small):

```mermaid
sequenceDiagram
    participant User
    participant UI
    participant Daemon
    User->>UI: choose command
    UI->>Daemon: send expanded prompt
    Daemon-->>UI: stream result
```

What changes, when the surrounding shape already exists → `diff`. Match the diff to the topic (component, file layout, call tree, control flow):

```diff
 submitForm
   createSession
     persistPrompt
+    expandSkillMention
     launchAgent
-  navigateToSession
+  navigateToSession
+    subscribeToEvents
```

Mostly new code, or the user needs a copyable target shape → whole block in its real language:

```ts
function expandSkill(command: string): string {
  const skillName = command.slice(1)
  return `use the ${skillName} skill`
}
```

<!--
Adapted from humanlayer/skills plugins/show-me/skills/show-me/SKILL.md
(https://github.com/humanlayer/skills), MIT License:

Copyright (c) 2026 HumanLayer

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
-->
