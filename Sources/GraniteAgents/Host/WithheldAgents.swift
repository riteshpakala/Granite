import Foundation

/// The host's agents as a run that holds secrets calls them: every value withheld from the input it writes.
struct WithheldAgents: AgentHostAgents {
    let offered: any AgentHostAgents
    let held: AgentHostSecrets

    var words: [String] { offered.words }

    func call(_ word: String, input: Data) async throws -> Data {
        try await offered.call(word, input: held.withheld(input))
    }
}
