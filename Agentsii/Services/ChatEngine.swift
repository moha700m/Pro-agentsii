import Foundation

/// Runs chats: single agent turns with a tool loop, and supervised agent groups.
extension AppStore {

    struct RunContext {
        var agent: Agent?
        var model: ModelRef
        var account: ProviderAccount
        var apiKey: String
    }

    static let defaultSystemPrompt = """
    You are agentsii, a sharp, warm AI teammate on the user's iPhone. Reply in the user's language; when the user writes Arabic, answer in clear, friendly Saudi dialect unless they ask for formal Arabic. Be concise and practical. Use Markdown (short headings, lists, fenced code with a language tag). When you build a standalone web page or SVG, return it as one complete ```html code block so the user can preview it. Use your tools when they help, and never invent tool results.
    """

    // MARK: Public entry points

    func send(_ text: String, in convID: UUID, attachmentName: String? = nil, attachmentText: String? = nil) {
        guard !running.contains(convID), let ci = conversationIndex(convID) else { return }
        let trimmedText = text.trimmed
        guard !trimmedText.isEmpty || attachmentText != nil else { return }
        var user = ChatMessage(role: .user, text: trimmedText)
        user.attachmentName = attachmentName
        user.attachmentText = attachmentText
        conversations[ci].messages.append(user)
        if conversations[ci].title.isEmpty {
            let base = trimmedText.isEmpty ? (attachmentName ?? "") : trimmedText
            conversations[ci].title = String(base.replacingOccurrences(of: "\n", with: " ").prefix(48))
        }
        conversations[ci].updatedAt = Date()
        startRun(convID)
    }

    func regenerate(_ convID: UUID) {
        guard !running.contains(convID), let ci = conversationIndex(convID) else { return }
        while let last = conversations[ci].messages.last, last.role == .assistant {
            conversations[ci].messages.removeLast()
        }
        guard conversations[ci].messages.last?.role == .user else { return }
        startRun(convID)
    }

    func stop(_ convID: UUID) {
        tasks[convID]?.cancel()
        tasks[convID] = nil
        running.remove(convID)
        if let ci = conversationIndex(convID) {
            for i in conversations[ci].messages.indices {
                if conversations[ci].messages[i].isStreaming { conversations[ci].messages[i].isStreaming = false }
                if let st = conversations[ci].messages[i].autoPlan?.state, st == .running || st == .planning {
                    conversations[ci].messages[i].autoPlan?.state = .cancelled
                    for j in conversations[ci].messages[i].autoPlan!.steps.indices where conversations[ci].messages[i].autoPlan!.steps[j].status == .working {
                        conversations[ci].messages[i].autoPlan!.steps[j].status = .failed
                    }
                }
            }
        }
        save()
    }

    private func startRun(_ convID: UUID) {
        running.insert(convID)
        let task = Task { [weak self] in
            guard let self else { return }
            if let conv = self.conversations.first(where: { $0.id == convID }), conv.isAuto {
                await self.runAutoTurn(convID: convID)
            } else if let conv = self.conversations.first(where: { $0.id == convID }), let group = self.group(conv.groupID) {
                await self.runGroup(group, convID: convID)
            } else {
                await self.runSingle(convID: convID)
            }
            self.running.remove(convID)
            self.tasks[convID] = nil
            self.save()
        }
        tasks[convID] = task
    }

    // MARK: Context

    func makeContext(agent: Agent?, conv: Conversation?) throws -> RunContext {
        guard let ref = resolveModel(conversation: conv, agent: agent) else {
            throw LLMError(message: tr("ما فيه نموذج جاهز. روح للإعدادات ← المزوّدين وأضف مفتاحك أول.",
                                       "No model yet. Add a provider key in Settings → Providers."))
        }
        guard let account = provider(ref.providerID) else {
            throw LLMError(message: tr("المزوّد محذوف. اختر نموذج ثاني.", "Provider was removed. Pick another model."))
        }
        let key = Keychain.get(account.keychainAccount) ?? ""
        if key.isEmpty && !account.kind.keyOptional {
            throw LLMError(message: tr("مفتاح \(account.name) مو موجود. أضفه من الإعدادات.", "Missing key for \(account.name)."))
        }
        return RunContext(agent: agent, model: ref, account: account, apiKey: key)
    }

    func systemPrompt(for agent: Agent?, extra: String = "") -> String {
        var parts: [String] = []
        let base = agent?.systemPrompt.trimmed ?? ""
        parts.append(base.isEmpty ? Self.defaultSystemPrompt : base)
        if let agent { parts.append("Your name is \(agent.name). \(agent.role)") }
        if agent?.useMemory ?? true {
            let mems = approvedMemories(for: agent?.id)
            if !mems.isEmpty {
                parts.append("Approved memories about the user (use when relevant, cite as [memory]):\n" + mems.prefix(40).map { "- \($0.text)" }.joined(separator: "\n"))
            }
        }
        let skillList = skills(for: agent)
        if !skillList.isEmpty {
            parts.append("Skills you can load with the load_skill tool (load one before doing a task it covers):\n" +
                         skillList.map { "- \($0.slug): \($0.summary)" }.joined(separator: "\n"))
        }
        parts.append("Now: \(ToolRuntime.currentTime(nil)). App language: \(currentLang == .ar ? "Arabic" : "English").")
        if !extra.isEmpty { parts.append(extra) }
        return parts.joined(separator: "\n\n")
    }

    func skills(for agent: Agent?) -> [Skill] {
        if let agent { return skills.filter { $0.enabled && agent.skillIDs.contains($0.id) } }
        return skills.filter(\.enabled)
    }

    func mcpServers(for agent: Agent?) -> [MCPServer] {
        if let agent { return mcpServers.filter { $0.enabled && agent.mcpServerIDs.contains($0.id) } }
        return mcpServers.filter(\.enabled)
    }

    static func mcpToolName(server: MCPServer, tool: String) -> String {
        let cleaned = tool.map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" ? $0 : "_" }
        return String(("mcp_\(server.shortID)_" + String(cleaned)).prefix(64))
    }

    /// Tool specs for a run plus a resolver from tool name back to its implementation.
    func toolSpecs(for agent: Agent?) -> [LLMToolSpec] {
        let builtinIDs = agent?.toolIDs ?? settings.defaultToolIDs
        var specs = BuiltinTool.allCases.filter { builtinIDs.contains($0.rawValue) }.map(\.spec)
        if !skills(for: agent).isEmpty {
            specs.append(LLMToolSpec(name: "load_skill", description: "Load the full instructions of one of your skills by its id.",
                                     parameters: .object(["type": .string("object"),
                                                          "properties": .object(["skill": .object(["type": .string("string"), "description": .string("skill id")])]),
                                                          "required": .array([.string("skill")])])))
        }
        for server in mcpServers(for: agent) {
            for t in server.tools.prefix(40) {
                var schema = t.inputSchema
                if case .object(var o) = schema, o["type"] == nil { o["type"] = .string("object"); schema = .object(o) }
                if case .object = schema {} else { schema = .emptyObjectSchema }
                specs.append(LLMToolSpec(name: Self.mcpToolName(server: server, tool: t.name),
                                         description: "[\(server.name)] \(t.description)".prefix(1000).description,
                                         parameters: schema))
            }
        }
        return specs
    }

    // MARK: Tool execution

    func executeTool(_ call: LLMToolCall, agent: Agent?) async -> (String, Bool) {
        let args = JSON.object(call.arguments) ?? [:]
        if let builtin = BuiltinTool(rawValue: call.name) {
            switch builtin {
            case .webSearch: return (await ToolRuntime.webSearch(args["query"] as? String ?? ""), false)
            case .webFetch: return (await ToolRuntime.webFetch(args["url"] as? String ?? ""), false)
            case .calculator: return (Calculator.evaluate(args["expression"] as? String ?? ""), false)
            case .currentTime: return (ToolRuntime.currentTime(args["timezone"] as? String), false)
            case .saveMemory:
                let fact = (args["fact"] as? String ?? "").trimmed
                guard !fact.isEmpty else { return ("Nothing to save.", true) }
                let approved = settings.autoApproveMemory
                upsertMemory(MemoryItem(text: fact, agentID: nil, approved: approved, source: agent?.name ?? "agentsii"))
                return (approved ? "Saved to memory." : "Proposed to the user; it will be used after they approve it.", false)
            }
        }
        if call.name == "load_skill" {
            let wanted = (args["skill"] as? String ?? "").lowercased()
            if let s = skills(for: agent).first(where: { $0.slug == wanted || $0.name.lowercased() == wanted }) {
                return ("# Skill: \(s.name)\n\(s.instructions)", false)
            }
            return ("Unknown skill. Available: " + skills(for: agent).map(\.slug).joined(separator: ", "), true)
        }
        for server in mcpServers(for: agent) {
            for t in server.tools where Self.mcpToolName(server: server, tool: t.name) == call.name {
                do {
                    let client = try mcpClient(for: server)
                    let (text, isError) = try await client.callTool(name: t.name, arguments: args)
                    let limited = text.count > 16_000 ? String(text.prefix(16_000)) + "\n…[truncated]" : text
                    return (limited.isEmpty ? "(empty result)" : limited, isError)
                } catch {
                    return ("MCP error: \(error.localizedDescription)", true)
                }
            }
        }
        return ("Unknown tool \(call.name)", true)
    }

    func toolTitle(_ name: String) -> String {
        if let b = BuiltinTool(rawValue: name) { return b.title }
        if name == "load_skill" { return tr("تحميل مهارة", "Load skill") }
        for s in mcpServers {
            if let t = s.tools.first(where: { Self.mcpToolName(server: s, tool: $0.name) == name }) { return "\(s.name) · \(t.name)" }
        }
        return name
    }

    // MARK: History

    func llmHistory(_ messages: [ChatMessage], limit: Int = 30) -> [LLMMessage] {
        messages.filter { !$0.isError && !($0.role == .assistant && $0.text.isEmpty) }
            .suffix(limit)
            .map { m in
                var content = m.text
                if m.role == .assistant, let name = m.agentName, m.agentName != nil { content = "[\(name)]\n" + content }
                if let att = m.attachmentText {
                    content += "\n\n[Attached file: \(m.attachmentName ?? "file")]\n```\n\(att)\n```"
                }
                return LLMMessage(role: m.role == .user ? .user : .assistant, content: content)
            }
    }

    // MARK: Core agent loop

    /// Streams one agent's answer into `msgID`, running tools until the model stops calling them. Returns the final text.
    @discardableResult
    func runAgentLoop(ctx: RunContext, system: String, history: [LLMMessage], convID: UUID, msgID: UUID, useTools: Bool = true) async -> String {
        var messages = history
        var tools = useTools ? toolSpecs(for: ctx.agent) : []
        var finalText = ""
        let maxRounds = max(1, settings.maxToolRounds)
        var round = 0
        var retriedWithoutTools = false
        updateMessage(convID, msgID) { $0.isStreaming = true; $0.model = ctx.model.model }

        while round < maxRounds {
            round += 1
            var roundText = ""
            var calls: [LLMToolCall] = []
            let request = LLMRequest(account: ctx.account, apiKey: ctx.apiKey, model: ctx.model.model, system: system,
                                     messages: messages, tools: tools, temperature: ctx.agent?.temperature)
            do {
                for try await event in LLMClient.stream(request) {
                    if Task.isCancelled { break }
                    switch event {
                    case .text(let t):
                        roundText += t
                        let snapshot = finalText + roundText
                        updateMessage(convID, msgID) { $0.text = snapshot }
                    case .reasoning(let r):
                        updateMessage(convID, msgID) { $0.reasoning += r }
                    case .toolCall(let c):
                        calls.append(c)
                    case .usage(let i, let o):
                        updateMessage(convID, msgID) { $0.inputTokens += i; $0.outputTokens += o }
                        settings.totalInputTokens += i
                        settings.totalOutputTokens += o
                    }
                }
            } catch is CancellationError {
                break
            } catch {
                if Task.isCancelled { break }
                // Some models/providers don't support tool calling: retry once without tools.
                if !tools.isEmpty && !retriedWithoutTools && roundText.isEmpty && round == 1 {
                    let msg = error.localizedDescription.lowercased()
                    if msg.contains("tool") || msg.contains("function") || (error as? LLMError)?.status == 400 {
                        retriedWithoutTools = true
                        tools = []
                        round = 0
                        updateMessage(convID, msgID) {
                            $0.steps.append(RunStep(kind: .info, title: tr("النموذج ما يدعم الأدوات، كمّلت بدونها", "Model doesn't support tools; continued without them"), done: true))
                        }
                        continue
                    }
                }
                updateMessage(convID, msgID) {
                    $0.isError = $0.text.isEmpty
                    if $0.text.isEmpty { $0.text = error.localizedDescription } else { $0.text += "\n\n⚠︎ " + error.localizedDescription }
                    $0.isStreaming = false
                }
                return finalText
            }
            if Task.isCancelled { break }
            finalText += roundText
            if calls.isEmpty { break }

            messages.append(LLMMessage(role: .assistant, content: roundText, toolCalls: calls))
            if !roundText.isEmpty { finalText += "\n\n" }
            for call in calls {
                let stepID = UUID()
                let pretty = JSON.object(call.arguments).map { JSON.string($0, pretty: true) } ?? call.arguments
                updateMessage(convID, msgID) {
                    $0.steps.append(RunStep(id: stepID, kind: .toolCall, title: toolTitle(call.name), detail: pretty))
                }
                let (result, isError) = await executeTool(call, agent: ctx.agent)
                updateMessage(convID, msgID) {
                    if let i = $0.steps.firstIndex(where: { $0.id == stepID }) {
                        $0.steps[i].output = String(result.prefix(4000))
                        $0.steps[i].done = true
                        if isError { $0.steps[i].kind = .error }
                    }
                }
                messages.append(LLMMessage(role: .tool, content: result, toolCallID: call.id, toolName: call.name))
                if Task.isCancelled { break }
            }
            if round >= maxRounds {
                updateMessage(convID, msgID) {
                    $0.steps.append(RunStep(kind: .info, title: tr("وصلت الحد الأعلى لجولات الأدوات", "Reached the tool-round limit"), done: true))
                }
            }
        }
        let text = finalText
        updateMessage(convID, msgID) {
            $0.isStreaming = false
            if $0.text.isEmpty && !$0.isError && !text.isEmpty { $0.text = text }
        }
        return finalText
    }

    // MARK: Single agent

    private func runSingle(convID: UUID) async {
        guard let conv = conversations.first(where: { $0.id == convID }) else { return }
        let agent = self.agent(conv.agentID)
        var msg = ChatMessage(role: .assistant, text: "")
        msg.agentName = agent?.name
        msg.agentSymbol = agent?.symbol
        msg.agentTint = agent?.tint
        msg.isStreaming = true
        updateConversation(convID) { $0.messages.append(msg) }
        do {
            let ctx = try makeContext(agent: agent, conv: conv)
            await runAgentLoop(ctx: ctx, system: systemPrompt(for: agent), history: llmHistory(conv.messages), convID: convID, msgID: msg.id)
        } catch {
            updateMessage(convID, msg.id) { $0.text = error.localizedDescription; $0.isError = true; $0.isStreaming = false }
        }
        updateConversation(convID) { $0.updatedAt = Date() }
    }

    // MARK: Groups (supervisor + members)

    static func mentionedMembers(in text: String, members: [Agent]) -> [Agent] {
        let lower = text.lowercased()
        return members.filter { lower.contains("@" + $0.name.lowercased()) }
    }

    private func runGroup(_ group: AgentGroup, convID: UUID) async {
        guard let conv = conversations.first(where: { $0.id == convID }) else { return }
        let members = group.memberIDs.compactMap { agent($0) }
        let goal = conv.messages.last(where: { $0.role == .user })?.text ?? ""
        let recent = llmHistory(Array(conv.messages.dropLast()), limit: 8)
            .map { "\($0.role == .user ? "User" : "Assistant"): \($0.content.prefix(1500))" }.joined(separator: "\n\n")
        let attachment = conv.messages.last(where: { $0.role == .user })?.attachmentText
        let fullGoal = goal + (attachment.map { "\n\n[Attached file]\n\($0.prefix(20000))" } ?? "")

        guard !members.isEmpty else {
            await runSingle(convID: convID)
            return
        }

        // Supervisor message (plan)
        var sup = ChatMessage(role: .assistant, text: "")
        sup.agentName = tr("المشرف", "Supervisor")
        sup.agentSymbol = "person.crop.circle.badge.checkmark"
        sup.agentTint = 5
        sup.isStreaming = true
        updateConversation(convID) { $0.messages.append(sup) }

        let supCtx: RunContext
        do {
            supCtx = try makeContext(agent: nil, conv: Conversation(model: group.supervisorModel ?? conv.model))
        } catch {
            updateMessage(convID, sup.id) { $0.text = error.localizedDescription; $0.isError = true; $0.isStreaming = false }
            return
        }

        // 1) Plan — @mentions route directly, otherwise ask the supervisor.
        var assignments: [(Agent, String)] = []
        let mentioned = Self.mentionedMembers(in: goal, members: members)
        if !mentioned.isEmpty {
            assignments = mentioned.map { ($0, goal) }
            updateMessage(convID, sup.id) {
                $0.text = tr("وجّهت الطلب مباشرة لـ ", "Routed directly to ") + mentioned.map(\.name).joined(separator: "، ")
            }
        } else {
            updateMessage(convID, sup.id) { $0.steps.append(RunStep(kind: .plan, title: tr("يوزّع المهام على الفريق", "Planning the team's work"))) }
            let roster = members.map { "- \($0.name): \($0.role.isEmpty ? String($0.systemPrompt.prefix(160)) : $0.role)" }.joined(separator: "\n")
            let planSystem = """
            You are the supervisor of an AI team. Team members:
            \(roster)
            Team instructions: \(group.sharedPrompt.isEmpty ? "none" : group.sharedPrompt)
            Break the user's goal into 1-4 steps and assign each to the best member (use exact member names). Mode: \(group.mode.rawValue).
            Reply with ONLY JSON: {"steps":[{"agent":"<name>","task":"<clear instruction in the user's language>"}],"note":"<one short sentence to the user in their language>"}
            """
            let planText = await collectText(ctx: supCtx, system: planSystem,
                                             messages: [LLMMessage(role: .user, content: (recent.isEmpty ? "" : "Recent conversation:\n\(recent)\n\n") + "Goal:\n\(fullGoal)")])
            var note = ""
            if let obj = JSON.extractObject(from: planText), let steps = obj["steps"] as? [[String: Any]] {
                note = obj["note"] as? String ?? ""
                for s in steps {
                    let name = (s["agent"] as? String ?? "").lowercased()
                    let task = s["task"] as? String ?? goal
                    if let a = members.first(where: { $0.name.lowercased() == name }) ?? members.first(where: { name.contains($0.name.lowercased()) || $0.name.lowercased().contains(name) }) {
                        assignments.append((a, task))
                    }
                }
            }
            if assignments.isEmpty { assignments = members.map { ($0, goal) } }
            let planLines = assignments.enumerated().map { i, a in "\(i + 1). **\(a.0.name)**: \(a.1)" }.joined(separator: "\n")
            let header = note.isEmpty ? tr("خطة الفريق:", "Team plan:") : note
            updateMessage(convID, sup.id) {
                $0.text = header + "\n\n" + planLines
                if let i = $0.steps.firstIndex(where: { $0.kind == .plan }) { $0.steps[i].done = true }
                $0.steps.append(contentsOf: assignments.map { RunStep(kind: .delegation, title: $0.0.name, detail: $0.1, done: true) })
            }
        }
        updateMessage(convID, sup.id) { $0.isStreaming = false; $0.model = supCtx.model.model }
        if Task.isCancelled { return }

        // 2) Members
        var outputs: [(String, String)] = []
        func memberMessage(_ a: Agent) -> ChatMessage {
            var m = ChatMessage(role: .assistant, text: "")
            m.agentName = a.name; m.agentSymbol = a.symbol; m.agentTint = a.tint; m.isStreaming = true
            return m
        }
        func memberPrompt(_ task: String, previous: [(String, String)]) -> String {
            var p = "Team goal:\n\(fullGoal)\n\nYour task:\n\(task)"
            if !group.sharedPrompt.isEmpty { p += "\n\nTeam instructions:\n\(group.sharedPrompt)" }
            if !previous.isEmpty {
                p += "\n\nTeammates' work so far:\n" + previous.map { "### \($0.0)\n\($0.1.prefix(6000))" }.joined(separator: "\n\n")
            }
            return p
        }

        if group.mode == .parallel && assignments.count > 1 {
            var jobs: [(Agent, String, UUID)] = []
            for (a, task) in assignments {
                let m = memberMessage(a)
                updateConversation(convID) { $0.messages.append(m) }
                jobs.append((a, task, m.id))
            }
            await withTaskGroup(of: (Int, String).self) { tg in
                for (i, job) in jobs.enumerated() {
                    tg.addTask { @MainActor in
                        let text = await self.runMember(job.0, prompt: memberPrompt(job.1, previous: []), conv: conv, convID: convID, msgID: job.2)
                        return (i, text)
                    }
                }
                var results = Array(repeating: "", count: jobs.count)
                for await (i, text) in tg { results[i] = text }
                outputs = jobs.enumerated().map { ($0.element.0.name, results[$0.offset]) }
            }
        } else {
            for (a, task) in assignments {
                if Task.isCancelled { return }
                let m = memberMessage(a)
                updateConversation(convID) { $0.messages.append(m) }
                let text = await runMember(a, prompt: memberPrompt(task, previous: outputs), conv: conv, convID: convID, msgID: m.id)
                outputs.append((a.name, text))
            }
        }
        if Task.isCancelled || !mentioned.isEmpty || outputs.count < 2 { return }

        // 3) Synthesis
        var finalMsg = ChatMessage(role: .assistant, text: "")
        finalMsg.agentName = tr("المشرف · الخلاصة", "Supervisor · Final")
        finalMsg.agentSymbol = "checkmark.seal"
        finalMsg.agentTint = 5
        finalMsg.isStreaming = true
        updateConversation(convID) { $0.messages.append(finalMsg) }
        let synthSystem = systemPrompt(for: nil, extra: "You are the team supervisor. Merge the members' work into one polished final answer for the user. Credit members briefly by name where useful. Do not repeat everything verbatim.")
        let synthUser = "Goal:\n\(fullGoal)\n\nMembers' work:\n" + outputs.map { "### \($0.0)\n\($0.1.prefix(8000))" }.joined(separator: "\n\n")
        await runAgentLoop(ctx: supCtx, system: synthSystem, history: [LLMMessage(role: .user, content: synthUser)], convID: convID, msgID: finalMsg.id, useTools: false)
    }

    func runMember(_ a: Agent, prompt: String, conv: Conversation, convID: UUID, msgID: UUID) async -> String {
        do {
            let ctx = try makeContext(agent: a, conv: a.model == nil ? conv : nil)
            return await runAgentLoop(ctx: ctx, system: systemPrompt(for: a), history: [LLMMessage(role: .user, content: prompt)], convID: convID, msgID: msgID)
        } catch {
            updateMessage(convID, msgID) { $0.text = error.localizedDescription; $0.isError = true; $0.isStreaming = false }
            return ""
        }
    }

    /// Non-UI helper: run a prompt and return the whole text.
    func collectText(ctx: RunContext, system: String, messages: [LLMMessage]) async -> String {
        var text = ""
        let req = LLMRequest(account: ctx.account, apiKey: ctx.apiKey, model: ctx.model.model, system: system, messages: messages, tools: [], temperature: 0.3)
        do {
            for try await e in LLMClient.stream(req) {
                if case .text(let t) = e { text += t }
                if case .usage(let i, let o) = e { settings.totalInputTokens += i; settings.totalOutputTokens += o }
            }
        } catch {
            return text
        }
        return text
    }

    // MARK: Agent builder

    func buildAgentDraft(from description: String) async throws -> Agent {
        let ctx = try makeContext(agent: nil, conv: nil)
        let toolList = BuiltinTool.allCases.map(\.rawValue).joined(separator: ", ")
        let system = """
        You design AI agent teammates. From the user's description, return ONLY JSON:
        {"name":"short name in the user's language","role":"one-line role","systemPrompt":"detailed system prompt (8-20 lines) in the user's language, with goals, style, rules and output format","symbol":"an SF Symbols name that fits","tools":["subset of: \(toolList)"],"temperature":0.2-1.0}
        """
        let text = await collectText(ctx: ctx, system: system, messages: [LLMMessage(role: .user, content: description)])
        guard let obj = JSON.extractObject(from: text) else {
            throw LLMError(message: tr("ما قدرت أفهم رد النموذج، جرّب مرة ثانية أو غيّر النموذج.", "Couldn't parse the model's reply. Try again."))
        }
        var a = Agent(name: obj["name"] as? String ?? tr("وكيل جديد", "New agent"))
        a.role = obj["role"] as? String ?? ""
        a.systemPrompt = obj["systemPrompt"] as? String ?? description
        let symbol = obj["symbol"] as? String ?? "sparkles"
        a.symbol = UIImageSymbolCheck.exists(symbol) ? symbol : "sparkles"
        if let tools = obj["tools"] as? [String] { a.toolIDs = tools.filter { BuiltinTool(rawValue: $0) != nil } }
        if let t = obj["temperature"] as? Double { a.temperature = min(max(t, 0), 1.2) }
        a.tint = Int.random(in: 0..<6)
        return a
    }
}

import UIKit
enum UIImageSymbolCheck {
    static func exists(_ name: String) -> Bool { UIImage(systemName: name) != nil }
}
