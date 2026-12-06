import Foundation

extension AgentWire {
    /// One agent, described: everything a host needs to offer it and call it without the type that declares it.
    /// What `--describe` prints and what an installation keeps.
    public struct Entry: Codable, Sendable, Equatable {
        public enum Kind: String, Codable, Sendable { case package, worker }

        public var kind: Kind
        public var word: String
        public var summary: String
        public var module: String
        public var type: String
        // A package agent's.
        public var schema: GraniteSchema?
        public var fields: [String: String]?
        public var lanes: Int?
        public var guide: String?
        public var makes: [AgentMake]?
        /// What it reads of the person's files, as UTType identifiers; left out when it reads none.
        public var takes: [String]?
        /// What it keeps between calls, in its own sentence; left out when it keeps nothing.
        public var keeps: String?
        /// The agents it calls, each by its word; left out when it needs none.
        public var needs: [AgentNeed]?
        /// The phases of a host's work in which its model may call it on its own choice; left out when it lists none,
        /// which is craft and test. An empty list: only on a person's word.
        public var phases: [AgentPhase]?
        /// What must be true of the machine for a call to work; left out when it requires nothing.
        public var requires: [AgentRequirement]?
        /// The secrets it may ask its host for, by name; left out when it asks for none.
        public var secrets: [AgentSecret]?
        /// What a call may ask it to do; left out when it declares none.
        public var actions: [AgentAction]?
        /// The tables its actions know; left out when it declares none.
        public var references: [AgentReference]?
        /// The keys its actions give, as its Output's decoding reads them; left out when it declares no actions.
        public var output: GraniteSchema?
        // A worker spec's.
        public var toolNames: [String]?
        public var budget: WorkerBudget?
        public var shell: Bool?
        public var reportRule: String?

        public init(kind: Kind, word: String, summary: String, module: String, type: String, schema: GraniteSchema? = nil,
                    fields: [String: String]? = nil, lanes: Int? = nil, guide: String? = nil, makes: [AgentMake]? = nil,
                    takes: [String]? = nil, keeps: String? = nil, needs: [AgentNeed]? = nil,
                    phases: [AgentPhase]? = nil, requires: [AgentRequirement]? = nil, secrets: [AgentSecret]? = nil,
                    actions: [AgentAction]? = nil, references: [AgentReference]? = nil, output: GraniteSchema? = nil,
                    toolNames: [String]? = nil, budget: WorkerBudget? = nil, shell: Bool? = nil, reportRule: String? = nil) {
            self.kind = kind; self.word = word; self.summary = summary; self.module = module; self.type = type
            self.schema = schema; self.fields = fields; self.lanes = lanes; self.guide = guide; self.makes = makes
            self.takes = takes; self.keeps = keeps; self.needs = needs; self.phases = phases; self.requires = requires
            self.secrets = secrets; self.actions = actions; self.references = references; self.output = output
            self.toolNames = toolNames; self.budget = budget; self.shell = shell; self.reportRule = reportRule
        }

        /// What a roster entry says of itself.
        public init(_ entry: GraniteRosterEntry) {
            switch entry {
            case .package(let package):
                self.init(kind: .package, word: package.word, summary: package.summary, module: package.module, type: package.type,
                          schema: package.schema, fields: package.fields, lanes: package.lanes, guide: package.guide.isEmpty ? nil : package.guide,
                          makes: package.makes.isEmpty ? nil : package.makes, takes: package.takes.isEmpty ? nil : package.takes,
                          keeps: package.keeps, needs: package.needs.isEmpty ? nil : package.needs,
                          phases: package.phases == AgentPhase.unlisted ? nil : package.phases,
                          requires: package.requires.isEmpty ? nil : package.requires,
                          secrets: package.secrets.isEmpty ? nil : package.secrets,
                          actions: package.actions.isEmpty ? nil : package.actions,
                          references: package.references.isEmpty ? nil : package.references,
                          output: package.actions.isEmpty ? nil : package.output)
            case .worker(let worker):
                self.init(kind: .worker, word: worker.word, summary: worker.summary, module: worker.module, type: worker.type,
                          toolNames: worker.toolNames, budget: worker.budget, shell: worker.shell, reportRule: worker.reportRule)
            }
        }

        /// The entry a roster keeps, its package's calls made by `perform`.
        public func rosterEntry(perform: @escaping @Sendable (Data, AgentHost) async throws -> Data) -> GraniteRosterEntry {
            switch kind {
            case .package:
                return .package(AnyAgentPackage(word: word, summary: summary, module: module, type: type, schema: schema ?? .object([]),
                                                fields: fields ?? [:], lanes: lanes, guide: guide ?? "", makes: makes ?? [],
                                                takes: takes ?? [], keeps: keeps, needs: needs ?? [],
                                                phases: phases ?? AgentPhase.unlisted, requires: requires ?? [], secrets: secrets ?? [],
                                                actions: actions ?? [], references: references ?? [], output: output ?? .object([]),
                                                perform: perform))
            case .worker:
                return .worker(AnyWorkerSpec(word: word, summary: summary, module: module, type: type, toolNames: toolNames ?? [],
                                             budget: budget ?? .reading, shell: shell ?? false, reportRule: reportRule))
            }
        }

        /// Every field an entry may say, in the order the standard lists them.
        public static let fieldNames = ["kind", "word", "summary", "module", "type", "schema", "fields", "lanes", "guide", "makes",
                                        "takes", "keeps", "needs", "phases", "requires", "secrets", "actions", "references", "output",
                                        "toolNames", "budget", "shell", "reportRule"]
    }
}
