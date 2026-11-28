import Foundation

// MARK: - Providers (BYOK)

enum ProviderKind: String, Codable, CaseIterable, Identifiable {
    case openai, anthropic, google, openrouter, venice, custom
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .google: return "Google Gemini"
        case .openrouter: return "OpenRouter"
        case .venice: return "Venice AI"
        case .custom: return tr("مزوّد متوافق (مخصص)", "Custom (OpenAI-compatible)")
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .openai: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com"
        case .google: return "https://generativelanguage.googleapis.com"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .venice: return "https://api.venice.ai/api/v1"
        case .custom: return ""
        }
    }

    var isOpenAICompatible: Bool { self != .anthropic && self != .google }
    var keyOptional: Bool { self == .custom }

    var symbol: String {
        switch self {
        case .openai: return "circle.hexagongrid"
        case .anthropic: return "asterisk"
        case .google: return "sparkle"
        case .openrouter: return "arrow.triangle.branch"
        case .venice: return "water.waves"
        case .custom: return "server.rack"
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .openai: return "sk-..."
        case .anthropic: return "sk-ant-..."
        case .google: return "AIza..."
        case .openrouter: return "sk-or-..."
        case .venice: return "venice key"
        case .custom: return tr("اختياري", "optional")
        }
    }
}

struct ProviderAccount: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: ProviderKind
    var name: String
    var baseURL: String
    var keyHint: String = ""
    var models: [String] = []
    var addedAt = Date()

    var keychainAccount: String { "provider-\(id.uuidString)" }
}

struct ModelRef: Codable, Hashable {
    var providerID: UUID
    var model: String
}

// MARK: - Agents

struct Agent: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var role: String = ""
    var symbol: String = "sparkles"
    var tint: Int = 0
    var systemPrompt: String = ""
    var model: ModelRef?
    var toolIDs: [String] = BuiltinTool.defaultIDs
    var skillIDs: [UUID] = []
    var mcpServerIDs: [UUID] = []
    var useMemory: Bool = true
    var temperature: Double = 0.7
    var archived: Bool = false
    var createdAt = Date()
}

enum GroupMode: String, Codable, CaseIterable, Identifiable {
    case sequential, parallel
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sequential: return tr("بالدور (كل واحد يكمّل على اللي قبله)", "Sequential (each builds on the last)")
        case .parallel: return tr("مع بعض (بالتوازي)", "Parallel (all at once)")
        }
    }
    var short: String { self == .sequential ? tr("بالدور", "Sequential") : tr("بالتوازي", "Parallel") }
}

struct AgentGroup: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var sharedPrompt: String = ""
    var memberIDs: [UUID] = []
    var mode: GroupMode = .sequential
    var supervisorModel: ModelRef?
    var createdAt = Date()
}

// MARK: - Skills & MCP

struct Skill: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var summary: String
    var instructions: String
    var enabled: Bool = true

    /// Identifier the model uses with `load_skill`.
    var slug: String {
        let s = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return String(s).replacingOccurrences(of: "--", with: "-")
    }
}

struct MCPToolInfo: Codable, Hashable, Identifiable {
    var name: String
    var description: String
    var inputSchema: JSONValue
    var id: String { name }
}

struct MCPServer: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var url: String
    var hasToken: Bool = false
    var enabled: Bool = true
    var tools: [MCPToolInfo] = []
    var lastStatus: String = ""
    var lastCheckedAt: Date?

    var tokenAccount: String { "mcp-\(id.uuidString)" }
    var shortID: String { String(id.uuidString.prefix(4)).lowercased() }
}

// MARK: - Chat

enum StepKind: String, Codable {
    case toolCall, plan, delegation, info, error
}

struct RunStep: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: StepKind
    var title: String
    var detail: String = ""
    var output: String = ""
    var done: Bool = false
}

enum ChatRole: String, Codable { case user, assistant }

struct ChatMessage: Codable, Identifiable, Hashable {
    var id = UUID()
    var role: ChatRole
    var text: String
    var reasoning: String = ""
    var agentName: String?
    var agentSymbol: String?
    var agentTint: Int?
    var model: String?
    var steps: [RunStep] = []
    var attachmentName: String?
    var attachmentText: String?
    var isError: Bool = false
    var isStreaming: Bool = false
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var createdAt = Date()
    // Auto mode (optional so older saved data still decodes)
    var kind: String?
    var autoPlan: AutoPlan?
}

struct Conversation: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String = ""
    var agentID: UUID?
    var groupID: UUID?
    var model: ModelRef?
    var messages: [ChatMessage] = []
    var pinned: Bool = false
    var createdAt = Date()
    var updatedAt = Date()
    var mode: String?

    var isAuto: Bool { mode == "auto" }
}

// MARK: - Memory

struct MemoryItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var text: String
    var agentID: UUID?     // nil = applies to every agent
    var approved: Bool
    var source: String = ""
    var createdAt = Date()
    var updatedAt = Date()
}

// MARK: - Settings

enum ThemeChoice: String, Codable, CaseIterable, Identifiable {
    case system, dark, light
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return tr("حسب الجوال", "System")
        case .dark: return tr("داكن", "Dark")
        case .light: return tr("فاتح", "Light")
        }
    }
}

struct AppSettings: Codable, Hashable {
    var language: Lang = .ar
    var theme: ThemeChoice = .dark
    var onboarded: Bool = false
    var defaultModel: ModelRef?
    var defaultToolIDs: [String] = BuiltinTool.defaultIDs
    var autoApproveMemory: Bool = false
    var maxToolRounds: Int = 6
    var totalInputTokens: Int = 0
    var totalOutputTokens: Int = 0
    // Auto mode (optional for backward-compatible decoding)
    var autoStart: Bool?
    var autoMaxAgents: Int?
    var autoMaxSteps: Int?

    var autoStartEnabled: Bool { autoStart ?? false }
    var maxAutoAgents: Int { autoMaxAgents ?? 4 }
    var maxAutoSteps: Int { autoMaxSteps ?? 6 }
}

/// Everything persisted to disk (keys excluded: they live in the Keychain).
struct Snapshot: Codable {
    var version = 1
    var settings = AppSettings()
    var providers: [ProviderAccount] = []
    var agents: [Agent] = []
    var groups: [AgentGroup] = []
    var skills: [Skill] = []
    var mcpServers: [MCPServer] = []
    var conversations: [Conversation] = []
    var memories: [MemoryItem] = []
}

enum AppTab: Hashable { case chats, agents, tools, settings }
