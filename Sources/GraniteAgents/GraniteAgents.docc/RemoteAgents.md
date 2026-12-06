# Run a package out of process

Run a package agent in a process of its own, for one call, and release it: installed from source, offered from a
shelf, and called over the `granite-agent/1` wire.

## Overview

An app that links a package runs its agents in its own process. An app can also run an agent it never linked:
the package is built into a *runner*, an executable whose `main` is ``AgentServer``, and each call starts the
runner, makes the one call over its stdin and stdout, and lets it exit. What the call made, a GPU device or a web
page, goes with the process. The messages are set out in the standard, `Schema/GraniteAgent.md`, beside JSON
Schema for each.

```
host                                   runner (one process, one call)
 │  spawn ─────────────────────────────▶ AgentServer.main()
 │  ◀───────────── {"hello": {"wire": "granite-agent/1"}}
 │  {"perform": {"word": "plate", …}} ─▶ the package's run, its host offered across the wire
 │  ◀───────────────────── {"note": …}   context.host.note
 │  ◀──────────────────── {"model": …}   context.host.model, answered by the host's model
 │  {"answer": …} ────────────────────▶
 │  ◀──────────────────── {"agent": …}   context.host.agents: a needed agent, run by the host as its own call
 │  {"called": …} ────────────────────▶
 │  ◀─────────────────── {"output": …}
 │  reaps it: "released · peak 412 MB · 1.8 s CPU in 2.4 s"
```

### Install a package from source

``AgentInstaller`` makes a runner of any package that carries a record, with no change to the package. It
fetches it, reads its manifest, writes a package of one executable that links it, builds it, asks the runner what
it carries, and installs it on a shelf with its record, `installation.json`:

```swift
let installer = AgentInstaller(folder: agents)
let installed = try await installer.install(AgentSource("https://github.com/riteshpakala/PlateAgent.git")) { step in
    print(step.stage)
}
installed.words   // ["plate"]
```

``AgentSource`` reads `url`, `url@revision`, or a folder. Installing a package again replaces it, and
`update(_:)` installs it from its source at its newest. A package whose word another installation carries is
refused, unless the host tells its agents apart by more than their word and builds its installer with
`sharesWords: true`: then both stay on the shelf, and ``AgentInstaller/clash(_:besides:)`` is always nil.

`rebuild(_:)` builds an installation again as it was built: a repository at the commit it recorded, a folder as it
is, a store's listing at what it pins now. The runner is written with nothing resolved, so the package's code stays
and its dependencies take what their requirements resolve to now; ``AgentInstallation/dependencies`` says what that
was, each remote package by identity at its commit:

```swift
let before = installer.shelf.installation("plate")?.dependencies
let rebuilt = try await installer.rebuild("plate")
rebuilt.dependencies   // ["granite": "1c2d3e4…", …]: beside `before`, what moved
```

### Install what a store delivers

A store's listing is ``AgentSource/delivered(id:)``: the installation keeps only the listing, and every install and
update asks the host's ``AgentDeliverer`` for an ``AgentDelivery``, an archive at an address that works for a few
minutes. The installer downloads it, checks its SHA-256 when the store gives one, undoes the transforms it names with
its ``AgentPayloadDecoder``s (telling the store which it has, so plain source names none), unpacks it inside the
install's work folder under the store's ``AgentDelivery/directory``, and builds it as from a folder. The source goes
with the work folder:

```swift
let installer = AgentInstaller(folder: agents, deliverer: store)
try await installer.install(.delivered(id: listing.id))
```

### Finish a build

An installer's ``AgentBuildFinishing``s run on each build, in order, before its executable is hashed and shelved, under
the stage `finishing <name>`. Each is handed the ``AgentBuild``: the staged executable, the runner the installer wrote
and its products, the package's folder, and a line to say. What a finisher puts beside the executable lands on the
shelf with it; only the executable is hashed, and a finisher that throws leaves the installation as it was:

```swift
struct BesideTheAgent: AgentBuildFinishing {
    let library: URL   // a file the app ships, which the agent loads from beside its executable
    func finish(_ build: AgentBuild) async throws {
        build.say("placing \(library.lastPathComponent)")
        try FileManager.default.copyItem(at: library, to: build.staged.appendingPathComponent(library.lastPathComponent))
    }
}

let installer = AgentInstaller(folder: agents, finishers: [BesideTheAgent(library: shaders)])
```

### Offer a shelf's agents

``AgentShelf`` reads the records and offers each agent as a roster entry, without running a runner. A call
checks the executable's digest against the record first, and refuses one that changed:

```swift
let shelf = AgentShelf(folder: agents)
let roster = GraniteRoster(GraniteRoster.discovered().entries + shelf.entries())
let answer = try await roster.package("plate")?.perform(input, host: AgentHost(directory: project, model: model, note: show))
```

A host reads the shelf again when ``AgentShelf/stamp`` changes. Each call is an ``AgentProcess``, at most the
agent's `lanes` at once. The host hears what the process took as its last note (``AgentProcessCost``), and
failures arrive as ``AgentRemoteError``.

### Write a runner by hand

A runner is one file in an executable that links the packages:

```swift
import GraniteAgents

@main
enum Agent {
    static func main() async { await AgentServer.main() }
}
```

`agent --describe` prints what it carries, one `entries` line, and makes nothing. Anything can drive a runner:

```
echo '{"perform":{"word":"parrot","input":{"text":"hi"},"model":false}}' | agent
```

### Checklist

- The package has its record, and nothing it prints is meant for a host: notes go through `context.host.note`.
- A host fills `directory`, offers its model when it has one, and ends a process that does not answer.
- A host hands a call only the attachments its agent `takes`, and places a support folder for an agent that
  `keeps` something; both cross the wire in `perform`, and only when offered.
- A host offers a call the agents its package `needs` that it can serve (`perform.agents`), runs each as a call of
  its own, and answers `called` by id; it refuses a word it did not offer, and a cycle, before waiting on a lane.
- A host offers an agent to its model only in the `phases` the agent lists and while what it `requires` holds, and
  sends every call the phase it is made in (`perform.phase`), left out by a host that has no phases.
- A host sends a call the secrets it holds for the agent, only those the agent declares in `secrets`, in
  `perform.secrets` on the runner's stdin, never its arguments or environment; neither side logs a value, and a
  trace says them by name alone.
- A host that learns its environment late (a login shell's PATH) hands `AgentShelf.entries` a provider, asked at
  every process start.
- A host holds a described agent's answer to its declared `actions` at the same door the runner does
  (``AnyAgentPackage/perform(_:host:)``), so a runner in any language is held; an installer refuses an entry whose
  actions break their declaration (``AgentActionCheck``) before it reaches a shelf.
- A host checks the digest before every launch, and installs again rather than running a changed executable.
- A host rebuilds to take what an agent's dependencies resolve to now, and says what moved from `dependencies`.

## Topics

### The wire

- ``AgentWire``
- ``AgentJSON``
- ``AgentChannel``
- ``PipeChannel``
- ``AgentSchemaJSON``

### The runner

- ``AgentServer``

### The host

- ``AgentProcess``
- ``AgentHostAgents``
- ``AgentHostSecrets``
- ``AgentProcessCost``
- ``AgentRemoteError``
- ``RemoteAgent``

### Installing

- ``AgentInstaller``
- ``AgentSource``
- ``AgentInstallation``
- ``AgentInstallError``
- ``AgentShelf``
- ``AgentBuildFinishing``
- ``AgentBuild``
