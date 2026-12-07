//  WHAT: The machine-readable half of the standard (`Schema/GraniteAgent.md`), as JSON Schema: an agent's entry,
//        every message of the wire, an installation's record, and a package call's answer (`granite-answer/1`). `Schema/granite-agent-*.schema.json` are these
//        documents, and a test fails when the committed files and the code drift apart.

import Foundation

public enum AgentSchemaJSON {
    static let base = "https://github.com/riteshpakala/Granite/blob/main/Schema/"
    nonisolated(unsafe) static let string: [String: Any] = ["type": "string"]
    nonisolated(unsafe) static let integer: [String: Any] = ["type": "integer"]

    static func described(_ value: [String: Any], _ description: String) -> [String: Any] {
        value.merging(["description": description]) { _, new in new }
    }

    /// An input's schema in its data form (`GraniteSchema`'s Codable form), recursive.
    nonisolated(unsafe) static let schemaForm: [String: Any] = [
        "description": "an agent's input schema as data: a word for a scalar or `any`, else exactly one of choice, array, object",
        "oneOf": [
            ["type": "string", "enum": ["string", "integer", "number", "boolean", "any"]],
            ["type": "object", "required": ["choice"], "properties": ["choice": ["type": "array", "items": string]]],
            ["type": "object", "required": ["array"], "properties": ["array": ["$ref": "#/$defs/schema"]]],
            ["type": "object", "required": ["object"], "properties": ["object": ["type": "array", "items": ["$ref": "#/$defs/field"]]]],
        ],
    ]

    nonisolated(unsafe) static let field: [String: Any] = [
        "type": "object",
        "required": ["name", "schema", "required"],
        "properties": ["name": string, "schema": ["$ref": "#/$defs/schema"], "required": ["type": "boolean"]],
    ]

    nonisolated(unsafe) static let entryObject: [String: Any] = [
        "type": "object",
        "required": ["kind", "word", "summary", "module", "type"],
        "properties": [
            "kind": ["type": "string", "enum": ["package", "worker"]],
            "word": described(["type": "string", "pattern": "^[a-z][a-z0-9-]*$"], "how a host calls it and a model names it: lowercase, one word"),
            "summary": described(string, "what it does, in one sentence"),
            "module": described(string, "the module that declares it"),
            "type": described(string, "its type, as Module.Type"),
            "schema": ["$ref": "#/$defs/schema"],
            "fields": described(["type": "object", "additionalProperties": string], "a note beside each input field"),
            "lanes": described(["type": "integer", "minimum": 1], "how many calls run at once"),
            "guide": described(string, "how to use it well, in its own words"),
            "makes": described(["type": "array", "items": ["$ref": "#/$defs/make"]], "what it makes, each kind with where it lands"),
            "takes": described(["type": "array", "items": string],
                               "what it reads of the person's files, as UTType identifiers; a host hands it no other attachment"),
            "keeps": described(string, "what it keeps between calls, in a sentence a host may show; asks the host for a folder of its own"),
            "needs": described(["type": "array", "items": ["$ref": "#/$defs/need"]],
                               "the agents it calls to do its work, each by its word; a host offers the ones it can serve, and a run may call no other"),
            "phases": described(["type": "array", "uniqueItems": true, "items": ["$ref": "#/$defs/phase"]],
                                "the phases of a host's work in which its model may call it on its own choice; left out: craft and test; empty: only on a person's word"),
            "requires": described(["type": "array", "items": ["type": "string", "pattern": "^[a-z][a-z0-9-]*$"]],
                                  "what must be true of the machine for a call to work: internet; a host ignores a requirement it does not know"),
            "secrets": described(["type": "array", "items": ["$ref": "#/$defs/secret"]],
                                 "the secrets it may ask its host for, by name; a host keeps the values and hands a call only these, never in its input"),
            "actions": described(["type": "array", "items": ["$ref": "#/$defs/action"]], "what a call may ask it to do; left out when it declares none"),
            "references": described(["type": "array", "items": ["$ref": "#/$defs/reference"]], "the tables its actions know, as data"),
            "output": described(["$ref": "#/$defs/schema"], "the keys its actions give, as its Output's decoding reads them; left out with actions"),
            "toolNames": ["type": "array", "items": string],
            "budget": ["type": "string", "enum": WorkerBudget.allCases.map(\.rawValue)],
            "shell": ["type": "boolean"],
            "reportRule": string,
        ],
    ]

    nonisolated(unsafe) static let make: [String: Any] = [
        "type": "object", "required": ["kind", "what", "into"],
        "properties": [
            "kind": described(["type": "string", "pattern": "^[a-z][a-z0-9-]*$"], "the kind a call's made and expected items carry"),
            "what": described(string, "what it is, in the words a reading can match to a request"),
            "into": described(["type": "array", "items": string], "where it writes, relative to the host's folder; * is one path component"),
            "never": described(string, "what it never does"),
        ],
    ]

    nonisolated(unsafe) static let need: [String: Any] = [
        "type": "object", "required": ["word", "why"],
        "properties": [
            "word": described(["type": "string", "pattern": "^[a-z][a-z0-9-]*$"], "the word the needed agent is called by"),
            "why": described(string, "what it is needed for, in a sentence a host may show"),
            "source": described(string, "where it can be had when a host has no store to find it in: a git URL"),
        ],
    ]

    nonisolated(unsafe) static let secretName: [String: Any] = ["type": "string", "pattern": "^[A-Z][A-Z0-9_]*$"]
    nonisolated(unsafe) static let webPage: [String: Any] = ["type": "string", "pattern": "^https?://"]

    nonisolated(unsafe) static let secret: [String: Any] = [
        "type": "object", "required": ["name", "why"],
        "properties": [
            "name": described(secretName, "its name, as an environment variable is named: EXAMPLE_TOKEN"),
            "why": described(string, "what it is for, in a sentence a host may show"),
            "url": described(webPage, "where a person makes one"),
        ],
    ]

    nonisolated(unsafe) static let word: [String: Any] = ["type": "string", "pattern": "^[a-z][a-z0-9-]*$"]

    nonisolated(unsafe) static let effect: [String: Any] = described(
        ["type": "string", "enum": AgentEffect.allCases.map(\.rawValue)],
        "whether a call for an action changes anything: looks (nothing in the host's folder, nothing off the machine) or acts (may make and change things)")

    nonisolated(unsafe) static let action: [String: Any] = [
        "type": "object", "required": ["name", "effect"],
        "properties": [
            "name": described(word, "what a call names it by in its action field"),
            "effect": ["$ref": "#/$defs/effect"],
            "reads": described(["type": "array", "uniqueItems": true, "items": string], "the input fields it reads besides action; left out: every field"),
            "required": described(["type": "array", "uniqueItems": true, "items": string], "the fields a call that names it must give"),
            "knows": described(["type": "array", "uniqueItems": true, "items": word], "the references it knows, by name"),
            "gives": described(["type": "array", "uniqueItems": true, "items": string], "the package's own answer keys every answer of it carries, never null"),
            "mayGive": described(["type": "array", "uniqueItems": true, "items": string], "the package's own answer keys an answer of it may carry"),
            "makes": described(["type": "array", "uniqueItems": true, "items": word], "the kinds among the package's makes its answer may name; left out: nothing"),
            "defaultIn": described(["type": "array", "uniqueItems": true, "items": ["$ref": "#/$defs/phase"]],
                                   "the phases in which a call that names no action does it"),
        ],
        "allOf": [["if": ["properties": ["effect": ["const": AgentEffect.looks.rawValue]]],
                   "then": described(["properties": ["makes": ["maxItems": 0]]], "an action that looks makes nothing")]],
    ]

    nonisolated(unsafe) static let reference: [String: Any] = [
        "type": "object", "required": ["name", "by", "from", "rows"],
        "properties": [
            "name": described(word, "the table's name"),
            "by": described(word, "what a row is found by: name, address"),
            "from": described(["type": "array", "minItems": 1, "uniqueItems": true, "items": string],
                              "where a call's key is read: ask (the person's words) or input fields"),
            "rows": ["type": "array", "items": ["type": "object", "required": ["key", "answers"],
                     "properties": ["key": ["type": "string", "minLength": 1],
                                    "answers": described(["type": "object"], "the part of an answer a knowing action gives for this key, held to output")]]],
        ],
    ]

    nonisolated(unsafe) static let phase: [String: Any] = described(
        ["type": "string", "enum": AgentPhase.allCases.map(\.rawValue)],
        "a phase of a host's work: sourcing (gathering what an answer or a plan stands on) and strategizing (a plan is being written) change nothing; craft (the work), test (the work checked and put right) and writing (a writer bringing a file into a manuscript) may")

    nonisolated(unsafe) static let refusal: [String: Any] = [
        "type": "object", "required": ["kind", "reasons"],
        "properties": [
            "kind": ["type": "string", "enum": AgentRefusal.Kind.allCases.map(\.rawValue)],
            "reasons": described(["type": "array", "items": string], "one sentence each, its fix in it"),
        ],
    ]

    nonisolated(unsafe) static let answerObject: [String: Any] = [
        "type": "object", "required": ["format", "agent", "paths"],
        "description": "the reserved keys of a package call's answer; every other key is the package's own",
        "properties": [
            "format": ["const": AgentAnswerStandard.format],
            "agent": ["type": "object", "required": ["word"], "properties": ["word": string]],
            "path": described(["type": ["string", "null"]], "the first file it wrote"),
            "paths": described(["type": "array", "items": string], "every file it wrote or removed, absolute or relative to the host's folder"),
            "notes": described(["type": "array", "items": string], "what the model should know, one sentence each"),
            "made": ["type": "array", "items": [
                "type": "object", "required": ["kind", "name"],
                "properties": ["kind": string, "name": string, "path": string,
                               "state": ["type": "string", "enum": AgentMade.State.allCases.map(\.rawValue)]],
            ]],
            "expected": described(["type": "array", "items": ["type": "object", "required": ["kind", "name"],
                                                              "properties": ["kind": string, "name": string]]],
                                  "what the call asked for, as the package read it"),
            "problems": described(["type": "array", "items": ["type": "object", "required": ["kind", "text"],
                                                              "properties": ["kind": string, "text": string]]],
                                  "what the call could only do in part; not a refusal"),
            "payloads": described(["type": "array", "items": ["type": "object", "required": ["path", "schema"],
                                                              "properties": ["path": string, "schema": described(string, "the id the file's own schema key says")]]],
                                  "files among paths that follow a standard of their own"),
            "interactions": described(["type": "array", "items": ["$ref": "#/$defs/interaction"]],
                                      "what it asks a client to do with what it made; a client performs the interactions it has and ignores the rest"),
            "action": described(word, "the action the call did, one of its package's actions; filled by the runner for a package of one action whose input takes none"),
        ],
    ]

    nonisolated(unsafe) static let interaction: [String: Any] = [
        "type": "object", "required": ["kind"],
        "properties": [
            "kind": described(["type": "string", "pattern": "^[a-z][a-z0-9-]*$"],
                              "what is asked: preview (show these files, the first in front), signin (open url and enter code there), secret (let the person enter the secret name, which the host keeps); a client ignores a kind it does not know"),
            "paths": described(["type": "array", "minItems": 1, "items": string], "the files it is about, lead first, each one of the answer's paths"),
            "title": described(string, "a caption a client may show"),
            "url": described(webPage, "signin: the page to open; secret: where a person makes one"),
            "code": described(string, "signin: the one-time code to enter at url; short-lived, not a credential"),
            "name": described(secretName, "secret: its name, one of the agent's secrets"),
            "why": described(string, "secret: what it is for"),
            "keep": described(["type": "string", "pattern": "^[a-z][a-z0-9-]*$"],
                              "secret: how the host keeps it: stored (for the agent's later calls, until the person removes it; the default) or once (for its next call alone)"),
        ],
        "allOf": [
            ["if": ["properties": ["kind": ["const": AgentInteraction.previewKind]]], "then": ["required": ["paths"]]],
            ["if": ["properties": ["kind": ["const": AgentInteraction.signinKind]]], "then": ["required": ["url"]]],
            ["if": ["properties": ["kind": ["const": AgentInteraction.secretKind]]],
             "then": described(["required": ["name"], "propertyNames": ["enum": AgentInteraction.secretKeys]],
                               "a secret is named, never held: no key but these")],
        ],
    ]

    static var definitions: [String: Any] {
        ["schema": schemaForm, "field": field, "entry": entryObject, "make": make, "need": need, "phase": phase, "secret": secret,
         "refusal": refusal, "answer": answerObject, "interaction": interaction, "effect": effect, "action": action, "reference": reference]
    }

    /// One agent, described: what `--describe` prints and an installation keeps.
    public static var entry: [String: Any] {
        ["$schema": "https://json-schema.org/draft/2020-12/schema", "$id": base + "granite-agent-entry.schema.json",
         "title": "A Granite agent, described (granite-agent/1)", "$ref": "#/$defs/entry", "$defs": definitions]
    }

    /// Every message of `granite-agent/1`, one per line.
    public static var wire: [String: Any] {
        let ask: [String: Any] = [
            "type": "object", "required": ["id", "kind", "system", "user", "maxTokens", "seconds"],
            "properties": ["id": integer, "kind": ["type": "string", "enum": ["object", "text"]],
                           "schema": described(["type": "object"], "JSON Schema, for an object"), "system": string, "user": string,
                           "maxTokens": integer, "seconds": ["type": "number"]],
        ]
        let answer: [String: Any] = [
            "type": "object", "required": ["id"],
            "properties": ["id": integer, "object": [String: Any](), "text": string, "error": described(string, "why there is no answer")],
        ]
        let perform: [String: Any] = [
            "type": "object", "required": ["word", "input", "model"],
            "properties": ["word": string, "input": described([String: Any](), "the call's input, as its schema says"),
                           "directory": string, "ask": described(string, "what the person asked, in their words"),
                           "phase": described(["$ref": "#/$defs/phase"], "the phase of the host's work the call is made in; left out by a host that has no phases"),
                           "attachments": described(["type": "array", "items": string],
                                                    "the person's files the host hands the call, absolute paths, only of a type the agent takes"),
                           "support": described(string, "a folder of the agent's own, kept by the host across calls, installs and rebuilds"),
                           "model": described(["type": "boolean"], "whether the host offers its model"),
                           "agents": described(["type": "array", "items": string],
                                               "the agents the host will call for the run, by word: the package's needs it can serve"),
                           "secrets": described(["type": "object", "propertyNames": secretName, "additionalProperties": string],
                                                "the secrets the host holds for the agent, name to value: only ones it declares, sent only when there are some; never logged, never in an answer")],
        ]
        let call: [String: Any] = [
            "type": "object", "required": ["id", "word", "input"],
            "properties": ["id": integer, "word": described(string, "a word the package needs, among the perform's agents"),
                           "input": described([String: Any](), "the called agent's input, as its schema says")],
        ]
        let called: [String: Any] = [
            "type": "object", "required": ["id"],
            "properties": ["id": integer, "output": described(["type": "object"], "the called agent's output"),
                           "failed": described(string, "why there is no output"), "refused": ["$ref": "#/$defs/refusal"]],
        ]
        let hello: [String: Any] = [
            "type": "object", "required": ["wire"],
            "properties": ["wire": ["type": "string", "pattern": "^granite-agent/[0-9]+$"], "pid": integer,
                           "answer": described(string, "the answer standard its calls keep, granite-answer/1")],
        ]
        func message(_ key: String, _ value: [String: Any], _ description: String) -> [String: Any] {
            ["type": "object", "required": [key], "properties": [key: value], "description": description]
        }
        return [
            "$schema": "https://json-schema.org/draft/2020-12/schema", "$id": base + "granite-agent-wire.schema.json",
            "title": "A message of granite-agent/1: one JSON object on one line, one key naming it",
            "oneOf": [
                message("hello", hello, "agent → host, first: what it speaks and which process it is"),
                message("perform", perform, "host → agent: the one call the process answers"),
                message("note", string, "agent → host: a line of progress"),
                message("model", ask, "agent → host: an ask of the host's model"),
                message("answer", answer, "host → agent: the answer to an ask, by its id"),
                message("agent", call, "agent → host: a call of another agent the package needs, under an id"),
                message("called", called, "host → agent: the called agent's output, or why there is none, by the call's id"),
                message("output", described(["type": "object"], "a granite-answer/1 answer from a package whose Output keeps it, else its own JSON"),
                        "agent → host, last: the call's output"),
                ["type": "object", "required": ["failed"], "description": "agent → host, last: why the call failed, and when it was refused, how",
                 "properties": ["failed": described(string, "the sentence"), "refused": ["$ref": "#/$defs/refusal"]]],
                message("cancel", ["type": "object"], "host → agent: end the call"),
                message("entries", ["type": "array", "items": ["$ref": "#/$defs/entry"]], "agent → host, with --describe: what it carries"),
            ],
            "$defs": definitions,
        ]
    }

    /// An installed runner's record, `installation.json`.
    public static var installation: [String: Any] {
        [
            "$schema": "https://json-schema.org/draft/2020-12/schema", "$id": base + "granite-agent-installation.schema.json",
            "title": "An installed Granite agent runner (installation.json)",
            "type": "object",
            "required": ["format", "name", "source", "executable", "sha256", "size", "builtAt", "entries"],
            "properties": [
                "format": ["const": AgentInstallation.format],
                "name": described(string, "the package's name, and its folder's on the shelf"),
                "source": ["oneOf": [
                    ["type": "object", "required": ["url"], "properties": ["url": string, "revision": string]],
                    ["type": "object", "required": ["path"], "properties": ["path": string]],
                    described(["type": "object", "required": ["delivered"], "properties": ["delivered": string]],
                              "a store's listing: its code is fetched from the store on every install, update and rebuild"),
                ]],
                "revision": described(string, "the source's commit"),
                "granite": described(string, "the Granite revision the runner was built against"),
                "dependencies": described(["type": "object", "additionalProperties": string],
                                          "what the runner's dependencies resolved to: each remote package by identity, at its commit"),
                "executable": described(string, "relative to the installation's folder"),
                "sha256": ["type": "string", "pattern": "^[0-9a-f]{64}$"],
                "size": integer,
                "modified": described(["type": "number"], "the executable's modification time when installed, seconds since 1970"),
                "builtAt": ["type": "string", "format": "date-time"],
                "entries": ["type": "array", "items": ["$ref": "#/$defs/entry"]],
            ],
            "$defs": definitions,
        ]
    }

    /// A package call's answer, `granite-answer/1`: the keys a host reads.
    public static var answer: [String: Any] {
        ["$schema": "https://json-schema.org/draft/2020-12/schema", "$id": base + "granite-agent-answer.schema.json",
         "title": "A package call's answer (\(AgentAnswerStandard.format))", "$ref": "#/$defs/answer", "$defs": definitions]
    }

    /// A document as the committed file holds it: sorted, indented, one trailing newline.
    public static func data(_ document: [String: Any]) -> Data {
        var data = (try? JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]))
            ?? Data("{}".utf8)
        data.append(0x0A)
        return data
    }

    /// The committed files, by name.
    public static var files: [String: Data] {
        ["granite-agent-entry.schema.json": data(entry), "granite-agent-wire.schema.json": data(wire),
         "granite-agent-installation.schema.json": data(installation), "granite-agent-answer.schema.json": data(answer)]
    }
}
