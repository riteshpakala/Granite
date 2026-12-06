//  WHAT: What an answer asks a client to do, in words any client reads: a `kind` (`preview`: show these files to the
//        person, the first in front; `signin`: open a page and enter a one-time code there; `secret`: let the person
//        enter a secret the agent needs, by name), what it is about, and a caption. Part of `granite-answer/1`
//        (`AgentAnswer.interactions`).
//  PIN:  THE AGENT ASKS, THE CLIENT DECIDES. An answer never names a client's UI: a client performs each interaction
//        it has a compatible way to, and ignores the rest. The files are in `paths` either way, so a client that
//        has none loses nothing, and a kind it does not know is never a failure.
//  PIN:  A SECRET IS ASKED FOR BY NAME, NEVER HELD. A `secret` interaction names one of the package's `secrets`, says
//        what it is for and where to make one; it has no field for a value, and the runner's check refuses one that
//        carries any key but its own. The person enters the value into the host, never into the answer.
//  PIN:  A SIGN-IN CODE IS NOT A CREDENTIAL. A `signin` names the page a flow the agent started waits on and the
//        short-lived code the person enters there; what the flow grants stays with the agent's CLI.

import Foundation

/// One thing an answer asks a client to do.
///
/// ```swift
/// var interactions: [AgentInteraction] { [.preview(["veil/beach.marked.png", "veil/beach.digest.png"], title: "Watermarked")] }
/// var interactions: [AgentInteraction] { [.signin(url: "https://example.com/device", code: "WDJB-MJHT", title: "Sign in to Example")] }
/// var interactions: [AgentInteraction] { [.secret(Self.token)] }   // one of the package's `secrets`
/// ```
public struct AgentInteraction: Codable, Sendable, Equatable, Hashable {
    /// Show these files to the person, the first in front.
    public static let previewKind = "preview"
    /// Open `url` and enter `code` there: a sign-in the agent started and waits on.
    public static let signinKind = "signin"
    /// Let the person enter the secret `name`: the host keeps it (`keep`) and hands it to the agent's later calls.
    public static let secretKind = "secret"

    /// What is asked, as one lowercase word: an open vocabulary, of which the standard names `preview`, `signin` and
    /// `secret`.
    public var kind: String
    /// The files it is about, lead first: each one of the answer's `paths`, on disk. Empty for a kind about no file
    /// (`signin`, `secret`), and left out of the JSON then.
    public var paths: [String]
    /// A caption a client may show beside it.
    public var title: String?
    /// A web page: for `signin`, the one to open; for `secret`, where a person makes one.
    public var url: String?
    /// For `signin`: the one-time code to enter at `url`. Short-lived, and not a credential.
    public var code: String?
    /// For `secret`: its name, one of the package's `secrets` (`EXAMPLE_TOKEN`).
    public var name: String?
    /// For `secret`: what it is for, in a sentence a client may show.
    public var why: String?
    /// For `secret`: how the host keeps it; nil is `stored`.
    public var keep: AgentSecret.Keep?

    public init(kind: String, paths: [String] = [], title: String? = nil, url: String? = nil, code: String? = nil,
                name: String? = nil, why: String? = nil, keep: AgentSecret.Keep? = nil) {
        self.kind = kind; self.paths = paths; self.title = title; self.url = url; self.code = code
        self.name = name; self.why = why; self.keep = keep
    }

    /// Asks a client to show `paths` to the person, the first in front.
    public static func preview(_ paths: [String], title: String? = nil) -> AgentInteraction {
        AgentInteraction(kind: previewKind, paths: paths, title: title)
    }

    /// Asks a client to open `url` and show `code` to enter there: a device or web sign-in the agent's CLI started and
    /// waits on.
    public static func signin(url: String, code: String? = nil, title: String? = nil) -> AgentInteraction {
        AgentInteraction(kind: signinKind, title: title, url: url, code: code)
    }

    /// Asks a client to let the person enter `secret`, one the package declares, kept as `keep` says.
    public static func secret(_ secret: AgentSecret, keep: AgentSecret.Keep? = nil, title: String? = nil) -> AgentInteraction {
        AgentInteraction(kind: secretKind, title: title, url: secret.url, name: secret.name, why: secret.why, keep: keep)
    }

    private enum Keys: String, CodingKey { case kind, paths, title, url, code, name, why, keep }

    /// The keys a `secret` interaction may carry: nothing that could hold a value.
    public static let secretKeys = [Keys.kind, .name, .why, .url, .keep, .title].map(\.rawValue)

    // An interaction about no file leaves `paths` out; one from before `signin` and `secret` reads as it was written.
    public init(from decoder: Decoder) throws {
        let keyed = try decoder.container(keyedBy: Keys.self)
        kind = try keyed.decode(String.self, forKey: .kind)
        paths = try keyed.decodeIfPresent([String].self, forKey: .paths) ?? []
        title = try keyed.decodeIfPresent(String.self, forKey: .title)
        url = try keyed.decodeIfPresent(String.self, forKey: .url)
        code = try keyed.decodeIfPresent(String.self, forKey: .code)
        name = try keyed.decodeIfPresent(String.self, forKey: .name)
        why = try keyed.decodeIfPresent(String.self, forKey: .why)
        keep = try keyed.decodeIfPresent(AgentSecret.Keep.self, forKey: .keep)
    }

    public func encode(to encoder: Encoder) throws {
        var keyed = encoder.container(keyedBy: Keys.self)
        try keyed.encode(kind, forKey: .kind)
        if !paths.isEmpty { try keyed.encode(paths, forKey: .paths) }
        try keyed.encodeIfPresent(title, forKey: .title)
        try keyed.encodeIfPresent(url, forKey: .url)
        try keyed.encodeIfPresent(code, forKey: .code)
        try keyed.encodeIfPresent(name, forKey: .name)
        try keyed.encodeIfPresent(why, forKey: .why)
        try keyed.encodeIfPresent(keep, forKey: .keep)
    }
}
