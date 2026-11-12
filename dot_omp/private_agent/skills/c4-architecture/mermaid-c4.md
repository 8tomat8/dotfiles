# OMP-safe Mermaid for C4

Reference for `skill://c4-architecture`. Running example: the Internet Banking System from Simon Brown, *The C4 Model* (O'Reilly, 2026); page numbers are the book's printed pages. Example names and facts illustrate the notation only: they are never evidence about the user's system.

## 1. Levels and boundaries

| Level | Element | Definition |
|---|---|---|
| System Context | Person, Software System | A software system is what one team builds, owns and can see inside (often one repo). Product domains, bounded contexts and squads are not software systems. |
| Container | Application or data store | A runtime boundary: runs in its own process; container-to-container calls are out-of-process. Not a Docker container. AWS Lambda functions and S3 buckets are containers. |
| Component | Functionality behind an interface | Lives inside one container, same process. Packaging (JAR, DLL, module, folder) is orthogonal: a 1:1 match is fine, but it is not the criterion. |
| Code | Classes, interfaces, functions | Inside one component. |

- **Same-process test:** "Can these technologies execute inside the same operating system process?" Java and MySQL cannot, so they are two containers.
- **Classify every named thing before drawing:** an application, service, worker, database, bucket or topic = container; something another team owns and we cannot see inside = software system. "What's inside `<application>`" or "an overview of `<application>`" therefore asks for that application's Component View. Existence is not kind, but stated words are facts, and **owner and kind are separate facts**: a kind word (`"a <X> component"`, `"<container> has <X>"`, `"the <X> database"`) makes the kind `known`; an owner phrase (`"the <organisation>'s <X>"`, `"<team>'s <X>"`, `"<X>, owned by <party>"`) makes the owner `known` (outside our team) and **never the kind**. Each stays `known`, quoted as evidence, also when the plan changes the element (mark `~`). A kind no kind word states — a bare name, or a name with only an owner phrase — is your choice: pick the kind the facts suggest and tag that kind `proposed` (with the reason) or `unknown` in the readiness list, e.g. `- <X>; Software System, outside our team; <tech>; <duty>; known — user: "the <organisation>'s <X>"; kind proposed — this design: the words give an owner, not whether <X> is a software system or infrastructure` — also when the row sits under a heading of your own readiness list such as "Outside systems" — and still write the membership in its type line (rule 8).
- **Names alone are not facts:** when the user gives only names — no duty, relationship, technology or kind — nothing is `known`. The system in scope included, every element's duty and every relationship is `proposed — this design: <reason>` or `unknown`; a duty read off a name is a guess, never `; deduced:`. The reply's `Proposed:` line then covers everything, with no exception: `Proposed: every element, duty and row, <system in scope> included — you gave only names.` Never `every element except <X>`.
- **Quote test:** a `known` tag's quote, read alone and unspliced (never `...` joining two sentences), must name this element and state the claim for it. Words about the whole system make only the system's row `known`: "the system depends on X" → `<system> → X` known, while which container calls X is `proposed`. Words about one element locate or describe only that element: a place phrase locates only the subject of its own clause — in "X is A, and Y is B in <place>", only Y is placed. `; deduced: <part>` adds a duty or technology only, never a region, site, host or caller. Fails the test → `proposed — this design: <inference from the quote>`.
- **Groupings are not levels:** layers, bounded contexts, subsystems and libraries are named in an element's description, never drawn as a level.
- **Boundary rule:** name the software system in scope before drawing. Inside it: containers we can change. A service owned by another team is one opaque software-system element; never draw its internals. One repo may hold several software systems; one system may span repos.

When to draw each view (after the starting-level assessment in `SKILL.md`):

| View | Draw when | Fence header |
|---|---|---|
| System Context | A person or outside system changes, or the question is about the whole product | `flowchart TD` |
| Container | A container is added/removed, an inter-container relationship or protocol changes, or the question is "how do A and B talk / where does data live / which service" | `flowchart LR` |
| Component | The change or question is inside one container, including "an overview of `<application>`" when the application is one container; one diagram per container, never several containers opened in one | `flowchart LR` |
| Code | Explicit request, or a component the user calls important or complex; otherwise answer with `path::symbol` | `classDiagram` |
| Dynamic | A runtime question about one feature ("how does X get Y", "what happens when"); answer it with the view, tagging unknown steps `proposed`/`unknown`, never refuse. **One runtime question = one fence with at most 8 messages in total** (section 9). Participants sit at the question's level: a flow across the system → people, containers and outside systems, with no container opened into components; components only when the question is inside one container | `sequenceDiagram` |
| Deployment | "Where does it run / how is it deployed"; one diagram per environment. Hosting is `known` only when the user or a deployment file states it for that element; a technology never proves where something runs. A region or site stated for the environment, or for a list of things, is stated for every item in it; a sentence that places one element places only that element (quote test, section 1). No deployment facts → one clarifying question, or a view whose every node is tagged `proposed`/`unknown`; never a prose list of where things run | `flowchart LR` |
| System Landscape | "How do our systems fit together"; never in plans | `flowchart TD` |
| Data store | Asked to open a data-store container (instead of a Component View) | `erDiagram` |

A container with a single endpoint and no internal structure: say so in one line, draw no Component View.

## 2. What the OMP renderer does (why the dialect looks like this)

OMP draws Mermaid as terminal box art (`pi-natives` crate, `src/mermaid/`). Its behaviour, not Mermaid's web renderer, sets these rules:

1. Only `flowchart`/`graph`, `sequenceDiagram`, `classDiagram`, `erDiagram` (plus `stateDiagram-v2`, `xychart`) render. `C4Context`, `C4Container`, `C4Component`, `C4Dynamic`, `C4Deployment` fail as "Invalid mermaid header" and the user sees raw source.
2. A node label ends at the **first** closing bracket of its shape; quotes do not protect it. `ui["UI<br/>[Container: Angular]<br/>…"]` ends after `Angular`: the description and the closing `]` vanish. So no `["…"]` rectangles, and no `(` `)` inside labels. A two-character opener (`[[`, `[(`, `([`, `{{`) counts only when nothing stands between its two characters: a space or an invisible character such as a zero-width space there makes the renderer read a one-character shape, so the name shows a stray `["` or `{"` and, for the bracket shapes, the type line's `]` and the description vanish. Plan marks inside the quotes (`[["+ Name<br/>…"]]`) render intact.
3. Every edge label widens the layout and, when one element has several arrows, labels overwrite each other or an arrow starts detached from its box. So arrows carry only a number; the relationship table under the diagram carries the sentence. The renderer draws an arrow's number on the arrow's last stretch, next to its head. When two or more arrows end at one element, one of them runs round the box and its number covers its arrowhead, or two share the last stretch and their numbers overwrite each other; the arrow that closes a loop fails the same way. Arrows without a number have none of these problems. Measured with OMP's renderer in both layouts — kept = every number intact, an arrowhead into every element that has arrows in, no arrow ending at a box without one: with numbers on all arrows, diagrams where one element receives 2–4 arrows lost something in 988 of 1,390 random cases and 18 of 60 diagrams from earlier replies; with **no number on the arrows into such an element**, 0 of the same 1,390, 0 of 3,000 more with up to 5 arrows into one element, and 0 of the 58 reply diagrams. Arrows into one element may join and share one arrowhead. A loop whose returning arrow has no number, starting at the fence's first node, from which every element is reached, kept everything in 2,684 of 2,684 top-down and 2,668 of 2,684 left-right layouts; other loops often did not. Hence rule 4.
4. A `subgraph` box only wraps its members: other elements can be drawn inside it, sibling boxes can hide each other, and titles wider than the box are cut. So no `subgraph`: the title, the type line and the key carry boundaries; a table carries deployment nodes.
5. The renderer tries a top-down and a left-right layout and keeps the shortest one that fits the pane, else the narrowest; whatever is still wider than the pane (often about 170 columns) is cut at the right edge. Within the section-13 budgets, the chosen layout measured at most 165 columns, so it fits.
6. `classDiagram` drops method parameters. It draws an interface or parent above what implements or extends it, and a class above what it uses; when one class has two classes below it, or two above, their arrows share one line and only one number survives. A class with no arrow is drawn in full in the top row. `erDiagram` drops the quoted comment after an attribute, cuts labels between side-by-side tables and mis-draws links between tables that are neither side by side nor stacked.

## 3. Dialect rules

1. **Title** in bold prose on the line immediately above the fence: `**<View type>: <scope>**`, e.g. `**Container View: Internet Banking System**`.
2. **Header** is the first line inside the fence: `flowchart TD`, `flowchart LR`, `sequenceDiagram`, `erDiagram` or `classDiagram`. Never a `%%` comment first; never `C4…`; never `direction`, `subgraph`, `classDef`, `style`, `click`, colour or icons.
3. **Element** = one node with exactly three label lines: `id<open>"Name<br/>[Type: Technology]<br/>Description."<close>`, shapes from section 4. System Context and Landscape views omit the technology: `[Person]`, `[Software System]`.
   - Name: copied character for character from the facts — plural stays plural, lowercase stays lowercase, `_` `-` `.` stay. Never add a type word (`Service`, `App`), shorten, singularise or re-case. The same string goes in the node, the sequence participant, the table, the key, the title's scope, the readiness list and the prose. A group of people named in the plural stays plural even where it acts as one participant: `participant admins as Admins`, "Admins submit the form", never `Admin`. Marks `+ `, `~ `, `- ` go before it, right after the opening quote: `new1[["+ Name<br/>[Container: Go]<br/>Sends reports."]]`.
   - Type line: the only `[` `]` in the label, written `[Type: Technology]`, or `[Type, status: Technology]` for an element outside the view's scope (section 4 lists every form). One or two technologies; a technology the facts give for this element goes here, not only in the description. Unknown → general type (`relational DB`) or candidates (`MySQL or Postgres`), never invented.
   - Description: one sentence that starts with a verb and ends with a full stop, e.g. `Stores user credentials.` Never a noun phrase such as `User credentials`. Code names get a plain sentence: `Plutus` → `Settles card payments.`
   - Characters between the quotes: letters, digits, spaces and `_ , . : ; / - + ~ & '` only. Never `(`, `)`, `"`, `|`, `#`, `*`, `<` except `<br/>`. A name containing one of these: leave that character out in the node **and** the table alike, and give the exact name once in the key. Type the opener and closer as plain `[[ ]]`, `[( )]`, `([ ])`, `( )`, `{{ }}`, with no character between their brackets and no invisible character anywhere in the fence.
4. **Arrow** = `a -->|"n"| b`: the label is only the relationship's number `n` (1, 2, 3 … in source order, single digits), with the plan mark in front when there is one (`"+4"`, `"~2"`, `"-5"`). At most 9 arrows per diagram. **One element = one node, always** — in plans and answers alike, never a second box of the same element (`b2`). Before sending, read the fence's arrow lines and apply, in order (section 2.3 measured why):
   1. **Shared element:** a node id that is the target (the last word) of 2 to 5 arrow lines → **every** arrow into it has no label: `a --> b`, `c -.-> b`. Its marks and numbers live in the table and the key. A 6th arrow into one element is not drawn (rule 13).
   2. **Loop** — following arrows returns to an element already passed, e.g. a person who sends a request and later gets an email: write that element as the fence's first node line, check that every other element is reached from it along the arrows, and give the returning arrow no label. Either check fails → the returning arrow is not drawn (rule 13).
   3. **Order:** numbered arrow lines first, numbered 1, 2, 3 … in source order; unlabelled arrow lines last. Their table rows come last, numbered on (rule 5), and the key names them (rule 9).

   ```text
   a -->|"+1"| x
   b -->|"2"| c
   x --> b
   a --> b
   ```
   Key: `… · no number: rows +3 X → B and -4 A → B, the arrows into B, which has 2 arrows in`; table rows `+3` and `-4` follow rows `+1` and `2`.

   One direction, initiating → receiving; a message goes the way it travels: producer → queue or topic → consumer. **Line style = how it runs:** the caller waits for a reply → `-->`; a message, event, file or email picked up later, including any email, SMS or notification that reaches a person → `-.->`. These two meanings hold in every diagram of a reply, never "dependency"; dashed never means "guessed". Mechanism or caller unknown → draw the likelier interaction (who calls whom, or who drops what for whom) in its style and list the row in the `Proposed:` line. Never qualify a style in the key or prose ("row 1 is not a call", "not a direct call"): a relationship neither style fits is redrawn as the runtime interaction behind it. One arrow per pair, its row joining the intents (`Reads from and writes to`). Never a two-headed arrow.
5. **Relationship table** directly under the `Key:` line, one row per relationship in the fence, labelled or not, numbered in arrow-line order, so a row number equals its arrow's number. It reads as a sentence: From + Relationship + To.

   ```text
   | # | From | Relationship | To |
   |---|---|---|---|
   | 1 | UI | Makes API calls to [JSON/HTTPS] | Backend |
   ```

   Relationship = a specific verb phrase whose last word is a preposition (`to`, `from`, `in`, `into`, `of`, `on`, `with`, `via`, `through`, `for`, `by`), then `[protocol]` per rule 6. **The verb names what is done or what data moves** (`Gets account data from`, `Sends email through`, `Validates credentials with`); never a generic verb that only says two things are linked — `Uses`, `Integrates with`, `Interacts with`, `Connects to`, `Communicates with`, `Talks to`, `Depends on`; unknown intent → the likeliest specific one, listed in the `Proposed:` line. Not `using` (a participle), never protocol alone. **The cell holds that phrase and `[protocol]`, nothing else**: no `— inferred`, `proposed`, `unknown` or other note, no `[protocol unknown]` (an unknown protocol is simply left out). Tags and doubts go in the readiness list, or in one line under the table: `Proposed: rows 1 and 3 — <reason>.`
6. **Protocol by runtime boundary:** System Context and Landscape views carry no protocol. On Container, Component and Deployment views every relationship that crosses a process or network boundary — container↔container, anything↔outside software system, component↔another container or system — carries its known protocol (omit only if unknown). Relationships inside one process (component↔component in the same container) carry none.
7. **Queues/topics** are data-store containers, never the bus: `events[("Customer Updates<br/>[Container: Kafka topic]<br/>Carries customer change events.")]`, with `producer -.-> events` and `events -.-> consumer`. Rows name the event type: `Sends customer update events to [Kafka]`, then `Delivers customer update events to [Kafka]`. Point-to-point only → the queue may be omitted and named in the relationship.
8. **Boundaries** are written in type lines, not drawn: the title names the scope, so every element typed plainly `Container` on a Container View is inside that software system and every `Component` on a Component View is inside that container. Every other element states its **membership** in its own type line, using the section-4 forms: on a Component View, our other containers are `[Container, supporting: …]`; a software system is `[Software System, outside our team]` when the user's words name any owner other than our team — `"the <organisation>'s <X>"`, `"<team>'s <X>"`, `"<X>, owned by <party>"`, even when that organisation is the user's own company — and `[Software System, outside <system in scope>, owner unknown]` only when the words name no owner at all, e.g. `[Software System, outside Internet Banking System, owner unknown]`. `owner unknown` follows the membership, never replaces it. The key repeats boundaries but never replaces a type line.
9. **Key** on the line immediately below the fence, starting `Key:`, listing every shape, line style and mark that appears in that fence, plus "`n` = row n of the relationship table (digits side by side = arrows sharing a line)". Line styles are keyed with the same words in every diagram: `-->` synchronous, `-.->` asynchronous. Arrows rule 4 leaves unlabelled are named with their marked row numbers: `no number: rows 7 and +8, the arrows into Security, which has 2 arrows in` (or `…, the arrow closing the loop`). Say "outside our team" (= not owned or changed by us), never bare "external". Omissions go in a `Not shown: …` clause, limited by rule 13.
10. **Plan marks:** `+` new, `~` changed, `-` removed — each on the element itself (node, participant or deployment-node row) **and** on each of its arrows and table rows that the plan adds, changes or removes; an arrow rule 4 leaves unlabelled carries its mark in its table row and in the key's `no number:` clause. **`+` and `-` go on every element the plan adds or removes, people and outside systems included**: a new outside dependency is `+` on its node and `+` on its arrow, never on the arrow alone. **A relationship** gets `~` when its intent, data, contract or protocol changes. **An element** gets `~` when its own code, duty, data, contract, technology or hosting changes. Test each drawn element: does a step of the plan edit it, or does what it holds, carries or serves change — a topic or queue whose message payload changes, a database whose schema changes, an API whose request or response changes, a UI that shows or handles something new? Yes → `~`, also when its role and technology stay the same. No → unmarked: a changed relationship never marks its endpoints on its own, and they stay unmarked supporting elements unless they pass the test themselves. An element outside our team is never `~`: we do not change it, so a changed contract with it is the relationship's `~`, and a new or dropped dependency on it is `+`/`-` on its node and on its arrow. Mark nothing the request does not change. A mark belongs to the element for the whole plan: an element marked in one view carries the same mark in every view and table of the plan, also where it reappears as a supporting element (`~ UI` typed `[Container, supporting: …]`). **Removed elements and relationships stay drawn with `-`**: a `-` node or a `-` arrow in the fence, plus a `-` table row; a removed arrow into an element that keeps another arrow in is drawn unlabelled (rule 4), never left out; `Not shown:` never holds a removal. Mark both in the fence and in the table's `#` column, and explain them in the key.
11. **Container View excludes hosting topology** — environments, regions, availability zones, clusters, pods, replicas, load balancers, firewalls, gateways, DNS, failover. Technology names that identify an application or data store stay: `[Container: AWS Lambda]`, `[Container: S3 bucket]`, Amazon SES as an outside software system.
12. **Shared elements across levels** keep the exact name, and the same order, as on the previous view. Dynamic participants use the static element names.
13. **Draw what is named.** **Answers:** every element the facts name at this view's level, and every neighbour the facts connect to the scope (directly, or through a drawn data store), is drawn in this diagram or in another part of the same view — with its known relationship, a `proposed` one, or no arrow. **Plans:** each view draws exactly its required set (section 13, plan step 1) — all of it, and nothing outside it, however many other elements the facts name. An unknown detail (caller, protocol, cardinality, owner) is drawn in its general form and tagged; it never moves an element into prose. `Not shown:` holds only (a) an arrow the rules do not draw, written `From → To` — in a `flowchart` (rule 4) as `row <n> <From> → <To>`, its row kept in the table after the drawn ones; (b) in answers, the part that draws an element instead; (c) in plans, elements outside the view's required set. Never a named element or class on its own in an answer.

## 4. Shape key

| Element | Mermaid | Type line in scope | Type line outside scope |
|---|---|---|---|
| Person | `id(["…"])` | `[Person]` | `[Person]` |
| Software system | `id("…")` | `[Software System]` | `[Software System, outside our team]` · `[Software System, outside <system in scope>, owner unknown]` |
| Application container, or component | `id[["…"]]` | `[Container: tech]` · `[Component: tech]` | `[Container, supporting: tech]` on a Component View |
| Data-store container: database, bucket, file store, queue, topic | `id[("…")]` | `[Container: tech]` | `[Container, supporting: tech]` on a Component View |
| Infrastructure node (Deployment only) | `id{{"…"}}` | `[Infrastructure: tech]` | — |
| Synchronous relationship | `a -->\|"n"\| b` | row `n` of the table | — |
| Asynchronous relationship | `a -.->\|"n"\| b` | row `n` of the table | — |
| Arrow into an element with 2+ arrows in, or closing a loop (rule 4) | `a --> b` · `a -.-> b` | row named in the key's `no number:` | — |

Never `id["…"]`, `id>…]`, `id{…}` or `id((…))`.

## 5. System Context — example

People and software systems only; no containers, no protocols.

**System Context View: Internet Banking System**
```mermaid
flowchart TD
  customer(["Personal Banking Customer<br/>[Person]<br/>Holds personal bank accounts."])
  ibs("Internet Banking System<br/>[Software System]<br/>Lets customers bank online.")
  core("Core Banking System<br/>[Software System, outside our team]<br/>Stores accounts and transactions.")
  ses("Amazon SES<br/>[Software System, outside our team]<br/>Sends email.")
  customer -->|"1"| ibs
  ibs -->|"2"| core
  ibs -->|"3"| ses
```
Key: `([ ])` person · `( )` software system · "outside our team" = not owned or changed by us · `-->` synchronous, initiating → receiving · `n` = row n of the relationship table (digits side by side = arrows sharing a line).

| # | From | Relationship | To |
|---|---|---|---|
| 1 | Personal Banking Customer | Views account balances and makes payments through | Internet Banking System |
| 2 | Internet Banking System | Gets account data from and makes payments through | Core Banking System |
| 3 | Internet Banking System | Sends email through | Amazon SES |

## 6. Container — example

Repeat the people and outside systems from the System Context View with the same names.

**Container View: Internet Banking System**
```mermaid
flowchart LR
  customer(["Personal Banking Customer<br/>[Person]<br/>Holds personal bank accounts."])
  ui[["UI<br/>[Container: JavaScript, Angular]<br/>Runs the banking app in the browser."]]
  static[("Static Content<br/>[Container: Directory]<br/>Holds the UI's HTML, CSS and JS.")]
  backend[["Backend<br/>[Container: Java, Spring Boot]<br/>Serves the JSON API."]]
  db[("Database<br/>[Container: MySQL schema]<br/>Stores user credentials.")]
  store[("Statement Store<br/>[Container: S3 bucket]<br/>Caches PDF statements.")]
  core("Core Banking System<br/>[Software System, outside our team]<br/>Stores accounts and transactions.")
  ses("Amazon SES<br/>[Software System, outside our team]<br/>Sends email.")
  customer -->|"1"| static
  customer -->|"2"| ui
  ui -->|"3"| backend
  backend -->|"4"| db
  backend -->|"5"| store
  backend -->|"6"| core
  backend -->|"7"| ses
```
Key: `([ ])` person · `[[ ]]` application container · `[( )]` data-store container · `( )` software system · every `Container` is inside the Internet Banking System · "outside our team" = not owned or changed by us · `-->` synchronous, initiating → receiving · `n` = row n of the relationship table (digits side by side = arrows sharing a line).

| # | From | Relationship | To |
|---|---|---|---|
| 1 | Personal Banking Customer | Loads the UI from [HTTPS] | Static Content |
| 2 | Personal Banking Customer | Views account balances and makes payments through | UI |
| 3 | UI | Makes API calls to [JSON/HTTPS] | Backend |
| 4 | Backend | Reads from and writes to [SQL/TCP] | Database |
| 5 | Backend | Reads PDFs from and writes PDFs to [S3 API] | Statement Store |
| 6 | Backend | Makes API calls to [XML/HTTPS] | Core Banking System |
| 7 | Backend | Sends email through [SES API] | Amazon SES |

## 7. Component — examples

One container per diagram; its components are the `Component` elements. Every container, person or software system those components talk to appears as a supporting element, named as on the Container View, with its membership in its type line (`[Container, supporting: …]`, `[Software System, outside our team]`). What does not fit one diagram goes in another part (rule 13). The whole Backend has more than 8 elements, so it takes two parts; this reference shows part 1. Security has two callers here: both arrows into it have no number (rule 4).

**Component View: Backend — part 1 of 2** (whole container; pp. 55–59)
```mermaid
flowchart LR
  ui[["UI<br/>[Container, supporting: JavaScript, Angular]<br/>Runs the banking app in the browser."]]
  signin[["Sign-In API<br/>[Component: Spring MVC]<br/>Signs customers in."]]
  stmtapi[["Statement API<br/>[Component: Spring MVC]<br/>Handles statement requests."]]
  security[["Security<br/>[Component: Spring Bean]<br/>Checks credentials and tokens."]]
  stmt[["Statement<br/>[Component: Spring Bean]<br/>Generates and caches statements."]]
  adapter[["Core Banking System adapter<br/>[Component: Spring Bean]<br/>Calls the Core Banking System API."]]
  db[("Database<br/>[Container, supporting: MySQL schema]<br/>Stores user credentials.")]
  core("Core Banking System<br/>[Software System, outside our team]<br/>Stores accounts and transactions.")
  ui -->|"1"| signin
  ui -->|"2"| stmtapi
  stmtapi -->|"3"| stmt
  security -->|"4"| db
  stmt -->|"5"| adapter
  adapter -->|"6"| core
  signin --> security
  stmtapi --> security
```
Key: `[[ ]]` component, or supporting application container · `[( )]` supporting data-store container · `( )` software system · every `Component` is inside Backend; "supporting" = another container of the Internet Banking System · "outside our team" = not owned or changed by us · `-->` synchronous · `n` = row n of the relationship table (digits side by side = arrows sharing a line) · no number: rows 7 and 8, the arrows into Security, which has 2 arrows in · Not shown: Accounts Summary API and Email components, Statement Store, Amazon SES (part 2, which repeats UI and Security).

| # | From | Relationship | To |
|---|---|---|---|
| 1 | UI | Makes sign-in requests to [JSON/HTTPS] | Sign-In API |
| 2 | UI | Requests statements from [JSON/HTTPS] | Statement API |
| 3 | Statement API | Gets statements from | Statement |
| 4 | Security | Reads credentials from [SQL/TCP] | Database |
| 5 | Statement | Requests transactions via | Core Banking System adapter |
| 6 | Core Banking System adapter | Makes API calls to [XML/HTTPS] | Core Banking System |
| 7 | Sign-In API | Validates credentials with | Security |
| 8 | Statement API | Validates the session token with | Security |

Plan form (rung 2): only the slice the change touches — the components whose code must change, plus what calls them and what they call (section 13, plan step 1); **nothing else**: an untouched path (here the sign-in path), or a component no marked element calls or is called by, is not drawn and goes under `Not shown:`. No new component an existing one can absorb, no "only if" changes. A step the request leaves unstated (what triggers it, who calls it) goes into an element the change already touches; never change an extra element to host it, and name the open choice in a `Proposed:` line. Marks on the changed elements **and** on the changed relationships.

**Component View: Backend — statement slice** (p. 148)
```mermaid
flowchart LR
  ui[["UI<br/>[Container, supporting: JavaScript, Angular]<br/>Runs the banking app in the browser."]]
  stmtapi[["~ Statement API<br/>[Component: Spring MVC]<br/>Handles statement requests."]]
  security[["Security<br/>[Component: Spring Bean]<br/>Validates the session token."]]
  stmt[["~ Statement<br/>[Component: Spring Bean]<br/>Generates, caches and expires statements."]]
  adapter[["Core Banking System adapter<br/>[Component: Spring Bean]<br/>Calls the Core Banking System API."]]
  store[("Statement Store<br/>[Container, supporting: S3 bucket]<br/>Caches PDF statements.")]
  core("Core Banking System<br/>[Software System, outside our team]<br/>Stores accounts and transactions.")
  ui -->|"~1"| stmtapi
  stmtapi -->|"2"| security
  stmtapi -->|"~3"| stmt
  stmt -->|"~4"| store
  stmt -->|"5"| adapter
  adapter -->|"6"| core
```
Key: `[[ ]]` component, or supporting application container · `[( )]` supporting data-store container · `( )` software system · every `Component` is inside Backend; "supporting" = another container of the Internet Banking System · `-->` synchronous · `n` = row n of the relationship table (digits side by side = arrows sharing a line) · `~` = changed by this plan · "outside our team" = not owned or changed by us · Not shown: Sign-In API, Database, Amazon SES (untouched by this change).

| # | From | Relationship | To |
|---|---|---|---|
| ~1 | UI | Requests statements and their regeneration date from [JSON/HTTPS] | Statement API |
| 2 | Statement API | Validates the session token with | Security |
| ~3 | Statement API | Gets statements and their expiry date from | Statement |
| ~4 | Statement | Reads, writes and deletes expired PDFs in [S3 API] | Statement Store |
| 5 | Statement | Requests transactions via | Core Banking System adapter |
| 6 | Core Banking System adapter | Makes API calls to [XML/HTTPS] | Core Banking System |

Below the table, one decision line per marked element — `+`, `-` and `~` alike — each starting with exactly one mark and one name: `~ Statement — adds 30-day expiry`, then `~ Statement API — returns the regeneration date`; a new element gets `+ <name> — <why it is added>`, a removed one `- <name> — <what replaces it>`. Check before sending: the number of distinct marked elements across the plan's views equals the number of decision lines. Never two names in one line (`~ Statement API / ~ Statement — …`), even when one decision covers both.

## 8. Code — `classDiagram` example

Only on explicit request or for a component the user calls important or complex; one component. **Draw every class, interface, record and enum the facts name for it**, at most 5 per diagram; more → split into parts. **One column** governs arrows, never which classes appear: list the classes top to bottom — an interface or parent above what implements or extends it, a class above what it uses — so every arrow joins two neighbours in that list and no class has two classes below it or two above. A class whose arrow would break the column, or whose relationships are unknown, is still drawn, with no arrow; the blocked arrow goes under `Not shown:` as `From → To`. Methods render as `+name: ReturnType` (parameters are dropped), so put nothing important in parameters.

**Code View: Core Banking System adapter** (p. 64)
```mermaid
classDiagram
  class CoreBankingSystemAdapter {
    <<interface>>
    +getBankAccounts() BankAccounts
  }
  class CoreBankingSystemAdapterImpl {
    +getBankAccounts() BankAccounts
  }
  class CoreBankingSystemConnection {
    +send() XmlResponse
  }
  class BankAccountsRequest
  class BankAccountsResponse
  CoreBankingSystemAdapterImpl ..|> CoreBankingSystemAdapter : 1
  CoreBankingSystemAdapterImpl --> CoreBankingSystemConnection : 2
```
Key: box = class · `<<interface>>` = the component's public interface; the other classes are package-private · `..|>` realization (implements) · `-->` association, from user to used · `n` = row n of the relationship table · Not shown (one-column rule): CoreBankingSystemAdapterImpl → BankAccountsRequest, CoreBankingSystemAdapterImpl → BankAccountsResponse.

| # | From | Relationship | To |
|---|---|---|---|
| 1 | CoreBankingSystemAdapterImpl | Implements the contract of | CoreBankingSystemAdapter |
| 2 | CoreBankingSystemAdapterImpl | Sends XML requests through | CoreBankingSystemConnection |

## 9. Dynamic — `sequenceDiagram` example

One feature, at most 8 participants and 8 messages, participants named exactly as on the static views (people included). **One runtime question = one fence = at most 8 messages in the whole reply.** Never a second fence for a side flow, an alternative path or a continuation the user did not ask about. A flow longer than 8 messages: drop reply messages first, then fold consecutive steps between the same two participants into one message; name what was left out in one sentence under the table. Participants sit at the question's level: a flow across the system uses people, containers and outside systems and opens no container. Each message is its number (`a->>b: 3`); the message table follows the relationship rules. `->>` = synchronous message or its reply; `--)` = asynchronous message, keyed only when used. Count messages as the fence lines that end `: <number>`, whatever their arrow; that count equals the table's rows.

**Dynamic View: Sign-in (Backend)** (pp. 70–71)
```mermaid
sequenceDiagram
  participant ui as UI
  participant signin as Sign-In API
  participant security as Security
  participant db as Database
  ui->>signin: 1
  signin->>security: 2
  security->>db: 3
  security->>signin: 4
  signin->>ui: 5
```
Key: column = participant (container or component, named as on the static views) · `->>` synchronous message or its reply, top to bottom in time order · `n` = row n of the message table.

| # | From | Message | To |
|---|---|---|---|
| 1 | UI | Submits credentials to [JSON/HTTPS] | Sign-In API |
| 2 | Sign-In API | Validates credentials with | Security |
| 3 | Security | Reads the password hash from [SQL/TCP] | Database |
| 4 | Security | Returns a session token to | Sign-In API |
| 5 | Sign-In API | Returns the session token to [JSON/HTTPS] | UI |

Collaboration style, on request: the static view's `flowchart` reduced to the involved elements, with the same numbered arrows and table.

## 10. Deployment — example

One environment per diagram. Elements are container instances (named and typed with the technology they have on the Container View, not their packaging such as Docker), software system instances and infrastructure nodes; each description says where it runs, or `Runs in an unstated location.` Deployment nodes are not drawn: the deployment-node table follows the relationship table with no prose between, in exactly these five columns, with one row for every node that hosts a drawn instance or infrastructure node, changed or not. **Every container instance sits in the `Runs` cell of a node row of its own — when the facts name no host, the managed service its technology names (an S3 bucket → `Amazon S3`, an RDS database → `Amazon RDS`) — never directly in a region's `Runs` cell; a region's `Runs` cell holds infrastructure nodes only.** **`Inside` = the node's direct parent among the table's rows, and every chain ends at a top-level row — region, site, provider or browser — whose `Inside` is `—`, or at "unstated".** The parent is the node the facts give; a region or site the facts give for the whole environment, or for a list of nodes, is the `Inside` of every node in it. Never insert a node the facts do not name between a node and its region — a cluster, service, VPC, subnet, availability zone or task group goes in the Description, and the node sits directly in the region. Write "unstated" only when no stated fact covers that node. Hosting topology belongs here.

**Deployment View: Internet Banking System — Live** (pp. 84–86)
```mermaid
flowchart LR
  ui[["UI<br/>[Container instance: JavaScript, Angular]<br/>Runs in the customer's web browser."]]
  dns{{"ib-api.bigbank.com<br/>[Infrastructure: Cloudflare DNS]<br/>Resolves the API host name."}}
  alb{{"Load Balancer<br/>[Infrastructure: AWS ALB]<br/>Spreads API calls in AWS eu-west-1."}}
  backend[["Backend<br/>[Container instance: Java, Spring Boot]<br/>Runs in AWS Fargate."]]
  db[("Database<br/>[Container instance: MySQL schema]<br/>Runs in Amazon RDS.")]
  store[("Statement Store<br/>[Container instance: S3 bucket]<br/>Lives in Amazon S3.")]
  core("Core Banking System<br/>[Software system instance, outside our team: corebanking-live]<br/>Runs in the Big Bank data center.")
  ui -->|"1"| dns
  ui -->|"2"| alb
  alb -->|"3"| backend
  backend -->|"4"| db
  backend -->|"5"| store
  backend -->|"6"| core
```
Key: `[[ ]]` application container instance · `[( )]` data-store container instance · `( )` software system instance · "outside our team" = not owned or changed by us · `{{ }}` infrastructure node · `-->` synchronous, initiating → receiving · `n` = row n of the relationship table (digits side by side = arrows sharing a line) · deployment nodes = table below · Not shown: Static Content bucket and its Cloudflare CNAME, Amazon SES.

| # | From | Relationship | To |
|---|---|---|---|
| 1 | UI | Resolves the API host name with [DNS] | ib-api.bigbank.com |
| 2 | UI | Makes API calls to [JSON/HTTPS] | Load Balancer |
| 3 | Load Balancer | Forwards requests to [HTTPS] | Backend |
| 4 | Backend | Reads from and writes to [SQL/TCP] | Database |
| 5 | Backend | Reads PDFs from and writes PDFs to [S3 API] | Statement Store |
| 6 | Backend | Makes API calls to [XML/HTTPS over AWS Direct Connect] | Core Banking System |

| Deployment node | Type: technology | Inside | Runs | Description |
|---|---|---|---|---|
| Customer's computer | Deployment node: web browser | — | UI | Runs the single-page app. |
| Cloudflare | Deployment node: DNS service | — | ib-api.bigbank.com | Hosts the bank's DNS records. |
| AWS eu-west-1 | Deployment node: AWS region | — | Load Balancer | Hosts the live environment. |
| AWS Fargate | Deployment node: Amazon ECS on Fargate | AWS eu-west-1 | Backend | Runs the Backend containers. |
| Amazon RDS | Deployment node: managed MySQL | AWS eu-west-1 | Database | Runs the MySQL database. |
| Amazon S3 | Deployment node: object storage | AWS eu-west-1 | Statement Store | Stores the statement PDFs. |
| Big Bank data center | Deployment node: on-premises data center | — | Core Banking System | Hosts the bank's own systems. |

Plan form: one target-state view in **one fence** (section 13, plan steps); removed instances, deployment nodes and relationships stay in it with `-` (in the diagram or the deployment-node table), new ones get `+`; mark table rows the same way. Every container instance the facts place in this environment appears in the fence or, when the fence leaves it out, in its deployment node's `Runs` cell — that node's row stays in the table, changed or not. A removed arrow into an instance that keeps another arrow in (a new hop replacing a direct one) stays in the same fence, unlabelled, with its `-` row and the key's `no number:` clause (rule 4): never only under `Not shown:`, never a second box, fence or part.

## 11. System Landscape — example

A System Context View without a single focus; people and software systems only, no protocols. Organisation membership is written in the type line, never drawn as a box. A system many others call, such as Core Banking System here, is one box that receives every caller's arrow, unlabelled (rule 4).

**System Landscape View: Big Bank** (pp. 91–94)
```mermaid
flowchart TD
  customer(["Personal Banking Customer<br/>[Person]<br/>Holds personal bank accounts."])
  ibs("Internet Banking System<br/>[Software System]<br/>Lets customers bank online.")
  atm("ATM<br/>[Software System]<br/>Lets customers withdraw cash.")
  staff(["Customer Service Staff<br/>[Person]<br/>Answers customer questions."])
  core("Core Banking System<br/>[Software System]<br/>Stores accounts and transactions.")
  ses("Amazon SES<br/>[Software System, outside Big Bank]<br/>Sends email.")
  customer -->|"1"| ibs
  customer -->|"2"| atm
  ibs -->|"3"| ses
  ibs --> core
  atm --> core
  staff --> core
```
Key: `([ ])` person · `( )` software system · every element without "outside Big Bank" belongs to Big Bank · `-->` synchronous, initiating → receiving · `n` = row n of the relationship table (digits side by side = arrows sharing a line) · no number: rows 4, 5 and 6, the arrows into Core Banking System, which has 3 arrows in.

| # | From | Relationship | To |
|---|---|---|---|
| 1 | Personal Banking Customer | Views account balances and makes payments through | Internet Banking System |
| 2 | Personal Banking Customer | Withdraws cash from | ATM |
| 3 | Internet Banking System | Sends email through | Amazon SES |
| 4 | Internet Banking System | Gets account data from and makes payments through | Core Banking System |
| 5 | ATM | Gets account balances from and records withdrawals in | Core Banking System |
| 6 | Customer Service Staff | Looks up customer accounts in | Core Banking System |

## 12. Data store — `erDiagram` example

Asked to open a data-store container: draw its data model instead of a Component View. Every entity and attribute comes from the readiness list (schema or migration path, or user fact); unknown ones are tagged, not invented. Every table the facts name is drawn; an unknown cardinality is drawn as `||--o{` (one to zero or more) and tagged `proposed`, never left to prose. At most 3 entities and at most 2 relationships per entity per diagram; write each relationship parent first (`A ||--o{ B`), start with the entity that has two; a larger model → several diagrams that repeat the shared entity. An attribute line is `type name` plus `PK`/`FK` only, never a quoted comment (the renderer drops it): a column's plan mark or note goes in the key, e.g. `+ CREDENTIAL.last_sign_in_at: new, nullable`.

**Data Store View: Database** (Internet Banking System)
```mermaid
erDiagram
  CUSTOMER ||--o{ CREDENTIAL : "1"
  CUSTOMER {
    string customer_id PK
    string username
  }
  CREDENTIAL {
    string customer_id FK
    string password_hash
    datetime created_at
  }
```
Key: box = table with columns · `PK` primary key, `FK` foreign key · `||--o{` = exactly one to zero or more · `n` = row n of the relationship table.

| # | From | Relationship | To |
|---|---|---|---|
| 1 | CUSTOMER | Authenticates with | CREDENTIAL |

## 13. Sizing, splitting, brevity

- `flowchart`: at most 8 drawn elements and 9 arrows, each element one node, arrows per rule 4 (no number on arrows into an element with 2+ arrows in, or on a loop's returning arrow). `sequenceDiagram`: at most 8 participants and 8 messages, in one fence per runtime question, trimmed per section 9, never split into parts. `classDiagram`: 5 classes, arrows in one column (section 8). `erDiagram`: 3 entities, 2 relationships per entity, no attribute comments. Rows of the deployment-node table are not drawn and do not count. These limits keep a diagram within a 170-column pane.
- **Plans: each view is one fence — never `part 1 / part 2`, never a second fence for a removed or old path.** Build it in this order:
  1. **Required set — always drawn, never dropped for budget:** every marked element; every element that calls a marked element, or that a marked element calls, reads or writes; and, for every data store, queue or topic in that set, every other element that writes to it or reads from it — unchanged ones unmarked, with their unchanged arrows. So a new reader of an existing topic is drawn with whoever sends to that topic and whoever else reads it; a re-hosted application with every data store and system it calls.
  2. **Everything else is left out** and listed in the key's `Not shown: …` clause — an untouched path or element is never drawn "for context", however many elements the facts name.
  3. **Several arrows into one element** — the usual cases: a new hop replacing a direct arrow (A → B becomes A → X → B, and the `-` A → B stays drawn), or a shared data store, topic or outside system. Draw the element once and every arrow into it without a number (rule 4); their rows and marks are in the table and in the key's `no number:` clause.

     ```text
     a -->|"+1"| x
     b -->|"2"| c
     x --> b
     a --> b
     ```
     Key: `… · no number: rows +3 X → B and -4 A → B, the arrows into B, which has 2 arrows in`.
  4. Only when the required set alone exceeds 8 elements or 9 arrows: split per the next bullet, and note a possible design smell under Risks.
- **Answers** (and step 4 above): `flowchart`, `classDiagram` or `erDiagram` over budget → split per feature slice, capability, boundary or caller of a shared element; each part gets its own title (`**Container View: <system> — <slice>**`), key and table, and repeats the shared elements with the same names and marks. The parts together are the one target-state view of that level, and every part shows the target state: never a "before", "after", "old path" or removed-only part. Every named element is drawn in some part; a split never moves one into `Not shown:` or prose. Several arrows into one element are never a reason to split or to draw it twice: rule 4. An arrow the rules do not draw goes in another part that repeats its two elements, or under `Not shown:` per rule 13. **A `-` arrow is always drawn, never only in `Not shown:`.** Titles: `**<View type>: <scope> — part 1 of 2**`, `**<View type>: <scope> — part 2 of 2**`.
- If a plan's view needs more than the budget or crossing edges to show the change, note a **possible** design smell under the plan's Risks for the user to judge.

## 14. Self-check before sending

Reply:
- [ ] `Starting level: <View>: <scope> in <software system> — <reason>` precedes the first diagram, copied with its ` — ` separator (never `Reason:`); plans add the rung. No view above it unless asked. **A plan whose code changes all sit inside one application starts at that application's Component View (rung 2), also when an arrow into it changes its payload — no Container View.**
- [ ] Plans: `## Architecture` comes before any steps or phases; exactly the views the rung lists (rung 4: System Context + Container, no Component View unless asked); one target-state view per level, **each view one fence — no `part 1 / part 2`, no second fence for a removed path — unless its required set alone is over budget (section 13)**; **one decision line per marked element — `+`, `-` and `~` alike — each starting with one mark and one name (`<mark> <name> — <decision>`), never `~ A / ~ B`; distinct marked elements counted = decision lines counted**; a view over budget or needing crossing edges → a possible design smell under Risks.
- [ ] **Plans: the required set is drawn (section 13, plan step 1), and nothing else** — every marked element; what calls it and what it calls, reads or writes; every other writer and reader of each data store, queue or topic among them, unchanged ones included. None of these is only in `Not shown:`, prose or the readiness list; no element outside the set is drawn. Deployment: every instance of the environment is in the fence or a `Runs` cell.
- [ ] Rung-1 plans and no-diagram answers say nothing about architecture beyond the one `Architecture: unchanged — …` line (or the one answer/question); no inventory of containers, systems or infrastructure.
- [ ] Prose describes only what the drawn views open; internals of an unopened container stay out.
- [ ] Readiness list appended, not rewritten; every drawn element is in it; every row has the SKILL.md row form and ends `<tag> — <evidence>` (`known — user: "<quote>"`, `known — <path>`, `proposed — this design: <reason>`, `unknown — <what is missing>`), never a bare tag; no element is `known` on the strength of this file's examples.
- [ ] **Tags, first match (SKILL.md §2).** `known` for everything the user's words or the repo state — existence, name, a kind word (`"a <X> component"`), technology, membership, an owner (`"the <organisation>'s <X>"` = outside our team), a relationship — also when the plan changes it (`~`) or the reply deduces its duty or technology from another stated fact (append `; deduced: <part>`, keep `known`; never for a region, site, host or caller). `proposed` only for what the reply infers or invents: a kind no kind word states (**an owner phrase gives the owner, not the kind**: `known — …; kind proposed — <reason>`), a membership or owner the words omit, a caller, writer or hosting, two facts joined into a third, a new element. **Quote test on every `known` row: its quote, alone and unspliced, names that element and states that claim for it** — a system-level dependency does not name the calling container; a place phrase locates only its own clause's subject (in "X is A, and Y is B in <place>", only Y is placed). **Only names given → nothing `known`**, the in-scope system's duty included, and the `Proposed:` line names no exception. `unknown` includes "X never calls Y". Components listed only for the container the change touches or the turn opens.
- [ ] **Relationship rows on every turn, whatever the view — System Context, Code and Dynamic answers included:** one per relationship among the listed people, outside systems and containers, and one for every container → container relationship, drawn or not, changed or not, each with `[protocol]` or `[protocol unknown]`. A container whose relationships the facts omit still gets one: `<caller> → <container>; <intent>; [protocol unknown]; proposed — this design: <reason>` or `unknown — <what is missing>`.

Diagram:
- [ ] Bold title `**<View type>: <scope>**` directly above; header is the fence's first line and one of `flowchart TD|LR`, `sequenceDiagram`, `erDiagram`, `classDiagram`.
- [ ] `Key:` line directly below names every shape, line style and mark used; `Not shown:` only per rule 13; then the relationship table (and the deployment-node table on Deployment Views).
- [ ] No `["`, no `subgraph`, no `(` or `)` inside a node label; one `[Type…]` per label; every opener typed `[[`, `[(`, `([`, `{{` with nothing, not even an invisible character, between its two brackets.
- [ ] One level per diagram; within the section-13 budget; no hosting topology on a Container View; a runtime question answered with exactly one `sequenceDiagram` fence of at most 8 messages — count every fence line that ends `: <number>`, `->>` and `--)` alike.
- [ ] **Every element is one node: no element drawn twice in a fence (no `b2`). Read the arrow lines: every node id that is the target of 2–5 arrows has all its incoming arrows unlabelled (`a --> b`); a loop's returning arrow is unlabelled, its target is the first node line and reaches every element; numbered arrows come first, numbered 1, 2, 3 …; the key's `no number:` clause names every unlabelled arrow with its marked row.** `classDiagram` arrows in one column; no quoted `erDiagram` attribute comments.
- [ ] Answers: every element and class the facts name at this level, and every neighbour they connect to the scope, is drawn in this diagram or another part; `Not shown:` names no element on its own (rule 13).
- [ ] Deployment: every `Inside` is the node's direct parent and every chain ends at a top-level row (`Inside` `—`) or "unstated"; no node the facts do not name (cluster, service, subnet, zone, task group) sits between a node and its region; every container instance is in its own hosting node's `Runs` cell, never a region's.

Elements:
- [ ] Every element has name, `[Type: Technology]` (technology omitted on context/landscape) and a one-sentence description that starts with a verb; a technology the facts give is in the type line.
- [ ] Every element outside the view's scope states its membership in its own type line: `Container, supporting` or `outside …`; `owner unknown` only after it, as in `[Software System, outside <system in scope>, owner unknown]`, and only when the words name no owner (`"the <organisation>'s <X>"` → `[Software System, outside our team]`).
- [ ] Names are the same string in node, participant, table, key, title, readiness, prose and earlier views: plural, case, `_` kept; no added `Service`.
- [ ] No invented technology; unknowns are general types or candidate lists.

Relationships:
- [ ] Every relationship has a table row; every arrow carries its row's number unless rule 4 leaves it unlabelled; every Relationship cell is a specific verb phrase ending in a preposition, then `[protocol]` when known, **and nothing after it** (no `— inferred`, `proposed`, `unknown`, `[protocol unknown]`); the verb says what is done or what moves — no `Uses`, `Integrates with` or other generic verb.
- [ ] Protocol on every process/network-boundary crossing, none in-process, none on context/landscape.
- [ ] Unidirectional, initiating → receiving; messages producer → topic → consumer; email, SMS or notification to a person `-.->`; no two-headed arrows; `-->` synchronous, `-.->` asynchronous, keyed with those words in every diagram; **every solid arrow is a call whose caller waits, every dashed arrow a message picked up later — no key or prose line excepts an arrow from its style**.
- [ ] Plans: every new, changed or removed element and relationship marked in the fence (an unlabelled arrow: in the key's `no number:` clause) and in the table, in every view where it appears, supporting role included; **every new element is `+` on its own node — a new person or outside system too, not only its arrows; every removed element or arrow is drawn with `-` and has a `-` table row, never only in `Not shown:`; every element a plan step edits, or whose payload, schema or contract changes, is `~`; no `~` on an element that fails the rule-10 test — an endpoint of a changed arrow only, an element outside our team, or an element changed only to host a step the request left unstated**.
