# The Granite agent

**`granite-agent/1`.** The standard for agents written on Granite in Swift: what an agent declares, how a host
finds it and calls it, and how one runs in a process of its own, on this machine or, later, another.

"Must" marks a rule a conforming agent or host keeps. Everything else describes. The machine-readable half is
generated from the code and checked against it:

| File | What it describes |
| --- | --- |
| [`granite-agent-entry.schema.json`](granite-agent-entry.schema.json) | One agent, described (§7) |
| [`granite-agent-wire.schema.json`](granite-agent-wire.schema.json) | Every message of the wire (§8) |
| [`granite-agent-installation.schema.json`](granite-agent-installation.schema.json) | An installed runner's record (§10) |
| [`granite-agent-answer.schema.json`](granite-agent-answer.schema.json) | A package call's answer, `granite-answer/1` (§4.2) |

## 1. Terms

- **Agent**: work that runs off the main thread and streams what it finds, so a person sees it as it goes.
- **Run**: one execution of an agent, for one input.
- **Package agent**: an agent shipped as a Swift package of its own and called by its word with JSON.
- **Worker spec**: a worker a host spawns on its own model, described by a package.
- **Host**: the app or process that calls an agent, and offers it a folder, an ask, notes, a model and the
  secrets it holds for it.
- **Call**: one request of a package agent: an input in; an output, or a failure, out.
- **Entry**: an agent described as data (§7).
- **Word**: an agent's name, as a host calls it and a model names it.
- **Runner**: an executable that carries package agents and answers calls on the wire (§8).
- **Shelf**: a folder of installed runners (§10).

## 2. The shapes of a Granite agent

### 2.1 An agent on a center

A `GraniteAgent` is declared on a Granite center beside its events, with `@Agent(concurrency) var name: Name.Agent`.
It declares an `Input`, an `Event` and a `Compute`, and two functions:

- `run(_:context:)` computes off main and streams events. It must not touch state. Children start through
  `context.spawn`, and `context.isCancelled` is its cooperative check.
- `reduce(state:event:run:)` folds each event into the center's state, on main, keyed by run. It is the only
  writer of what the run found.

`key(_:)` says which runs are the same, and `concurrency` says what a second send with a live key does:

| Concurrency | A second send while the first runs |
| --- | --- |
| `.supersede` | cancels the first and starts (the default) |
| `.drop` | is ignored |
| `.merge` | is handed to the live run (`merge`) |
| `.parallel(max:)` | runs beside it, up to `max` at once |

### 2.2 A package agent

A `GraniteAgentPackage` is a type in a package of its own:

```swift
public struct Marble: GraniteAgentPackage {
    public struct Input: Codable, Sendable { public var path: String; public var filter: MarbleFilter?; public var directory: String? }
    public typealias Event = MarbleFrame
    public typealias Output = MarbleResult
    public typealias Compute = MarbleCompute

    public static let word = "marble"
    public static let summary = "gives a photo a look from its catalog (sepia) on the GPU and writes the result beside it."
    public static let fields = ["path": "the photo to filter, relative to the project"]

    public static func compute() async throws -> MarbleCompute { try MarbleCompute() }
    public init() {}
    public func run(_ input: Input, context: Context) -> AsyncThrowingStream<MarbleFrame, Error> { … }
}
```

- It must declare `word`, `summary`, `Input` and `Output` (both `Codable`), and `run`.
- It may declare `fields`, `guide`, `lanes` (2 when left out), `makes`, `takes`, `keeps`, `needs`, `phases`,
  `requires`, `secrets`, `actions` and `references` (§3), and `compute()`.
- Its `Output` should conform to `AgentAnswer` (§4.2): an output that does is checked and stamped before it
  leaves the process. One that does not answers as it always did, until the requirement lands (§11).
- `output(from:)` reads the answer off the run's events. When the output is the event type, it is the last event.
- A run must not touch state. Granite hosts each call on a center of its own and reduces the run's events there.

### 2.3 A worker spec

A `GraniteWorkerSpec` describes a worker the host runs on its own model: its `word` and `summary`, the host's
tools it may use by name (`toolNames`), a `budget` (`reading` or `shell`), whether it runs commands (`shell`),
an `opening` for its prompt, and a `reportRule`. It runs no code of its own.

### 2.4 The record

An agent is found, never listed. A package must place one record per agent in the binary:

```swift
@used @section("__DATA_CONST,__granite")
let marbleRecord: GraniteRoster.Record = { GraniteRoster.record(Marble.self) }   // record(worker:) for a spec
```

`GraniteRoster.discovered()` calls every record in every loaded image. A host or runner that links the package
finds its agents with nothing listed and nothing imported. A word is one agent: of two entries with one word,
the first found is kept.

## 3. Words and descriptions

- `word` must be lowercase, one word (`^[a-z][a-z0-9-]*$`), and unique among the agents a host runs.
- `summary` is one sentence of what the agent does. A host shows it to a model beside the tool.
- `guide` is how to use the agent well: what to ask of it, what to give it, what it is not for. A host puts
  it in front of the model when a person asks for the agent by name.
- `fields` holds a note per input field, shown beside the field.
- `makes` lists what the agent makes, one `AgentMake` per kind: `kind` (one lowercase word), `what` (what it is,
  in the words a reading can match to a request), `into` (where it writes, relative to the host's folder, `*` for
  one path component) and `never` (what it never does). A host reads a path under `into` as the agent's to write,
  and tells a model what each kind is. An answer's `made` and `expected` kinds are these kinds (§4.2).

```swift
static let makes = [AgentMake(kind: "view", what: "the social screens as reusable SwiftUI views; pages show them",
                              into: ["Shared/Views/Social/*"], never: "routes; never a page, a service or a model type")]
```

- `takes` lists what the agent reads from the host's attachments, as UTType identifiers (`public.image`). A host
  hands a run only the files whose type conforms to one of them (§6), so an agent that declares nothing is
  handed none.
- `keeps` says what the agent keeps between calls, in a sentence a host may show a person ("the signatures of
  the images you watermark"). Declaring one asks the host for a folder of the agent's own (§6).

- `needs` lists the other agents it calls to do its work, each an `AgentNeed`: the needed agent's `word`, `why`
  in a sentence a host may show, and a `source` (a git URL) for a host that has no store to find it in. A run
  calls them through its host (§6) and must call no other: a call to a word it does not declare is its own fault,
  refused before it leaves the run.

```swift
static let takes = ["public.image"]
static let keeps: String? = "the signatures of the images you watermark, so a later call can say whose they are"
static let needs = [AgentNeed(word: "veil", why: "seals each rendered page", source: "https://github.com/rao-craft/VeilAgent")]
```

With `makes`, they say what passes between an agent and its host outside the input: `takes` what it reads from
the host, `keeps` what it keeps with the host, `needs` whom it asks the host to call, and `makes` what it writes
into the host's folder.

- `phases` lists the phases of a host's work in which the host's model may call the agent on its own choice, each
  an `AgentPhase`. It is the agent's own statement of where it is available: a host shows it to its model
  ("available in sourcing, strategizing, craft, test"), offers the agent in those phases only, and hands every
  call the phase it is made in (§6).

  | Phase | The host is | A call made there |
  | --- | --- | --- |
  | `sourcing` | Gathering what an answer or a plan will stand on | Changes nothing |
  | `strategizing` | Deciding what to do: a plan is being written | Changes nothing |
  | `craft` | Doing the work | May make and change things |
  | `test` | Checking the work, and putting right what the checks found | May make and change things |
  | `writing` | Bringing a file into a writer's manuscript, on the person's choice of this agent | May make things |

  - An agent that lists none is available in `craft` and `test`. An empty list means only on a person's word.
  - `writing` is not a phase of a run. A host calls an agent there when a writer brings a file into their
    manuscript and picks that agent to bring it: the agent `takes` the file's type, reads the attachment it is
    handed, and answers with what the manuscript holds in its place, a picture written into the host's folder
    and named as the answer's lead `path`. A host that has no manuscript never calls it there. A host from
    before `writing` drops an installation that lists it, so an agent that lists it needs a host that knows it.
  - An agent that lists `sourcing` or `strategizing` must change nothing in a call made there: no file in the
    host's folder, nothing outside the machine. An answer from such a call that names a path in the host's
    folder is refused as kind `answer` (§4.4). What it writes under its own folder (`keeps`) is not held.
  - An agent should read the phase and do what matters then: what an answer stands on while the host sources,
    what a plan must say while it strategizes, the step at hand in craft, what was made read back in test. A
    field the call fills must win over what the phase would choose.
  - A host may call an agent in any phase on a person's word. An agent called in a phase it did not list made
    no promise about it.
- `requires` lists what must be true of the machine for a call to work, each an `AgentRequirement`, one
  lowercase word: `internet` is the first. A host offers the agent only while each requirement it knows holds,
  and must ignore one it does not know.

```swift
static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]
static let requires: [AgentRequirement] = [.internet]
```

They say when a host offers the agent at all: in which phases of its work, and on what kind of machine.

- `secrets` lists the secrets the agent may ask its host for, each an `AgentSecret`: its `name`, as an
  environment variable is named (`^[A-Z][A-Z0-9_]*$`, `EXAMPLE_TOKEN`), `why` in a sentence a host may show, and a
  `url` where a person makes one. A host shows them, keeps the values the person enters, and hands a call the ones
  it holds (§6), never in its input. A run reads no other: the host hands it none. An answer asks for a missing one
  by name (`secret`, §4.3).

```swift
static let token = AgentSecret(name: "EXAMPLE_TOKEN", why: "signs the example CLI in", url: "https://example.com/settings/tokens")
static let secrets = [token]
```

It says what an agent may be handed that no input carries, and no answer says back.

- `actions` lists what a call may ask the agent to do, each an `AgentAction`. A call names one in the input's
  `action` field; a call that leaves the field out does what its phase's default is. An agent that declares none
  answers as it always did, and its entry, answer, check and line are unchanged.

  | Field | What it holds | Left out |
  | --- | --- | --- |
  | `name` | what a call names it by in its `action` field: one lowercase word, unique among the agent's | never |
  | `effect` | `looks` (changes nothing: no file in the host's folder, nothing off the machine) or `acts` (may make and change things) | never |
  | `reads` | the input fields it reads besides `action`; `[]` reads no field | it reads every field |
  | `required` | the fields a call that names it must give, among those it reads | it requires none |
  | `knows` | the tables it knows, by name, among the agent's `references` | it knows none |
  | `gives` | the agent's own answer keys every answer of it carries, never null | it gives none always |
  | `mayGive` | the agent's own answer keys an answer of it may carry | it gives none sometimes |
  | `makes` | the kinds, among the agent's `makes`, its answer's `made` and `expected` may name | it makes nothing |
  | `defaultIn` | the phases in which a call that names no action does it | it is no phase's default |

  - An action that looks makes nothing, and is available in every phase the agent lists. One that acts is available
    in `craft` and `test`, and is never the default of a phase that changes nothing.
  - Build them from the enum the run switches on and the tables it already reads, never as a copy beside them: the
    runner holds every answer to its action, so a declaration that drifts from the run is refused in the agent's own
    tests.
- `references` lists the tables its actions know, as data, each an `AgentReference`: rows found by a key, each with
  the part of an answer a knowing action gives for that key.

  | Field | What it holds |
  | --- | --- |
  | `name` | the table's name, one lowercase word: `themes` |
  | `by` | what a row is found by, one lowercase word: `name`, `address` |
  | `from` | where a call's key is read, in reading order: `ask` (the person's words, §6) and/or input fields; at least one |
  | `rows` | each a `Row`: its `key`, and `answers`, the part of an answer a knowing action gives for it (`{"deck": {"font": "serif"}}`) |

  - A row's `answers` is held to `output` in part: no field is demanded, and none the Output does not carry is
    allowed. Every action that knows the table gives its top keys.
  - A table read from a choice field has one row per choice.
  - A row is a fact a call stands on, not a promise an answer is held to: a call's own fields win over the ask.

A made-up deck agent, `slate`:

```swift
static let themes = AgentReference(name: "themes", by: "name", from: [AgentReference.ask, "theme"],
                                   rows: SlateTheme.allCases.map { AgentReference.Row($0.rawValue, answers: "deck", $0.look) })
static let references = [themes]
static let actions: [AgentAction] = [
    .looks("outline", gives: ["outline"], defaultIn: [.sourcing, .strategizing]),
    .acts("deck", knows: ["themes"], gives: ["deck"], makes: ["deck"], defaultIn: [.craft]),
    .acts("export", reads: ["path"], required: ["path"], gives: ["pages"], makes: ["pdf"]),
]
```

The line a host shows its model, read off the entry alone (`AgentActionStatement.line`):

```
Actions, by `action` (left out, the phase's default): outline (looks; default in sourcing, strategizing; gives outline); deck (acts; default in craft; gives deck); export(path) (acts; gives pages). Knows themes by name, read from the ask or `theme`, setting deck font, palette: harbor, ledger.
```

Where the agent is used, a host says the whole declaration (`AgentActionStatement.said`): each action's effect,
defaults, what it reads, requires, knows, makes and gives, and each row's values.

They say what passes inside a call: what each action reads and knows, and the keys its answer gives back, so a host
can show them as facts and hold each answer to them.

## 4. Input and output

### 4.1 Input

- An `Input` must be `Codable`. A host reads its schema off its own decoding (`GraniteSchema.of`):
  - A field read with `decodeIfPresent` is optional, so a field a call may leave out must be optional. A
    default value in a synthesized `init(from:)` still decodes as required.
  - A `String` enum that is `CaseIterable` is a choice of its cases.
  - A field named `directory` is the host's (§6). A host must fill it, and must not show it to a model.
  - A field named `action` is the agent's own: a choice whose values are its actions (§3), left out when the phase
    chooses. A field an action `requires` must be given when a call names it.
- `compute()` is made once per process, on the first call; a process that never calls makes none.
- `lanes` caps how many calls of the agent run at once.

### 4.2 The answer: `granite-answer/1`

An `Output` must be `Codable`. Files the call wrote must be named in `path` or `paths`, as absolute paths or
relative to `directory`; a host counts them as the call's changes. An `Output` that conforms to `AgentAnswer`
answers `granite-answer/1`: one JSON object whose reserved keys a host reads, beside the package's own, which a
host passes on without reading.

```json
{"format": "granite-answer/1", "agent": {"word": "loom"},
 "path": "/p/Shared/Views/Social/FeedView.swift",
 "paths": ["/p/Shared/Views/Social/FeedView.swift", "/p/Shared/Views/Social/Conformances/Post+Post.swift"],
 "expected": [{"kind": "view", "name": "FeedView"}, {"kind": "conformance", "name": "Post"}],
 "made": [{"kind": "view", "name": "FeedView", "path": "/p/Shared/Views/Social/FeedView.swift", "state": "written"},
          {"kind": "conformance", "name": "Post", "path": "/p/Shared/Views/Social/Conformances/Post+Post.swift", "state": "rewritten"}],
 "problems": [{"kind": "skipped", "text": "edited=nil left out: a property a line leaves out shows its default"}],
 "notes": ["`Post` is declared in MarginKit, so the conformances import it."],
 "interactions": [{"kind": "preview", "paths": ["/p/Shared/Views/Social/FeedView.swift"], "title": "FeedView"}],
 "views": ["FeedView"], "schema": "AppSocial"}
```

| Key | Who writes it | What it holds |
| --- | --- | --- |
| `format` | the runner | `granite-answer/1` |
| `agent` | the runner | `{"word": …}` |
| `path` | the package | the first file it wrote, or null |
| `paths` | the package | every file it wrote or removed; `[]` when none |
| `notes` | the package | what the model should know, one sentence each |
| `made` | the package | what it made: `kind` (one of its `makes`), `name`, `path`, `state` (`written`, `rewritten`, `unchanged`, `removed`) |
| `expected` | the package | what its call asked for, as it read the call: `kind`, `name`, the measure `made` is held to |
| `problems` | the package | what it could only do in part (a fallback, a model that said nothing): `kind`, `text`; not a refusal |
| `payloads` | the package | files among `paths` that follow a standard of their own: `path`, and `schema`, the id the file's own `schema` key says (`craft-timeseries/1`) |
| `interactions` | the package | what it asks a client to do (§4.3): `kind` (`preview`, `signin`, `secret`), what it is about (`paths`, the files, lead first, each one of `paths`; `url` and `code`; `name`, `why` and `keep`), `title`; a client performs the interactions it has and ignores the rest |
| `action` | the package (the runner, for one action and no `action` field) | the action the call did, one of its package's `actions` (§3); held only when it declares some |

A runner checks every conforming answer before it is sent (`AgentAnswerCheck`), and refuses it as kind `answer`
(§4.4) when:

- `format` or `agent` is in it (they are the runner's to write);
- `paths` is missing, or `path` is not one of `paths`;
- a `made` or `expected` kind is not one the package declares in `makes`, or a `made` item lacks its `kind` or
  `name`, or a written or rewritten one names no `path` among `paths`;
- a payload is not among `paths`, is not a JSON object on disk, or its own `schema` is not the one named;
- an interaction has no `kind`, or one that is not one lowercase word; a `preview` names no file; its `paths`
  names a file twice, or one that is not among `paths` or not on disk; its `url` is not an http or https address;
  a `signin` names no `url`; a `secret` names no `name`, names one the package does not declare in `secrets`, or
  carries any key but `kind`, `name`, `why`, `url`, `keep` and `title`;
- `problems` or `notes` is not a list of its shape.

Paths are compared as files: each read against `directory` when relative and standardized. The key a host reads
for measure is `made` against `expected`: what the agent was told, and what it made of it.

For an agent that declares `actions` (§3), the runner and its host both hold each answer to the action it says it did
(`AgentAnswerCheck.actionProblems`), and refuse it as kind `answer` when:

- `action` is missing or not a string, or is not one of its actions;
- the call named an action, and the answer says another;
- the call named none, in a phase it lists where some actions are the default, and the answer says one that is not;
- the action acts, and the call was made in a phase it lists that changes nothing;
- a key the action `gives` is missing or null;
- an own key (one not reserved), not null, is one the action neither gives nor may give;
- a given value is not what its Output's decoding reads (`output`, §7): a string, an integer (a number admits one), a
  boolean, one of a choice's values, a list, an object with its required fields;
- the action looks, and `paths` names a file in the host's folder, or a `made` item was `written`, `rewritten` or
  `removed` (a missing `state` is `written`);
- a `made` or `expected` kind is not one the action `makes`.

The top is closed and the levels below are open: an answer's own keys are exactly what its action gives or may give,
and below the top a key the schema does not name passes, so a field the decoding did not reveal is untyped, never
refused. A key whose value is null counts as absent in every rule. A package of one action whose input takes no
`action` need not say it (or may say null): the runner fills it, the one change to the answer's bytes. Not held:
fields a call gave that its action does not read, an answer against a reference's row, what a call did off the
machine, and the `action` key of an agent that declares no actions.

### 4.3 Interactions

An answer's `interactions` say what the agent would like the person to do with what it made, or for the agent
(sign in where its CLI waits, enter a secret it needs), in words any client reads. An agent never names a
client's UI. A client performs each interaction it has a compatible way to perform, and ignores the rest: the
files are in `paths` either way, so a client with none loses nothing.

| Kind | What a client is asked | With |
| --- | --- | --- |
| `preview` | show these files to the person, the first in front | `paths` |
| `signin` | open a page and enter a one-time code there: a sign-in the agent's CLI started and waits on | `url`, `code` |
| `secret` | let the person enter a secret the agent needs into the host, which keeps it and hands it to the agent's later calls | `name`, `why`, `url`, `keep` |

- `kind` is one lowercase word. A client must not fail on a kind it does not know, and the runner's check does
  not hold a kind to this table, so an agent may say a kind before clients perform it.
- `paths` are the files it is about, lead first. Each must be one of the answer's `paths`, on disk. A `preview`
  names at least one; a kind about no file leaves `paths` out.
- `url` is a web page, an http or https address: for `signin` the one to open, for `secret` where a person makes
  one. A client must not open an address of any other scheme.
- `code` is the code a `signin` asks the person to enter at `url`. It is short-lived and not a credential: what the
  sign-in grants stays with the agent's CLI. A web flow with no code leaves it out.
- `name` is one of the agent's `secrets` (§3), and `why` what it is for. `keep` is how the host keeps the value:
  `stored` (for the agent's later calls, until the person removes it; what a host does when `keep` is left out) or
  `once` (for its next call alone).
- **A secret is named, never held.** A `secret` carries no value and no key but its own. The person enters the
  value into the host, never into a model's composer or the answer, and the host hands it to calls as §6 says.
- `title` is a caption a client may show beside it.
- A kind is added to this table when a client needs one, as a minor change (§11).

```swift
var interactions: [AgentInteraction] { [.preview(["veil/beach.marked.png", "veil/beach.digest.png"], title: "Watermarked")] }
var interactions: [AgentInteraction] { [.signin(url: "https://example.com/device", code: "WDJB-MJHT", title: "Sign in to Example")] }
var interactions: [AgentInteraction] { [.secret(Self.token)] }   // keep: .once for one call alone
```

### 4.4 Refusals

Every way a call is not answered is one shape, `AgentRefusal`: a `kind` and `reasons`, one sentence each with its
fix in it. A package throws one, or an error of its own type that is `AgentRefusing`:

| Kind | When |
| --- | --- |
| `input` | the call's JSON does not read as the input, or a call names an action and leaves out a field it requires |
| `call` | the call cannot be honoured as written: the fix is the caller's |
| `build` | a build the call needs failed |
| `device` | a device or simulator the call needs failed |
| `model` | the host's model gave nothing usable |
| `parse` | Swift the package wrote did not parse, so nothing was written |
| `reach` | a service it reads could not be reached: try later |
| `answer` | its answer broke `granite-answer/1` (§4.2): the package's own bug |
| `host` | the host could not serve it |

An error that is neither is the package's fault, not a refusal: a host says it as it is and does not ask the
caller to correct it.

## 5. The input schema as data

A schema crosses a process, or sits in a record, in this form. It reads back exactly, field order and `any`
included:

```json
{"object": [
  {"name": "path", "required": true, "schema": "string"},
  {"name": "filter", "required": false, "schema": {"choice": ["sepia"]}},
  {"name": "sizes", "required": false, "schema": {"array": "integer"}},
  {"name": "extra", "required": false, "schema": "any"}
]}
```

A scalar is a word: `string`, `integer`, `number`, `boolean` or `any`. Anything else is exactly one key:
`choice` (the values), `array` (the element's schema) or `object` (the fields, in order). A host shows a model
JSON Schema instead, from `jsonSchema(notes:hiding:)`, which is not this form and does not read back.

A schema is read by decoding the type once from nothing. A required value whose type cannot be made from nothing (a
colour that must parse) ends the walk there, and what comes after it is not read. A type that conforms to
`GraniteSchemaPlaceholder` names a value to stand in, so the walk goes on past it; the stand-in is made only for the
walk. `GraniteSchema.stops(of:)` names where a walk ended, as paths (`spec.accent`, `plan.blocks[].title`), so an
agent whose answer keys are read only in part can see which type to give a stand-in.

## 6. What a host offers

A run reads what its host offers through `context.host`, an `AgentHost`:

| | What it is | When absent |
| --- | --- | --- |
| `directory` | The folder the host works in | nil: the call has no folder |
| `ask` | What the person asked, in their words | nil: no person asked (a script, a test) |
| `phase` | The phase of the host's work the call is made in (`AgentPhase`, §3) | nil: the host has no phases, and the run does as its input asks |
| `attachments` | The person's files the host hands the run, absolute paths: only those whose type the agent `takes` (§3) | `[]`: none, or the agent takes none |
| `support` | A folder of the agent's own, which the host keeps across calls, installs and rebuilds | nil: the host offers none, or the agent declares no `keeps` |
| `note(_:)` | A line of progress the host shows as it shows its agents' work | Does nothing |
| `model` | The model the host has loaded (`AgentHostModel`) | nil: the host has none |
| `agents` | The agents the host calls for the run (`AgentHostAgents`): the agent's `needs` it can serve, in `words` | nil: the host calls none |
| `secrets` | The names of the secrets the host holds for the agent, among those it declares (§3); `secret(name)` reads a value | `[]`, and `secret` answers nil: the host holds none |

- `model.object(schema:system:user:maxTokens:seconds:)` answers a JSON object that fits a JSON Schema.
- `model.text(system:user:maxTokens:seconds:)` answers text.
- An agent that cannot work without the model must ask `context.host.model(for: word)`. It throws
  `AgentHostError.noModel`, a sentence naming the agent, when there is none.
- A failed ask throws `AgentHostError.noAnswer`. An answer that does not decode throws `.answer`.
- `agents.call(word, input:)` calls a needed agent with JSON and answers its JSON (a typed `call(_:input:as:)` too).
  The host runs it as a call of its own: its own process, its own folder, its own lane; it shares only the
  host's folder. `context.host.agents(for: word, needing: need)` throws `AgentHostError.noAgent`, naming the
  install, when the host cannot call it.
- What a needed agent refuses or fails throws `AgentHostError.agent`, its refusal inside: a refusal of kind
  `host` to the caller, since the caller's call was not what was wrong. A word the agent never declared throws
  `.undeclared`, a fault.
- The ask is never a field of `Input`. A model writes a call's input; it never writes what the person asked.
- The phase is never a field of `Input` either. The host knows which phase its work is in and says it; a model
  does not write it. A host hands the agents it calls for a run (`agents`) the phase it handed that run.
- **A secret is never a field of `Input`, and never said.** The person enters it into the host (a `secret`
  interaction asks, §4.3), and the host hands a call only the secrets its agent declares. A run must pass a value
  only to the process that needs it (its stdin, or a child's environment), never an argument, an answer, a note or
  a file. Whatever a run says back through its host (its answer, its notes, its asks of the model, its calls of
  other agents, the sentence it fails with) has every value it holds withheld, said as `[secret NAME]`.
- A host must keep a value out of a model's context, a call's input and every record, and should keep it where its
  system keeps secrets (a keychain), under the agent and the secret's name.
- Attachments and the support folder are never fields of `Input` either. A model names the files it means in
  the input (a `path`); the files the person attached ride the host, and an agent reads the one a call means
  from `attachments` when its input names none.
- **The host places it, the agent says what.** An agent says what it keeps (`keeps`); where the folder is
  belongs to the host. An agent must keep its files under `support` only, never in a folder of its own choosing
  under `~`. A host must keep the folder across calls, installs and rebuilds, and should remove it only when the
  person asks.

## 7. The entry

An entry is one agent described as data: everything a host needs to offer the agent and call it without the
type that declares it. `--describe` prints entries (§8), an installation keeps them (§10), and the entry schema
holds them.

```json
{"kind": "package", "word": "marble", "summary": "gives a photo a look from its catalog (sepia) on the GPU …",
 "module": "MarbleAgent", "type": "MarbleAgent.Marble", "schema": {"object": […]},
 "fields": {"path": "the photo to filter, relative to the project"}, "lanes": 2, "guide": "…"}
```

- Every entry has `kind` (`package` or `worker`), `word`, `summary`, `module` and `type`.
- A package's entry adds `schema`, `fields`, `lanes`, `guide`, `makes`, `takes`, `keeps`, `needs`, `phases`,
  `requires` and `secrets` (§3), so a host knows what to hand a call, whether to place a folder for it, which
  agents to offer it, in which phases its model may call it, what the machine must offer and which secrets it may
  ask for, without running the agent.
- `phases` is left out by an agent that lists none (craft and test), `requires` by one that requires nothing, and
  `secrets` by one that asks for none.
- A package's entry adds `actions`, `references` and `output` (§3), each left out when there are none. `output` is
  the Output's schema (§5) cut to the keys some action gives or may give, in decoding order, so a host holds an
  answer without the type. `references` is sent even with no actions, so an installer can say a table is known by
  none.
- A worker's entry adds `toolNames`, `budget`, `shell` and `reportRule`. A worker described by an entry opens
  its prompt as its host's workers do.

## 8. The wire

A runner and its host speak `granite-agent/1`: JSON objects, one per line (UTF-8, ending `\n`). Each names
itself by its one key. The runner writes to its stdout and reads its stdin. Its stderr is its log.

- **Stdout is the wire's alone.** Nothing else may write to it. A runner must move the real stdout aside
  before any package runs (`AgentServer.main()` does), so a `print` lands in the log.
- **One call per process.** A runner answers one `perform` with exactly one `output` or `failed`, then exits.

| Message | From | When | Body |
| --- | --- | --- | --- |
| `hello` | runner | first | `wire` (`"granite-agent/1"`), `pid`, `answer` (`"granite-answer/1"` from a runner whose calls keep it) |
| `perform` | host | after `hello` | `word`, `input`, `directory`, `ask`, `phase`, `attachments`, `support`, `agents` and `secrets` (§6, each only when the host offers it), `model` (whether the host offers one) |
| `note` | runner | any time | a line of progress |
| `model` | runner | any time | `id`, `kind` (`object` or `text`), `schema`, `system`, `user`, `maxTokens`, `seconds` |
| `answer` | host | after a `model` | `id`, and exactly one of `object`, `text` or `error` |
| `agent` | runner | any time | `id`, `word` (one of `perform`'s `agents`), `input`: a call of a needed agent |
| `called` | host | after an `agent` | `id`, and `output`, or `failed` with `refused` when the called agent refused |
| `output` | runner | last | the call's answer (§4.2), or a package's own JSON |
| `failed` | runner | last | a sentence: why the call failed; beside it, `refused` (§4.4) when it was refused |
| `cancel` | host | any time | `{}`: end the call |
| `entries` | runner | with `--describe` only | the entries it carries (§7) |

A call, line by line:

```
← {"hello":{"pid":4512,"wire":"granite-agent/1"}}
→ {"perform":{"ask":"make a graphic of the flow","directory":"/p","input":{"sources":["Sources"]},"model":true,"word":"plate"}}
← {"note":"planning the plate from 11 parts and 11 references"}
← {"model":{"id":1,"kind":"object","maxTokens":3000,"schema":{…},"seconds":300,"system":"…","user":"…"}}
→ {"answer":{"id":1,"object":{…}}}
← {"note":"round 1: measured clean"}
← {"output":{"agent":{"word":"plate"},"format":"granite-answer/1","made":[{"kind":"plate","name":"one-turn-every-service","path":"/p/docs/one-turn-every-service.png","state":"written"}],"path":"/p/docs/one-turn-every-service.png","paths":["/p/docs/one-turn-every-service.png"],"width":3200}}
```

Further rules:

- **Answers match by `id`.** Asks may overlap, and an answer may come in any order. `agent` calls keep ids of
  their own, answered by `called`.
- **A needed agent is the host's call.** The host runs it as it runs any call (its own process, its own support
  folder and lane) and answers `called`. A host must refuse a word that is not among the `agents` it offered,
  and must refuse a cycle (an agent called again inside its own call) before it waits on a lane.
- **A secret crosses once.** `perform.secrets`, name to value, is the only place a value travels: on the runner's
  stdin, never its arguments or its environment. A host sends only the secrets the agent declares, and a runner
  hands its run only those. Neither side logs a value: a trace, or a report of a line it could not read, says a
  perform's secrets by name alone.
- **Ending a call.** `cancel`, or SIGTERM to the runner's process group, ends the run, and the runner says
  `failed`. A host that receives no answer must end the process: SIGTERM, then SIGKILL after a grace.
- **The host's end closing is not a cancel.** It means the host sends nothing more. The call runs on, and an
  ask of the model is told there is no answer.
- **Exit codes:**
  - `0`: answered.
  - `1`: failed.
  - `2`: the host said something that is not a call, or left before making one.
  - `3`: refused.
  - `130`: cancelled.
- **A refusal or a fault.** From a runner whose `hello` names `answer`, a `failed` line with `refused` is a
  refusal and one without is the agent's fault. From a runner that names none, a host cannot tell them apart.
- **The host counts the asks.** Every `model` message is one ask of the host's model; a host counts them per
  call and reports them with what the process took (`AgentProcessCost.asks`).
- **Unknown fields are ignored; unknown messages are not.** A reader must ignore a field it does not know. A
  message it does not know ends the call as a fault of the wire.
- **The runner's main is never blocked.** Granite reduces on main, so the runner's `main` must be async and
  only await, and the wire must be read on a thread of its own.

A runner is one file in an executable that links the packages and imports none of them:

```swift
import GraniteAgents

@main
enum Agent {
    static func main() async { await AgentServer.main() }
}
```

`agent --describe` writes one `entries` line and exits, making no compute.

## 9. Lifecycle

- **One process, one call, then released.** A host spawns a runner for a call, and the process exits when it
  has answered. What the call made goes with it: a GPU device, a web page, a model's asks. Between calls,
  nothing of the agent is resident.
- **Each call starts fresh.** `compute()` is made in the call's process.
- **A host measures what the process took.** It reaps the process and reports wall time, CPU time and peak
  resident memory: "released · peak 412 MB · 1.8 s CPU in 2.4 s". That is the measure a scheduler places a call
  by.
- **Lanes cap processes.** A host runs at most `lanes` processes of one agent at once.

## 10. Installation

A host installs a package as a runner on its shelf:

1. **Fetch.** A repository is cloned at a revision, or its default branch's head. A folder is used as it is. A
   store's listing (`{"delivered": "<id>"}`) is fetched from the store at what the listing pins then, and the
   record keeps only the listing.
2. **Read the manifest.** `swift package dump-package` gives the package's name, its libraries, the macOS it
   needs, and its Granite requirement. A package that does not depend on Granite is refused.
3. **Write the runner.** One executable target, `agent`, depends on every library of the package and on
   `GraniteAgents` at the package's own requirement. Its one file is the runner of §8.
4. **Build** it in release. The runner is written with nothing resolved, so its dependencies resolve afresh on
   every install. `dependencies` records what they resolved to: each pin of the runner's `Package.resolved`, a
   remote package by identity, at its commit. A folder dependency is not pinned, so it is not recorded.
5. **Describe and check.** `agent --describe` gives its entries. A runner with none, or with a word another
   installation carries, or with an entry whose actions break their declaration (`AgentActionCheck`), is refused.
6. **Finish and install.** A host may finish the staged build first: strip or sign `agent`, or put beside it
   what it needs at run time. Then `agent`, every resource bundle and whatever was put beside it go into
   `<shelf>/<Name>/` with `installation.json`, whole or not at all. Only `agent` is hashed, and a build that
   does not finish leaves the installation as it was.

```json
{"format": "granite-agent-installation/1", "name": "PlateAgent",
 "source": {"url": "https://github.com/riteshpakala/PlateAgent.git"}, "revision": "f9bdda72…",
 "granite": "e64723f3…", "dependencies": {"granite": "e64723f3…"}, "executable": "agent", "sha256": "…",
 "size": 9123456, "modified": 1793427000.5, "builtAt": "2026-10-31T08:00:00Z", "entries": [ … ]}
```

- **Tamper rule.** A shelf is a folder anything running as the user can write to. A host must check the
  executable's SHA-256 against the record before a launch, whenever its `size` or `modified` changed. It must
  not run one that differs; installing again is the way back.
- **Offering an installation.** A host offers a shelf's agents from the records alone, without running a
  runner. It reads the shelf again when a record changes.
- **Update and rebuild.** Both install again from the record and replace the installation whole. An update
  takes the source at its newest: a repository at its default branch's head. A rebuild takes it as it was
  built, and keeps the record's `source` as it was: a repository at the recorded `revision`, a folder as it is,
  a listing at what its store pins now. A repository's code stays, its dependencies resolve afresh, and
  comparing `dependencies` says what moved. The host keeps the agent's support folder (§6) through both.

## 11. Versioning

- **The version.** `granite-agent/<major>` names the wire, the entry and the installation together.
- **A minor change** adds an optional field. A reader must ignore fields it does not know, so it stays
  `granite-agent/1`. `makes`, `hello.answer`, `refused`, the answer's reserved keys, `takes`, `keeps`,
  `needs`, `phases`, `requires`, `secrets`, `actions`, `references`, `output`, `perform`'s `attachments`, `support`,
  `agents`, `phase` and `secrets`, and the installation's `dependencies` came so. The
  `agent` and `called` messages came in place too, while Granite is unreleased: a runner sends `agent` only
  when its host's `perform` offered `agents`, so a host from before them is never sent one.
- **The answer.** `granite-answer/<major>` names the answer (§4.2) apart from the wire: a new reserved key is
  minor, and so is a new interaction kind (§4.3); `interactions` came so, then `signin` and `secret` with their
  optional fields, then the reserved `action`, and the answer stayed `granite-answer/1`. Conforming is opt-in until every agent of a shelf conforms; then `Output: AgentAnswer` is required,
  in a release of its own, so no install of an older agent stops building in between.
- **A breaking change** takes the next major. A host must refuse a runner whose `hello` names a major it does
  not speak, with a sentence.
- **Records.** An installation's `format` names its record's version, and a host skips a record it cannot read.

## 12. Checklists

**A package author:**

- [ ] The package depends on `GraniteAgents` and imports nothing else of Granite's it does not use.
- [ ] Each agent declares a lowercase `word`, a one-sentence `summary`, `Codable` `Input` and `Output`, and a
      `run` that touches no state.
- [ ] A field a call may leave out is optional; choices are `CaseIterable` `String` enums; `directory` is the
      host's.
- [ ] Files written are named in `path` or `paths`.
- [ ] What it would like the person to do is said in `interactions` (`preview`, `signin`, `secret`), never as a
      client's UI by name.
- [ ] `makes` says each kind it makes and where; its `Output` is an `AgentAnswer` that says `made` against
      `expected`, and its errors are `AgentRefusal`s or `AgentRefusing`.
- [ ] Compute is made in `compute()`; the model is asked through `context.host.model(for:)`.
- [ ] An agent that reads the person's files declares `takes`, and reads the one a call means from
      `context.host.attachments`; one that keeps files between calls declares `keeps`, and writes them under
      `context.host.support` only.
- [ ] An agent that calls another declares it in `needs`, calls it only through `context.host.agents`, and says
      a needed agent's refusal as its host's.
- [ ] An agent a model may call before the work is under way lists its `phases`; a call made in `sourcing` or
      `strategizing` changes nothing; it reads `context.host.phase` and does what matters then. One that cannot
      work without the network declares `requires`.
- [ ] An agent that needs a token declares it in `secrets`, reads it through `context.host.secret(_:)`, and
      passes it to its CLI on stdin or in a child's environment, never an argument; without one it answers a
      `secret` interaction, and a sign-in its CLI started and waits on is a `signin`. It never says a value back.
- [ ] An agent that does more than one thing declares its `actions` from the enum its run switches on (each looks
      or acts, its defaults, what it reads, requires, makes and gives) and the tables they know as `references`;
      its answer says `action`; its test asserts `AgentActionCheck.problems(of:)` is empty and holds each action's
      answer with `AgentAnswerCheck.actionProblems`.
- [ ] `guide` says how to use it well when `summary` cannot.
- [ ] Each agent has its two-line record, and a test finds it with `GraniteRoster.discovered()`.
- [ ] Nothing prints for a host to read: notes go through `context.host.note`.

**A host:**

- [ ] It offers what it has through `AgentHost`, and fills `directory`.
- [ ] It hands a run only the attachments whose type the agent `takes`, and, when the agent declares `keeps`, a
      folder of the host's placing that outlives calls, installs and rebuilds.
- [ ] It runs a runner per call, speaks `granite-agent/1`, matches answers by id, and ends a process that
      does not answer.
- [ ] It offers a run the agents it `needs` that it can serve (`perform.agents`), runs each as a call of its own,
      answers `called` by id, and refuses an undeclared word and a cycle.
- [ ] It offers an agent to its model only in the `phases` the agent lists and while what it `requires` holds,
      shows the model the list as the agent's own statement, and hands every call its phase (`perform.phase`).
- [ ] It shows an agent's actions in the agent's own words (`AgentActionStatement.line`), says the whole
      declaration where the agent is used (`said`), and lets a call with no field reach an agent whose actions
      declare a default.
- [ ] It reaps each process, and reports what it took, its asks counted.
- [ ] It reads a refusal by its kind, and a fault as a fault.
- [ ] It performs the interactions it has a compatible way to perform, and ignores the rest, a kind it does not
      know included.
- [ ] It shows a `signin`'s page (http or https only) and code, and takes a `secret` in a field of its own, never
      a model's composer; it keeps the value out of every model context, input and record, and hands a call only
      the secrets its agent declares (`perform.secrets`).
- [ ] It installs from source (§10), refuses clashing words, and checks the digest before every launch.
- [ ] It rebuilds from the record: a repository at its recorded `revision`, its dependencies resolved afresh and
      recorded in `dependencies`.
- [ ] It offers a shelf from its records, and reads it again when they change.
