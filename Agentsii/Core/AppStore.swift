import Foundation
import SwiftUI
import Observation

@MainActor
@Observable
final class AppStore {
    static var current: AppStore!

    var settings = AppSettings()
    var providers: [ProviderAccount] = []
    var agents: [Agent] = []
    var groups: [AgentGroup] = []
    var skills: [Skill] = []
    var mcpServers: [MCPServer] = []
    var conversations: [Conversation] = []
    var memories: [MemoryItem] = []

    // UI state (not persisted)
    var selectedTab: AppTab = .chats
    var openConversationID: UUID?
    var running: Set<UUID> = []
    /// Message the open chat should scroll to (used by CI screenshots).
    var scrollTarget: UUID?
    var launchScreen: String?
    var toast: String?

    @ObservationIgnored var tasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var mcpClients: [UUID: MCPClient] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored var isDemo = false
    @ObservationIgnored var planUsageStart: [UUID: Int] = [:]

    // MARK: Bootstrap

    static func bootstrap() -> AppStore {
        let store = AppStore()
        let defaults = UserDefaults.standard
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-resetData") { try? FileManager.default.removeItem(at: storeURL) }
        store.load()
        if defaults.bool(forKey: "demo") {
            store.isDemo = true
            DemoData.seed(into: store)
        } else if store.skills.isEmpty && store.agents.isEmpty && store.conversations.isEmpty {
            DemoData.seedStarterContent(into: store)
        }
        if let lang = defaults.string(forKey: "lang"), let l = Lang(rawValue: lang) { store.settings.language = l }
        if let theme = defaults.string(forKey: "theme"), let t = ThemeChoice(rawValue: theme) { store.settings.theme = t }
        if defaults.bool(forKey: "onboarded") { store.settings.onboarded = true }
        if let screen = defaults.string(forKey: "screen") { store.launchScreen = screen }
        currentLang = store.settings.language
        AppStore.current = store
        return store
    }

    // MARK: Persistence

    static var storeURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("agentsii-store.json")
    }

    func load() {
        guard let data = try? Data(contentsOf: Self.storeURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snap = try? decoder.decode(Snapshot.self, from: data) else { return }
        settings = snap.settings
        providers = snap.providers
        agents = snap.agents
        groups = snap.groups
        skills = snap.skills
        mcpServers = snap.mcpServers
        conversations = snap.conversations.map { c in
            var c = c
            for i in c.messages.indices where c.messages[i].isStreaming { c.messages[i].isStreaming = false }
            return c
        }
        memories = snap.memories
    }

    func save() {
        guard !isDemo else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard let self, !Task.isCancelled else { return }
            self.saveNow()
        }
    }

    func saveNow() {
        guard !isDemo else { return }
        let snap = Snapshot(settings: settings, providers: providers, agents: agents, groups: groups, skills: skills,
                            mcpServers: mcpServers, conversations: conversations, memories: memories)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snap) else { return }
        try? data.write(to: Self.storeURL, options: [.atomic, .completeFileProtection])
    }

    func wipeEverything() {
        for p in providers { Keychain.delete(p.keychainAccount) }
        for s in mcpServers { Keychain.delete(s.tokenAccount) }
        for t in tasks.values { t.cancel() }
        tasks = [:]
        running = []
        providers = []; agents = []; groups = []; skills = []; mcpServers = []; conversations = []; memories = []
        let lang = settings.language
        settings = AppSettings()
        settings.language = lang
        settings.onboarded = true
        DemoData.seedStarterContent(into: self)
        saveNow()
    }

    func setLanguage(_ l: Lang) {
        settings.language = l
        currentLang = l
        save()
    }

    // MARK: Lookups

    func provider(_ id: UUID?) -> ProviderAccount? { providers.first { $0.id == id } }
    func agent(_ id: UUID?) -> Agent? { agents.first { $0.id == id } }
    func group(_ id: UUID?) -> AgentGroup? { groups.first { $0.id == id } }
    func conversationIndex(_ id: UUID) -> Int? { conversations.firstIndex { $0.id == id } }

    var activeAgents: [Agent] { agents.filter { !$0.archived } }

    var allModels: [ModelRef] {
        providers.flatMap { p in p.models.map { ModelRef(providerID: p.id, model: $0) } }
    }

    /// First usable model: explicit default, else first model of first provider.
    var fallbackModel: ModelRef? {
        if let m = settings.defaultModel, provider(m.providerID) != nil { return m }
        return allModels.first
    }

    func modelLabel(_ ref: ModelRef?) -> String {
        guard let ref else { return tr("اختر نموذج", "Pick a model") }
        return ref.model
    }

    func resolveModel(conversation: Conversation?, agent: Agent?) -> ModelRef? {
        if let m = conversation?.model, provider(m.providerID) != nil { return m }
        if let m = agent?.model, provider(m.providerID) != nil { return m }
        return fallbackModel
    }

    // MARK: Conversations

    @discardableResult
    func newConversation(agentID: UUID? = nil, groupID: UUID? = nil, auto: Bool = false) -> UUID {
        var c = Conversation()
        if auto { c.mode = "auto" }
        c.agentID = agentID
        c.groupID = groupID
        if let a = agent(agentID), let m = a.model { c.model = m } else { c.model = fallbackModel }
        if let g = group(groupID), let m = g.supervisorModel { c.model = m }
        conversations.insert(c, at: 0)
        save()
        return c.id
    }

    func startChat(agentID: UUID? = nil, groupID: UUID? = nil) {
        let id = newConversation(agentID: agentID, groupID: groupID)
        selectedTab = .chats
        openConversationID = id
    }

    func deleteConversation(_ id: UUID) {
        stop(id)
        conversations.removeAll { $0.id == id }
        save()
    }

    func updateConversation(_ id: UUID, _ change: (inout Conversation) -> Void) {
        guard let i = conversationIndex(id) else { return }
        change(&conversations[i])
    }

    func updateMessage(_ convID: UUID, _ msgID: UUID, _ change: (inout ChatMessage) -> Void) {
        guard let ci = conversationIndex(convID), let mi = conversations[ci].messages.firstIndex(where: { $0.id == msgID }) else { return }
        change(&conversations[ci].messages[mi])
    }

    // MARK: Providers

    func addProvider(kind: ProviderKind, name: String, baseURL: String, key: String) -> ProviderAccount {
        var p = ProviderAccount(kind: kind, name: name.trimmed.isEmpty ? kind.displayName : name.trimmed,
                                baseURL: baseURL.trimmed.isEmpty ? kind.defaultBaseURL : baseURL.trimmed)
        if !key.trimmed.isEmpty {
            Keychain.set(key.trimmed, for: p.keychainAccount)
            p.keyHint = Keychain.hint(for: key)
        }
        providers.append(p)
        save()
        return p
    }

    func rotateKey(_ providerID: UUID, key: String) {
        guard let i = providers.firstIndex(where: { $0.id == providerID }) else { return }
        Keychain.set(key.trimmed, for: providers[i].keychainAccount)
        providers[i].keyHint = Keychain.hint(for: key)
        save()
    }

    func deleteProvider(_ id: UUID) {
        guard let p = provider(id) else { return }
        Keychain.delete(p.keychainAccount)
        providers.removeAll { $0.id == id }
        if settings.defaultModel?.providerID == id { settings.defaultModel = nil }
        save()
    }

    func refreshModels(_ providerID: UUID) async throws {
        guard let p = provider(providerID) else { return }
        let key = Keychain.get(p.keychainAccount) ?? ""
        let models = try await LLMClient.listModels(account: p, apiKey: key)
        guard let i = providers.firstIndex(where: { $0.id == providerID }) else { return }
        if !models.isEmpty { providers[i].models = models }
        if settings.defaultModel == nil, let first = providers[i].models.first {
            settings.defaultModel = ModelRef(providerID: providerID, model: preferredDefault(models: providers[i].models, kind: p.kind) ?? first)
        }
        save()
    }

    private func preferredDefault(models: [String], kind: ProviderKind) -> String? {
        let prefs: [String]
        switch kind {
        case .openai: prefs = ["gpt-5", "gpt-4.1", "gpt-4o"]
        case .anthropic: prefs = ["claude-sonnet", "claude-opus", "claude"]
        case .google: prefs = ["gemini-3", "gemini-2.5-flash", "gemini"]
        case .venice: prefs = ["venice-uncensored", "qwen", "llama"]
        case .openrouter: prefs = ["anthropic/claude-sonnet", "openai/gpt-5", "google/gemini"]
        case .custom: prefs = []
        }
        for p in prefs { if let m = models.first(where: { $0.hasPrefix(p) || $0.contains(p) }) { return m } }
        return nil
    }

    func addCustomModel(_ providerID: UUID, model: String) {
        guard let i = providers.firstIndex(where: { $0.id == providerID }), !model.trimmed.isEmpty else { return }
        if !providers[i].models.contains(model.trimmed) { providers[i].models.insert(model.trimmed, at: 0) }
        save()
    }

    // MARK: MCP

    func mcpClient(for server: MCPServer) throws -> MCPClient {
        if let c = mcpClients[server.id] { return c }
        guard let url = URL(string: server.url.trimmed), url.scheme?.hasPrefix("http") == true else {
            throw MCPClient.RPCError(message: tr("رابط الخادم غير صالح", "Invalid server URL"))
        }
        let token = server.hasToken ? Keychain.get(server.tokenAccount) : nil
        let c = MCPClient(url: url, token: token)
        mcpClients[server.id] = c
        return c
    }

    func refreshMCPTools(_ serverID: UUID) async {
        guard let server = mcpServers.first(where: { $0.id == serverID }) else { return }
        mcpClients[serverID] = nil
        do {
            let client = try mcpClient(for: server)
            let tools = try await client.listTools()
            if let i = mcpServers.firstIndex(where: { $0.id == serverID }) {
                mcpServers[i].tools = tools
                mcpServers[i].lastStatus = "ok"
                mcpServers[i].lastCheckedAt = Date()
            }
        } catch {
            if let i = mcpServers.firstIndex(where: { $0.id == serverID }) {
                mcpServers[i].lastStatus = error.localizedDescription
                mcpServers[i].lastCheckedAt = Date()
            }
        }
        save()
    }

    func saveMCPServer(_ server: MCPServer, token: String?) {
        var s = server
        if let token {
            if token.trimmed.isEmpty { Keychain.delete(s.tokenAccount); s.hasToken = false }
            else { Keychain.set(token.trimmed, for: s.tokenAccount); s.hasToken = true }
        }
        mcpClients[s.id] = nil
        if let i = mcpServers.firstIndex(where: { $0.id == s.id }) { mcpServers[i] = s } else { mcpServers.append(s) }
        save()
    }

    func deleteMCPServer(_ id: UUID) {
        if let s = mcpServers.first(where: { $0.id == id }) { Keychain.delete(s.tokenAccount) }
        mcpServers.removeAll { $0.id == id }
        mcpClients[id] = nil
        for i in agents.indices { agents[i].mcpServerIDs.removeAll { $0 == id } }
        save()
    }

    // MARK: Agents / groups / skills / memory

    func upsertAgent(_ a: Agent) {
        if let i = agents.firstIndex(where: { $0.id == a.id }) { agents[i] = a } else { agents.insert(a, at: 0) }
        save()
    }

    func duplicateAgent(_ a: Agent) {
        var copy = a
        copy.id = UUID()
        copy.name = a.name + tr(" (نسخة)", " (copy)")
        copy.createdAt = Date()
        agents.insert(copy, at: 0)
        save()
    }

    func deleteAgent(_ id: UUID) {
        agents.removeAll { $0.id == id }
        for i in groups.indices { groups[i].memberIDs.removeAll { $0 == id } }
        save()
    }

    func upsertGroup(_ g: AgentGroup) {
        if let i = groups.firstIndex(where: { $0.id == g.id }) { groups[i] = g } else { groups.insert(g, at: 0) }
        save()
    }

    func deleteGroup(_ id: UUID) { groups.removeAll { $0.id == id }; save() }

    func upsertSkill(_ s: Skill) {
        if let i = skills.firstIndex(where: { $0.id == s.id }) { skills[i] = s } else { skills.insert(s, at: 0) }
        save()
    }

    func deleteSkill(_ id: UUID) {
        skills.removeAll { $0.id == id }
        for i in agents.indices { agents[i].skillIDs.removeAll { $0 == id } }
        save()
    }

    func upsertMemory(_ m: MemoryItem) {
        var m = m
        m.updatedAt = Date()
        if let i = memories.firstIndex(where: { $0.id == m.id }) { memories[i] = m } else { memories.insert(m, at: 0) }
        save()
    }

    func deleteMemory(_ id: UUID) { memories.removeAll { $0.id == id }; save() }

    func approvedMemories(for agentID: UUID?) -> [MemoryItem] {
        memories.filter { $0.approved && ($0.agentID == nil || $0.agentID == agentID) }
    }

    var pendingMemoryCount: Int { memories.filter { !$0.approved }.count }

    func showToast(_ text: String) {
        toast = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if self?.toast == text { self?.toast = nil }
        }
    }
}
