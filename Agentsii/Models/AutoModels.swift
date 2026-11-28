import Foundation
import UIKit

enum UIImageSymbolCheck {
    static func exists(_ name: String) -> Bool { UIImage(systemName: name) != nil }
}

/// An agent proposed by the orchestrator for one task.
struct AutoAgentSpec: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var role: String = ""
    var systemPrompt: String = ""
    var symbol: String = "sparkles"
    var tint: Int = 0
    var toolIDs: [String] = []
    var skillIDs: [UUID] = []
    var mcpServerIDs: [UUID] = []
    var model: ModelRef?

    func asAgent() -> Agent {
        var a = Agent(name: name)
        a.id = id
        a.role = role
        a.symbol = symbol
        a.tint = tint
        a.systemPrompt = systemPrompt
        a.model = model
        a.toolIDs = toolIDs
        a.skillIDs = skillIDs
        a.mcpServerIDs = mcpServerIDs
        return a
    }
}

enum AutoStepStatus: String, Codable { case pending, working, done, failed, skipped }

struct AutoStep: Codable, Hashable, Identifiable {
    var id = UUID()
    var key: String
    var agentID: UUID
    var task: String
    var after: [String] = []
    var status: AutoStepStatus = .pending
    var output: String = ""
    var note: String = ""
}

enum AutoPlanState: String, Codable { case planning, proposed, running, done, failed, cancelled }

struct AutoPlan: Codable, Hashable {
    var goal: String
    var summary: String = ""
    var agents: [AutoAgentSpec] = []
    var steps: [AutoStep] = []
    var state: AutoPlanState = .planning
    var replans: Int = 0
    var estimatedTokens: Int = 0
    var usedTokens: Int = 0
    var usedIsEstimate: Bool = false
    var savedGroupID: UUID?
    var usedFallback: Bool = false

    func agent(_ id: UUID) -> AutoAgentSpec? { agents.first { $0.id == id } }

    enum AgentStatus { case planning, waiting, working, done, failed }

    func status(of agentID: UUID) -> AgentStatus {
        if state == .planning || state == .proposed { return .planning }
        let mine = steps.filter { $0.agentID == agentID }
        if mine.contains(where: { $0.status == .working }) { return .working }
        if !mine.isEmpty && mine.allSatisfy({ $0.status == .done }) { return .done }
        if mine.contains(where: { $0.status == .failed }) && !mine.contains(where: { $0.status == .pending }) { return .failed }
        if mine.contains(where: { $0.status == .done }) && state != .running { return .done }
        return .waiting
    }

    /// Rough token estimate shown before the run starts.
    static func estimate(agents: [AutoAgentSpec], steps: [AutoStep]) -> Int {
        var total = 1800 // planning call
        for s in steps {
            let a = agents.first { $0.id == s.agentID }
            var input = 700 + s.task.count / 3 + (a?.systemPrompt.count ?? 0) / 3 + s.after.count * 900
            var output = 750
            if let a, !(a.toolIDs.isEmpty && a.mcpServerIDs.isEmpty && a.skillIDs.isEmpty) { input = input * 2 + 1500; output += 200 }
            total += input + output
        }
        total += steps.count * 900 + 900 // synthesis
        return total
    }
}
