//  WHAT: An agent package made a runner on this machine: fetched, read, wrapped in a package of one executable
//        whose `main` is `AgentServer.main()`, built, asked what it carries, and installed on a shelf with its
//        record. Nothing of the package is imported; its records are found in the runner as an app finds them.
//
//            fetch → read the manifest → write the runner → build (release) → `agent --describe` → finish → install
//
//        A store's listing (`.delivered`) is fetched through the host's `AgentDeliverer` (AgentDelivery.swift): an
//        archive downloaded, its transforms undone, unpacked inside the work folder, and gone with it after the build.
//        Three ways in, one install: `install` (a source as said), `update` (the recorded source at its newest) and
//        `rebuild` (the recorded source at the commit it was built from).
//
//  PIN:  THE RUNNER IS GENERATED, THE PACKAGE IS UNTOUCHED. Any package with a record installs as it is: the runner
//        depends on every library it makes and on GraniteAgents at the package's own Granite requirement.
//  PIN:  ONE WORD, ONE INSTALLATION, UNLESS THE HOST SAYS (2026-12-06). A package that carries a word another
//        installation carries is refused; installing the same package again replaces it whole. A host that tells
//        its agents apart by more than their word (an id of its own) builds its installer with `sharesWords`, and
//        both stay on the shelf.
//  PIN:  A REBUILD KEEPS THE COMMIT, NOT THE DEPENDENCIES. A repository is checked out at the commit the installation
//        recorded (a folder is built as it is, a store's listing at what it pins now), and the runner, written in a
//        fresh work folder with nothing resolved, resolves its dependencies afresh; the new record's `dependencies`
//        says what they resolved to, so a host can say what moved.

#if os(macOS)
import Foundation

public struct AgentInstaller: Sendable {
    /// A step of an install, with the line the tool just said.
    public struct Progress: Sendable, Equatable {
        public var stage: String
        public var line: String?
        public init(stage: String, line: String? = nil) { self.stage = stage; self.line = line }
    }

    public let shelf: AgentShelf
    /// Asks a store for a `.delivered` source's code; without one, such a source can't be installed.
    public let deliverer: (any AgentDeliverer)?
    /// What undoes the transforms a delivery may name; the store is told these and uses no others.
    public let decoders: [any AgentPayloadDecoder]
    /// What runs on each build, in order, before its executable is hashed and shelved (``AgentBuild``).
    public let finishers: [any AgentBuildFinishing]
    /// Whether a package may carry a word another installation carries: a host that tells its agents apart by more
    /// than their word lets both stay. Off, such a package is refused (``AgentInstallError/clash(word:installed:)``).
    public let sharesWords: Bool
    let session: URLSession

    public init(folder: URL, deliverer: (any AgentDeliverer)? = nil, decoders: [any AgentPayloadDecoder] = [],
                finishers: [any AgentBuildFinishing] = [], sharesWords: Bool = false, session: URLSession = .shared) {
        shelf = AgentShelf(folder: folder)
        self.deliverer = deliverer
        self.decoders = decoders
        self.finishers = finishers
        self.sharesWords = sharesWords
        self.session = session
    }

    /// Installs the package at `source`, replacing an installation of the same name.
    @discardableResult
    public func install(_ source: AgentSource, progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> AgentInstallation {
        try await install(source, checkout: nil, done: "installed", progress: progress)
    }

    /// The one install. `checkout`, when given, is what a repository is checked out at in place of the revision its
    /// source asks for; the record keeps `source` as it is either way.
    private func install(_ source: AgentSource, checkout: String?, done: String,
                         progress: @escaping @Sendable (Progress) -> Void) async throws -> AgentInstallation {
        let manager = FileManager.default
        let work = shelf.folder.appendingPathComponent(".builds", isDirectory: true).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: work, withIntermediateDirectories: true)
        // The work folder goes whatever happens; a failed build's log is kept beside it.
        defer { try? manager.removeItem(at: work) }

        // 1. Fetch.
        let package: URL
        var revision: String?
        switch source {
        case .git(let url, let wanted):
            progress(.init(stage: "fetching \(url)"))
            let name = URL(string: url)?.deletingPathExtension().lastPathComponent ?? url.split(separator: "/").last.map(String.init) ?? "package"
            package = work.appendingPathComponent(name.replacingOccurrences(of: ".git", with: ""), isDirectory: true)
            let clone = try await AgentCommand.run(["git", "clone", "--quiet", url, package.path], in: work)
            guard clone.status == 0 else { throw AgentInstallError.fetch(source: url, reason: Self.tail(clone.output)) }
            if let wanted = checkout ?? wanted {
                let checked = try await AgentCommand.run(["git", "checkout", "--quiet", wanted], in: package)
                guard checked.status == 0 else { throw AgentInstallError.fetch(source: "\(url)@\(wanted)", reason: Self.tail(checked.output)) }
            }
            revision = try await Self.head(of: package)
        case .path(let path):
            package = URL(fileURLWithPath: path, isDirectory: true)
            guard manager.fileExists(atPath: package.appendingPathComponent("Package.swift").path) else {
                throw AgentInstallError.notAPackage(source: path, reason: "it has no Package.swift")
            }
            revision = try? await Self.head(of: package)
        case .delivered(let id):
            let fetched = try await AgentDelivered.fetch(id, deliverer: deliverer, decoders: decoders, session: session, work: work, progress: progress)
            package = fetched.package
            revision = fetched.revision
        }

        // 2. Read the manifest.
        progress(.init(stage: "reading the package"))
        let dump = try await AgentCommand.run(["swift", "package", "dump-package", "--package-path", package.path], in: work)
        guard dump.status == 0, let manifest = Self.json(in: dump.output) else {
            if dump.status == 127 { throw AgentInstallError.toolchain("`swift` was not found") }
            throw AgentInstallError.notAPackage(source: source.description, reason: Self.tail(dump.output))
        }
        let read = try PackageManifest(manifest, source: source.description)

        // 3. Write the runner.
        let runner = work.appendingPathComponent("runner", isDirectory: true)
        try manager.createDirectory(at: runner.appendingPathComponent("Sources/agent"), withIntermediateDirectories: true)
        try read.runnerManifest(packagePath: package.path, packageIdentity: package.lastPathComponent)
            .write(to: runner.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        try Self.runnerMain.write(to: runner.appendingPathComponent("Sources/agent/Agent.swift"), atomically: true, encoding: .utf8)

        // 4. Build.
        progress(.init(stage: "building \(read.name)"))
        let build = try await AgentCommand.run(["swift", "build", "-c", "release", "--product", "agent", "--package-path", runner.path], in: runner) { line in
            progress(.init(stage: "building \(read.name)", line: line))
        }
        guard build.status == 0 else {
            let log = shelf.folder.appendingPathComponent(".builds/\(read.name).log")
            try? build.output.write(to: log, atomically: true, encoding: .utf8)
            throw AgentInstallError.build(name: read.name, log: Self.tail(build.output, lines: 12), path: log.path)
        }
        let bin = try await AgentCommand.run(["swift", "build", "-c", "release", "--show-bin-path", "--package-path", runner.path], in: runner)
        let products = URL(fileURLWithPath: bin.output.split(separator: "\n").last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? "",
                           isDirectory: true)
        let built = products.appendingPathComponent("agent")

        // 5. Describe and check.
        progress(.init(stage: "asking \(read.name) what it carries"))
        let entries = try await AgentProcess(executable: built).describe()
        guard !entries.isEmpty else { throw AgentInstallError.noAgent(name: read.name) }
        if let clash = clash(entries.map(\.word), besides: read.name) {
            throw AgentInstallError.clash(word: clash.word, installed: clash.installed.source.description)
        }
        try Self.declared(entries)

        // 6. Stage, finish and install, whole or not at all: whatever fails, the staged folder goes with it, and a
        //    finisher runs before the installation it replaces is touched.
        let staged = shelf.folder.appendingPathComponent(".\(read.name).new", isDirectory: true)
        try? manager.removeItem(at: staged)
        try manager.createDirectory(at: staged, withIntermediateDirectories: true)
        let installation: AgentInstallation
        do {
            try manager.copyItem(at: built, to: staged.appendingPathComponent("agent"))
            for bundle in (try? manager.contentsOfDirectory(at: products, includingPropertiesForKeys: nil)) ?? [] where bundle.pathExtension == "bundle" {
                try manager.copyItem(at: bundle, to: staged.appendingPathComponent(bundle.lastPathComponent))
            }
            let executable = staged.appendingPathComponent("agent")
            if !finishers.isEmpty {
                let stage = "finishing \(read.name)"
                progress(.init(stage: stage))
                let build = AgentBuild(name: read.name, executable: executable, runner: runner, products: products, package: package,
                                       say: { line in progress(.init(stage: stage, line: line)) })
                for finisher in finishers { try await finisher.finish(build) }
            }
            progress(.init(stage: "installing \(read.name)"))
            let attributes = try manager.attributesOfItem(atPath: executable.path)
            let dependencies = Self.dependencies(runner)
            installation = AgentInstallation(
                name: read.name, source: source, revision: revision, granite: dependencies?["granite"], dependencies: dependencies,
                sha256: try AgentShelf.sha256(of: executable),
                size: (attributes[.size] as? NSNumber)?.int64Value ?? 0, modified: (attributes[.modificationDate] as? Date)?.timeIntervalSince1970,
                builtAt: ISO8601DateFormatter().string(from: Date()), entries: entries)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(installation).write(to: staged.appendingPathComponent(AgentInstallation.file))
            let destination = shelf.folder.appendingPathComponent(read.name, isDirectory: true)
            try? manager.removeItem(at: destination)
            try manager.moveItem(at: staged, to: destination)
        } catch {
            try? manager.removeItem(at: staged)
            throw error
        }
        progress(.init(stage: "\(done) \(read.name): " + entries.map(\.word).joined(separator: ", ")))
        return installation
    }

    /// Installs the installation called `name` again, from its source at its newest.
    @discardableResult
    public func update(_ name: String, progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> AgentInstallation {
        guard let installed = shelf.installation(name) else { throw AgentInstallError.notInstalled(name) }
        return try await install(installed.source.newest, progress: progress)
    }

    /// Builds the installation called `name` again from what it recorded: a repository at the commit it was built
    /// from, a folder as it is, a store's listing at what it pins now. Its dependencies resolve afresh; the record it
    /// returns keeps the source as it was and says what they resolved to (``AgentInstallation/dependencies``).
    @discardableResult
    public func rebuild(_ name: String, progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> AgentInstallation {
        guard let installed = shelf.installation(name) else { throw AgentInstallError.notInstalled(name) }
        return try await install(installed.source, checkout: Self.pin(installed), done: "rebuilt", progress: progress)
    }

    /// Removes the installation called `name`, or carrying the agent `name`.
    @discardableResult
    public func remove(_ name: String) throws -> AgentInstallation {
        guard let installed = shelf.installation(name) else { throw AgentInstallError.notInstalled(name) }
        try FileManager.default.removeItem(at: shelf.folder(of: installed))
        return installed
    }

    // MARK: Pieces

    /// The first of `words` an installation other than `name` carries, with that installation: what an install of a
    /// package called `name` is refused for. Nil when none carries one, or when this installer lets words be shared
    /// (`sharesWords`).
    public func clash(_ words: [String], besides name: String) -> (word: String, installed: AgentInstallation)? {
        guard !sharesWords else { return nil }
        for other in shelf.installations() where other.name != name {
            if let word = words.first(where: other.words.contains) { return (word, other) }
        }
        return nil
    }

    /// Refuses the first entry whose actions break their declaration (`AgentActionCheck`), so none reaches a shelf.
    static func declared(_ entries: [AgentWire.Entry]) throws {
        for entry in entries {
            let problems = AgentActionCheck.problems(entry)
            if !problems.isEmpty { throw AgentInstallError.declaration(word: entry.word, problems: problems) }
        }
    }

    static let runnerMain = """
    // A runner, written by Granite's AgentInstaller: the package is linked and imported nowhere.
    import GraniteAgents

    @main
    enum Agent {
        static func main() async { await AgentServer.main() }
    }

    """

    private static func head(of folder: URL) async throws -> String? {
        let head = try await AgentCommand.run(["git", "rev-parse", "HEAD"], in: folder)
        return head.status == 0 ? head.output.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    /// What a rebuild checks out: a repository's recorded commit, else the revision its source asks for; nothing for a
    /// folder or a store's listing, which are taken as they are.
    static func pin(_ installed: AgentInstallation) -> String? {
        guard case .git(_, let wanted) = installed.source else { return nil }
        return installed.revision ?? wanted
    }

    /// What a built runner's dependencies resolved to: each pin of its `Package.resolved`, by identity, at its
    /// commit. A folder dependency is never pinned; nil when nothing was (no file, or no pins).
    public static func dependencies(_ runner: URL) -> [String: String]? {
        guard let data = try? Data(contentsOf: runner.appendingPathComponent("Package.resolved")),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pins = object["pins"] as? [[String: Any]] else { return nil }
        var resolved: [String: String] = [:]
        for pin in pins {
            guard let identity = pin["identity"] as? String, let revision = (pin["state"] as? [String: Any])?["revision"] as? String else { continue }
            resolved[identity] = revision
        }
        return resolved.isEmpty ? nil : resolved
    }

    /// The JSON object in a tool's output, past any line it printed before it.
    private static func json(in output: String) -> [String: Any]? {
        guard let start = output.firstIndex(of: "{"), let data = String(output[start...]).data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func tail(_ output: String, lines: Int = 4) -> String {
        output.split(separator: "\n").suffix(lines).joined(separator: "\n")
    }
}
#endif
