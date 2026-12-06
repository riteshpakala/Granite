import Foundation

/// The host's model as a run that holds secrets asks it: every value withheld from what the run says to it.
struct WithheldModel: AgentHostModel {
    let offered: any AgentHostModel
    let held: AgentHostSecrets

    func object(schema: Data, system: String, user: String, maxTokens: Int, seconds: Double) async throws -> Data {
        try await offered.object(schema: held.withheld(schema), system: held.withheld(system), user: held.withheld(user),
                                 maxTokens: maxTokens, seconds: seconds)
    }

    func text(system: String, user: String, maxTokens: Int, seconds: Double) async throws -> String {
        try await offered.text(system: held.withheld(system), user: held.withheld(user), maxTokens: maxTokens, seconds: seconds)
    }
}
