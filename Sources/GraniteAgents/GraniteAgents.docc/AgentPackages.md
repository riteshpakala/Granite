# Agent packages

Ship an agent as a Swift package of its own, and let any app that links it find it.

## Overview

An agent package is a Swift package that depends on `GraniteAgents` and declares one
``GraniteAgentPackage``: a word, a `Codable` input and output, the compute it makes for itself, and a
run that streams. The package declares no center, state or service. Granite hosts the run on a center
of its own (``AgentPackageCenter``), and an app runs it by its word, JSON in and JSON out.

The package also places a **record** in its binary: two lines that put the address of a function in the
`__DATA_CONST,__granite` section. An app that links the package calls
``GraniteRoster/discovered()`` and finds it there. Nothing in the app names the package: adding one is
adding a dependency, and removing it is removing the dependency.

### Make the package

```swift
// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MarbleAgent",
    platforms: [.macOS(.v14)],
    products: [.library(name: "MarbleAgent", targets: ["MarbleAgent"])],
    dependencies: [.package(url: "https://github.com/riteshpakala/Granite.git", branch: "main")],
    targets: [
        .target(name: "MarbleAgent", dependencies: [.product(name: "GraniteAgents", package: "Granite")]),
        .testTarget(name: "MarbleAgentTests", dependencies: ["MarbleAgent"]),
    ]
)
```

### Declare the agent

```swift
public struct MarbleAgent: GraniteAgentPackage {
    public struct Input: Codable, Sendable {
        public var path: String
        public var filter: MarbleFilter?      // optional: read with decodeIfPresent
        public var intensity: Double?
        public var directory: String?         // the host fills it, and does not show it to a model
    }
    public typealias Event = MarbleFrame
    public typealias Output = MarbleResult
    public typealias Compute = MarbleCompute

    public static let word = "marble"
    public static let summary = "filters a photo on the GPU and writes the result beside it."
    public static let fields = ["path": "the photo, relative to the project", "filter": "the look; sepia when left out"]

    public static func compute() async throws -> MarbleCompute { try MarbleCompute() }   // on the first call
    public static func output(from events: [MarbleFrame]) -> MarbleResult? { events.last?.result }

    public init() {}

    public func run(_ input: Input, context: Context) -> AsyncThrowingStream<MarbleFrame, Error> { … }
}
```

- `word` is how an app calls it: lowercase, one word, unique among what the app links.
- `fields` are the lines said beside the input's fields when an app shows the schema to a model.
- `compute()` runs once, on the first call, never when the app starts: a package that holds a GPU
  pipeline or a model costs nothing until it is asked for. `Compute == Void` needs none.
- `output(from:)` reads the answer off the events the run streamed. When `Output == Event`, it is the
  last event.
- `lanes` says how many calls run at once (two unless the package says otherwise); every call is a run
  of its own, so two calls never take each other's place.

### Write the record

```swift
@used @section("__DATA_CONST,__granite")
let marbleRecord: GraniteRoster.Record = { GraniteRoster.record(MarbleAgent.self) }
```

`@used` keeps the record through dead stripping; `@section` puts it beside every other record in the
image; ``GraniteRoster/discovered()`` calls each one and keeps one entry per word. It needs a Swift
compiler with the `@used` and `@section` attributes (Swift 6.4 has them).

### What the schema is

An app shows a model what a package takes as JSON Schema, read off the input's own decoding
(``GraniteSchema/of(_:)``): a field read with `decode` is required, one read with `decodeIfPresent` is
not, and an enum of `String` raw values that lists its cases is a choice of those values. So:

- make a field optional when a call may leave it out (a default value in a synthesized `init(from:)`
  still decodes as required);
- make an enum `CaseIterable` for its cases to reach the model;
- a field named `directory` is the host's: it fills it with the folder it works in.

An output that wrote files says where in `path` or `paths`, so a host can tell what changed.

### Ask the app to show what it made

An ``AgentAnswer`` can say what it would like the person to do with the files it wrote, in words any app reads:
``AgentInteraction``s. `preview` asks an app to show them, the first in front. An app performs the interactions
it has a compatible way to perform and ignores the rest, so the answer never names an app's UI, and an app with
none still has the files in `paths`:

```swift
struct MarkResult: AgentAnswer {
    var paths: [String]
    var interactions: [AgentInteraction]
}

MarkResult(paths: [marked, digest], interactions: [.preview([marked, digest], title: "Watermarked")])
```

The runner holds each interaction to the answer: its files must be among `paths` and on disk, and its `kind` one
lowercase word; a kind no app performs yet still passes, because an app ignores what it does not know.

### Sign in, and ask for a secret

A package that drives a CLI which must be signed in asks the app for what the person has to do, in the same
words. `signin` names a page to open and the one-time code to enter there: a device or web flow the CLI started and
waits on. `secret` names a secret the package declares, by name, with what it is for and where to make one: the
person enters the value into the app, never the answer.

```swift
public static let token = AgentSecret(name: "EXAMPLE_TOKEN", why: "signs the example CLI in", url: "https://example.com/settings/tokens")
public static let secrets = [token]

// in the run
if let token = context.host.secret(Self.token.name) {
    // hand it to the CLI on its stdin, or in the child's environment: never as an argument
} else {
    answer.interactions = [.secret(Self.token)]
}
answer.interactions = [.signin(url: "https://example.com/device", code: "WDJB-MJHT", title: "Sign in to Example")]
```

- The app hands a call only the secrets its package declares, out of band: never in the input, and the answer has
  no field for a value. A `secret` interaction that carries any key but its own is refused as kind `answer`.
- Whatever the run says back (its answer, its notes, its asks of the model, its calls of other agents, the sentence
  it fails with) has every value withheld, said as `[secret EXAMPLE_TOKEN]`.
- A sign-in's `url` is an http or https address, and its code is short-lived: what the sign-in grants stays with
  the CLI.

### What the host offers

A call is JSON, and a run gets more than its JSON: an app passes an ``AgentHost`` with the call, and the run
reads it as `context.host`.

- `directory`: the folder the app works in (the same folder an `Input`'s `directory` field is filled with).
- `ask`: what the person asked, in their words. It is not a field of the input: a model writes the call, it
  never writes the person's request, so the ask rides the host and never lands in a tool call's JSON.
- `phase`: the phase of the app's work the call is made in, an ``AgentPhase``: `sourcing`, `strategizing`, `craft`
  or `test`. Like the ask it rides the host: the app knows where its work stands, and a model does not write it.
  Nil from an app that has no phases.
- `attachments`: the files the person attached, absolute paths, handed only to a package that declares their
  type in `takes` (`["public.image"]`). A call whose input names no file reads the one it means from here; like
  the ask, the files ride the host and never a tool call's JSON.
- `support`: a folder of the package's own that the app keeps across calls, installs and rebuilds, offered when
  the package says what it keeps (`keeps`). Keep files there and nowhere else under `~`: where it is, is the app's.
- `note(_:)`: a line of progress the app shows where it shows its agents' work.
- `model`: the model the app has loaded, as an ``AgentHostModel``: a JSON object that fits a schema, or text.
- `agents`: the other agents the app calls for the run, as ``AgentHostAgents``: only the ones the package declares
  in `needs` (``AgentNeed``), and only those the app can serve. The app runs each as a call of its own, with its
  own folder; what it refuses comes back as ``AgentHostError/agent(word:refusal:message:)``, the host's refusal to
  the caller.
- `secrets` and `secret(_:)`: the secrets the app holds for the package, by name, among those it declares in
  `secrets` (``AgentSecret``), and one's value. Like the ask they ride the host, never a tool call's JSON.

```swift
public static let needs = [AgentNeed(word: "veil", why: "seals each rendered page")]

// in the run
let sealed = try await context.host.agents(for: Self.word, needing: "veil")
    .call("veil", input: VeilCall(action: "seal", path: page), as: VeilAnswer.self)
```

A package says where it belongs in an app's work, and what it requires of the machine:

```swift
public static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]   // where the app's model may call it on its own choice
public static let requires: [AgentRequirement] = [.internet]                         // offered only while this holds

// in the run: do what matters in that moment
switch context.host.phase {
case .sourcing: break       // what an answer or a plan will stand on
case .strategizing: break   // what a plan's steps must say
case .craft: break          // the step at hand
case .test: break           // what was made, read back
case .writing: break        // the attachment, brought into a manuscript as what it can hold
case nil: break             // a call made with JSON alone: as the input asks
}
```

- The list is the package's own statement of where it is available. An app shows it to its model, offers the
  package in those phases only, and hands every call its phase. A package that lists none is available in `craft`
  and `test`.
- A call made in `sourcing` or `strategizing` must change nothing: no file in the app's folder, nothing outside
  the machine. An answer from such a call that names a path in the app's folder is refused as kind `answer`.
- A field a call fills wins over what the phase would choose.

```swift
public static let takes = ["public.image"]                                      // the person's pictures reach the run
public static let keeps: String? = "the signatures of the images you watermark"  // the app places a folder for it

// in the run
let picture = input.path ?? context.host.attachments.first
let records = context.host.support.map { URL(fileURLWithPath: $0).appendingPathComponent("signatures") }
```

```swift
public func run(_ input: Input, context: Context) -> AsyncThrowingStream<PlateFrame, Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                context.host.note("drafting the plate")
                let model = try context.host.model(for: Self.word)      // AgentHostError.noModel when there is none
                let spec = try await model.object(PlateSpec.self, system: rules, user: context.host.ask ?? input.brief ?? "",
                                                  maxTokens: 3_500, seconds: 300)
                …
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}
```

``AgentHost/none`` offers nothing, and is what a call made with JSON alone gets, so a package that can work
without the model should; one that cannot fails its run with a sentence that names it. A child a run spawns
inherits its host.

An app offers its model by conforming a type to ``AgentHostModel`` over whatever it generates with:

```swift
let answer = try await roster.package("plate")?.perform(json, host: AgentHost(
    directory: project.path, ask: request, model: AppModel(session), note: { line in agentMap.say(line) }))
```

### Say what each action does

A package that does more than one thing names each in its input's `action` field, a `CaseIterable` `String` enum,
and declares them as ``AgentAction``s: whether each looks (changes nothing) or acts, the fields it reads and
requires, the tables it knows, what it makes, the keys its answer gives always (`gives`) and sometimes (`mayGive`),
and the phases in which a call that names no action does it. A table it carries in its code is an
``AgentReference``: rows found by a key, each with the part of an answer it gives.

```swift
public static let themes = AgentReference(name: "themes", by: "name", from: [AgentReference.ask, "theme"],
                                          rows: SlateTheme.allCases.map { AgentReference.Row($0.rawValue, answers: "deck", $0.look) })
public static let references = [themes]
public static let actions: [AgentAction] = SlateAction.allCases.map { action in
    switch action {
    case .outline: return .looks("outline", gives: ["outline"], defaultIn: [.sourcing, .strategizing])
    case .deck: return .acts("deck", knows: ["themes"], gives: ["deck"], makes: ["deck"], defaultIn: [.craft])
    case .export: return .acts("export", reads: ["path"], required: ["path"], gives: ["pages"], makes: ["pdf"])
    }
}
```

- Build them from the enum the run switches on and the tables it already reads, never as a copy beside them.
- The answer says `action`, the one the call did. A package of one action and no `action` field need not: the
  runner fills it.
- The runner, and the app that runs it, hold each answer to its action (``AgentAnswerCheck/actionProblems(in:word:actions:output:named:phase:phases:directory:)``):
  its own keys exactly what the action gives or may give, each typed as the Output's decoding reads it. A break is
  refused as kind `answer`. A call that names an action and leaves out a field it requires is refused as kind
  `input`, before anything runs.
- No call is refused for its phase: a package that will not act in a quiet phase refuses the call itself.
- An app shows the declaration in the package's own words: ``AgentActionStatement/line(_:)`` beside the tool, and
  ``AgentActionStatement/said(_:named:)`` where the package is used.
- A type in the Output that cannot be made from nothing (a colour that must parse) stops the schema's walk; conform
  it to ``GraniteSchemaPlaceholder`` so the keys after it are typed too. ``GraniteSchema/stops(of:)`` names where a
  walk ended.

### Say how to use it

`summary` says what the agent does in a sentence. `guide` says how to use it well: what to ask it for, what to
give it, what it answers best, what it is not for. An app puts it in its prompt when a person asks for the
agent by name, so the model calling it reads the package's own advice:

```swift
public static let guide = """
    Ask plate for one picture of one idea: a flow, the services, who calls whom. Name the folders it is drawn \
    from in `sources`, and say in `brief` what the lanes are and what one path walks, end to end.
    """
```

A package that says nothing has no guide (`""`).

### Test it

The record works in the test binary too, so a test can find the package the way an app will:

```swift
func testTheRecordIsFound() throws {
    XCTAssertNotNil(GraniteRoster.discovered().package("marble"))
}

func testEachActionIsDeclaredAsItsRunDoesIt() {
    XCTAssertEqual(AgentActionCheck.problems(of: SlateAgent.self), [])   // a package that declares actions
}

func testACallFilters() async throws {
    let marble = AnyAgentPackage(MarbleAgent.self)
    let answer = try await marble.perform(Data(#"{"path": "/tmp/photo.png"}"#.utf8))
    let result = try JSONDecoder().decode(MarbleResult.self, from: answer)
    …
}
```

### Run it from an app

Add the package to a target the app links, and import it nowhere. Then:

```swift
let roster = GraniteRoster.discovered()                       // once; the app keeps it
for package in roster.packages {
    tools.append(ToolFor(package.word, schema: package.schema.jsonSchema(notes: package.fields)))
}
let answer = try await roster.package("marble")?.perform(json)   // the run, on its own center
```

``AnyAgentPackage/perform(_:host:)`` decodes the input, hosts the run on the package's center with what the
app offers, waits for it, and encodes what `output(from:)` read. Cancelling the task awaiting it cancels the run.

### Ship a worker instead

A package can also ship a worker an app spawns beside its own agent: a model given a task, a set of the
app's tools by name, a budget and words of its own. A ``GraniteWorkerSpec`` says those without the app's
types, and its record is ``GraniteRoster/record(worker:)``:

```swift
public enum Scout: GraniteWorkerSpec {
    public static let word = "scout"
    public static let summary = "maps a folder it is pointed at and says what each file is for."
}

@used @section("__DATA_CONST,__granite")
let scoutRecord: GraniteRoster.Record = { GraniteRoster.record(worker: Scout.self) }
```

The app makes it one of its worker kinds; what a worker is, past these words, is the app's.

### Checklist

- The package depends on `GraniteAgents` and declares one ``GraniteAgentPackage``, or a
  ``GraniteWorkerSpec``.
- `Input` is `Codable`; optional fields are optional; enums list their cases.
- Compute is made in `compute()`, on the first call; the run touches no state.
- What the app offers is read through `context.host`; a run that needs the model asks `model(for:)`.
- What it reads of the person's files is declared in `takes`; what it keeps between calls in `keeps`, and kept
  under `context.host.support` only.
- What the person should do is an ``AgentInteraction`` in its answer (`preview`, `signin`, `secret`), never an
  app's UI by name.
- A token it needs is declared in `secrets`, read through `context.host.secret(_:)`, handed to its CLI on stdin or
  in a child's environment, and never said back.
- What each action does is declared in `actions` (and the tables they know in `references`), built from the enum
  the run switches on; its answer says `action`, and its test asserts ``AgentActionCheck/problems(of:)`` is empty.
- `guide` says how to use it well, when there is more to say than `summary`.
- The record is two lines, and a test finds it with ``GraniteRoster/discovered()``.
- The app links the package from a target, imports it nowhere, and runs it by its word.
