import Foundation

/// Auto mode: an orchestrator designs a team for the task, then the team runs it.
extension AppStore {

    static let orchestratorName = "المنسّق"
    static let orchestratorSymbol = "wand.and.stars"

    private var orchestratorLabel: String { tr("المنسّق", "Orchestrator") }

    // MARK: Entry

    func runAutoTurn(convID: UUID) async {
        guard let conv = conversations.first(where: { $0.id == convID }),
              let lastUser = conv.messages.last(where: { $0.role == .user }) else { return }
        var goal = lastUser.text
        if let att = lastUser.attachmentText { goal += "\n\n[Attached file: \(lastUser.attachmentName ?? "file")]\n\(att.prefix(20000))" }
        let recent = llmHistory(Array(conv.messages.dropLast()), limit: 6)
            .map { "\($0.role == .user ? "User" : "Assistant"): \($0.content.prefix(1200))" }.joined(separator: "\n\n")

        var planMsg = ChatMessage(role: .assistant, text: "")
        planMsg.agentName = orchestratorLabel
        planMsg.agentSymbol = Self.orchestratorSymbol
        planMsg.agentTint = 0
        planMsg.kind = "autoPlan"
        planMsg.isStreaming = true
        planMsg.autoPlan = AutoPlan(goal: lastUser.text)
        updateConversation(convID) { $0.messages.append(planMsg) }
        let tokensBefore = settings.totalInputTokens + settings.totalOutputTokens

        let ctx: RunContext
        do { ctx = try makeContext(agent: nil, conv: conv) } catch {
            updateMessage(convID, planMsg.id) {
                $0.isStreaming = false; $0.isError = true; $0.text = error.localizedDescription
                $0.autoPlan?.state = .failed
            }
            return
        }
        updateMessage(convID, planMsg.id) { $0.model = ctx.model.model }

        let plan = await makePlan(goal: goal, recent: recent, ctx: ctx)
        if Task.isCancelled { return }
        updateMessage(convID, planMsg.id) {
            $0.autoPlan = plan
            $0.text = plan.summary
            $0.isStreaming = false
        }
        planUsageStart[planMsg.id] = tokensBefore
        if settings.autoStartEnabled {
            await executeAutoPlan(convID: convID, planMsgID: planMsg.id)
        }
    }

    /// Called from the plan card's Start button.
    func startAutoPlan(convID: UUID, planMsgID: UUID) {
        guard !running.contains(convID) else { return }
        running.insert(convID)
        let task = Task { [weak self] in
            guard let self else { return }
            await self.executeAutoPlan(convID: convID, planMsgID: planMsgID)
            self.running.remove(convID)
            self.tasks[convID] = nil
            self.save()
        }
        tasks[convID] = task
    }

    // MARK: Planning

    func makePlan(goal: String, recent: String, ctx: RunContext) async -> AutoPlan {
        let maxAgents = max(1, min(settings.maxAutoAgents, 6))
        let maxSteps = max(1, min(settings.maxAutoSteps, 8))
        let toolList = BuiltinTool.allCases.map { "- \($0.rawValue): \($0.spec.description)" }.joined(separator: "\n")
        let skillList = skills.filter(\.enabled).map { "- \($0.slug): \($0.summary)" }.joined(separator: "\n")
        let mcpList = mcpServers.filter(\.enabled).map { "- \($0.name): \($0.tools.prefix(12).map(\.name).joined(separator: ", "))" }.joined(separator: "\n")
        let models = allModels.prefix(40).map(\.model).joined(separator: ", ")
        let system = """
        You are the orchestrator of agentsii, a general-purpose AI team app. Analyze the user's task and design the SMALLEST effective team of AI agents to complete it, then the steps.
        Built-in tools:
        \(toolList)
        Skills (give by id when useful):
        \(skillList.isEmpty ? "none" : skillList)
        MCP servers (give by name when useful):
        \(mcpList.isEmpty ? "none" : mcpList)
        Models you may assign per agent (optional, else null): \(models.isEmpty ? "none" : models)

        Rules:
        - 1 to \(maxAgents) agents, 1 to \(maxSteps) steps. Simple tasks need 1-2 agents. Never more than needed.
        - Each step is done by exactly one agent (exact agent name). "after" lists ids of EARLIER steps it needs; steps without dependencies on each other run in parallel.
        - Write agent names, roles, system prompts, tasks and the summary in the user's language (natural Saudi dialect if the user writes Arabic). Names are short (1-2 words).
        - System prompts: 3-8 lines, specific to the job, with output format.
        - Only give tools an agent really needs (e.g. web_search/web_fetch for current facts, calculator for math).
        - symbol: an SF Symbols name (e.g. magnifyingglass, pencil.and.scribble, chart.bar, function, map, list.bullet.clipboard).
        Return ONLY this JSON, no prose, no code fences:
        {"summary":"one short sentence to the user","agents":[{"name":"","role":"","symbol":"","systemPrompt":"","tools":[],"skills":[],"mcp":[],"model":null}],"steps":[{"id":"s1","agent":"","task":"","after":[]}]}
        """
        let userMsg = (recent.isEmpty ? "" : "Earlier conversation:\n\(recent)\n\n") + "Task:\n\(goal)"
        var text = await collectText(ctx: ctx, system: system, messages: [LLMMessage(role: .user, content: userMsg)])
        var obj = Self.parsePlanJSON(text)
        if obj == nil && !Task.isCancelled {
            // Retry once, asking for strict JSON (helps models without JSON mode).
            text = await collectText(ctx: ctx, system: system, messages: [
                LLMMessage(role: .user, content: userMsg),
                LLMMessage(role: .assistant, content: String(text.prefix(3000))),
                LLMMessage(role: .user, content: "That was not valid JSON. Reply again with ONLY the JSON object described, nothing else."),
            ])
            obj = Self.parsePlanJSON(text)
        }
        var plan = AutoPlan(goal: goal)
        if let obj { buildPlan(&plan, from: obj, maxAgents: maxAgents, maxSteps: maxSteps) }
        if plan.agents.isEmpty || plan.steps.isEmpty {
            // Fallback: one capable generalist.
            var a = AutoAgentSpec(name: tr("المساعد", "Assistant"))
            a.role = tr("ينفّذ المهمة كاملة", "Does the whole task")
            a.systemPrompt = Self.defaultSystemPrompt
            a.toolIDs = settings.defaultToolIDs
            a.symbol = "sparkles"
            plan.agents = [a]
            plan.steps = [AutoStep(key: "s1", agentID: a.id, task: goal)]
            plan.usedFallback = true
            if plan.summary.isEmpty { plan.summary = tr("بخليها على وكيل واحد شامل.", "One generalist agent will handle it.") }
        }
        plan.estimatedTokens = AutoPlan.estimate(agents: plan.agents, steps: plan.steps)
        plan.state = .proposed
        return plan
    }

    static func parsePlanJSON(_ text: String) -> [String: Any]? {
        var t = text
        if let r = t.range(of: "</think>") { t = String(t[r.upperBound...]) }
        t = t.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "")
        guard let obj = JSON.extractObject(from: t) else { return nil }
        if obj["agents"] != nil || obj["team"] != nil || obj["steps"] != nil { return obj }
        return nil
    }

    func buildPlan(_ plan: inout AutoPlan, from obj: [String: Any], maxAgents: Int, maxSteps: Int) {
        plan.summary = (obj["summary"] as? String ?? "").trimmed
        let rawAgents = (obj["agents"] as? [[String: Any]]) ?? (obj["team"] as? [[String: Any]]) ?? []
        for (i, ra) in rawAgents.prefix(maxAgents).enumerated() {
            if let spec = makeSpec(ra, index: i) { plan.agents.append(spec) }
        }
        let rawSteps = obj["steps"] as? [[String: Any]] ?? []
        var keys: [String] = []
        for (i, rs) in rawSteps.prefix(maxSteps).enumerated() {
            let key = (rs["id"] as? String).map { $0.trimmed }.flatMap { $0.isEmpty ? nil : $0 } ?? "s\(i + 1)"
            let agentName = (rs["agent"] as? String ?? "").trimmed
            guard let agent = matchAgent(agentName, in: plan.agents) ?? plan.agents.first else { continue }
            let task = (rs["task"] as? String ?? "").trimmed
            guard !task.isEmpty else { continue }
            let after = ((rs["after"] as? [Any]) ?? (rs["dependsOn"] as? [Any]) ?? []).compactMap { "\($0)" }.filter { keys.contains($0) }
            let uniqueKey = keys.contains(key) ? "\(key)_\(i)" : key
            keys.append(uniqueKey)
            plan.steps.append(AutoStep(key: uniqueKey, agentID: agent.id, task: task, after: after))
        }
        // Agents without steps get one step each with the goal (keeps every proposed agent useful).
        if plan.steps.isEmpty {
            for (i, a) in plan.agents.enumerated() {
                plan.steps.append(AutoStep(key: "s\(i + 1)", agentID: a.id, task: plan.goal, after: i == 0 ? [] : ["s\(i)"]))
            }
        }
        // Drop agents that ended up with no step.
        let used = Set(plan.steps.map(\.agentID))
        plan.agents.removeAll { !used.contains($0.id) }
    }

    func makeSpec(_ ra: [String: Any], index: Int) -> AutoAgentSpec? {
        let name = (ra["name"] as? String ?? "").trimmed
        guard !name.isEmpty else { return nil }
        var spec = AutoAgentSpec(name: String(name.prefix(40)))
        spec.role = (ra["role"] as? String ?? "").trimmed
        spec.systemPrompt = (ra["systemPrompt"] as? String ?? ra["system_prompt"] as? String ?? ra["prompt"] as? String ?? spec.role).trimmed
        let symbol = (ra["symbol"] as? String ?? "").trimmed
        spec.symbol = !symbol.isEmpty && UIImageSymbolCheck.exists(symbol) ? symbol : ["sparkles", "magnifyingglass", "pencil.and.scribble", "function", "chart.bar", "list.bullet.clipboard"][index % 6]
        spec.tint = index % 5
        let tools = (ra["tools"] as? [Any] ?? []).compactMap { $0 as? String }
        spec.toolIDs = tools.filter { BuiltinTool(rawValue: $0) != nil }
        let skillNames = (ra["skills"] as? [Any] ?? []).compactMap { ($0 as? String)?.lowercased() }
        spec.skillIDs = skills.filter { s in s.enabled && (skillNames.contains(s.slug) || skillNames.contains(s.name.lowercased())) }.map(\.id)
        let mcpNames = (ra["mcp"] as? [Any] ?? []).compactMap { ($0 as? String)?.lowercased() }
        spec.mcpServerIDs = mcpServers.filter { s in s.enabled && mcpNames.contains(where: { $0 == s.name.lowercased() || s.name.lowercased().contains($0) }) }.map(\.id)
        if let m = (ra["model"] as? String)?.trimmed, !m.isEmpty, let ref = allModels.first(where: { $0.model == m }) {
            spec.model = ref
        }
        return spec
    }

    private func matchAgent(_ name: String, in agents: [AutoAgentSpec]) -> AutoAgentSpec? {
        let n = name.lowercased()
        guard !n.isEmpty else { return nil }
        return agents.first { $0.name.lowercased() == n }
            ?? agents.first { n.contains($0.name.lowercased()) || $0.name.lowercased().contains(n) }
    }

    // MARK: Execution

    private func plan(_ convID: UUID, _ msgID: UUID) -> AutoPlan? {
        conversations.first { $0.id == convID }?.messages.first { $0.id == msgID }?.autoPlan
    }

    private func updatePlan(_ convID: UUID, _ msgID: UUID, _ change: (inout AutoPlan) -> Void) {
        updateMessage(convID, msgID) { m in
            if var p = m.autoPlan { change(&p); m.autoPlan = p }
        }
    }

    func executeAutoPlan(convID: UUID, planMsgID: UUID) async {
        guard let conv = conversations.first(where: { $0.id == convID }), plan(convID, planMsgID) != nil else { return }
        if planUsageStart[planMsgID] == nil { planUsageStart[planMsgID] = settings.totalInputTokens + settings.totalOutputTokens }
        updatePlan(convID, planMsgID) { $0.state = .running }
        let maxReplans = 2

        while !Task.isCancelled {
            guard let p = plan(convID, planMsgID) else { return }
            let doneKeys = Set(p.steps.filter { $0.status == .done }.map(\.key))
            let ready = p.steps.filter { $0.status == .pending && $0.after.allSatisfy { doneKeys.contains($0) } }
            if ready.isEmpty { break }
            let readyIDs = Set(ready.map(\.id))
            updatePlan(convID, planMsgID) { pl in
                for i in pl.steps.indices where readyIDs.contains(pl.steps[i].id) { pl.steps[i].status = .working }
            }

            // Create one message per running step, then run them (parallel when independent).
            var jobs: [(AutoStep, Agent, UUID, String)] = []
            for step in ready {
                guard let spec = p.agent(step.agentID) else { continue }
                var agent = spec.asAgent()
                agent.systemPrompt += "\n\nYou are part of a team assembled automatically for this task. Do only your step and be concrete. If you truly cannot finish without another specialist or missing information, end with one line: NEEDS_HELP: <what is needed>."
                var m = ChatMessage(role: .assistant, text: "")
                m.agentName = spec.name; m.agentSymbol = spec.symbol; m.agentTint = spec.tint; m.isStreaming = true
                updateConversation(convID) { $0.messages.append(m) }
                var prompt = "Overall task:\n\(p.goal)\n\nYour step (\(step.key)):\n\(step.task)"
                let deps = p.steps.filter { step.after.contains($0.key) && $0.status == .done }
                if !deps.isEmpty {
                    prompt += "\n\nResults from earlier steps:\n" + deps.map { d in
                        "### \(p.agent(d.agentID)?.name ?? d.key) (\(d.key))\n\(d.output.prefix(6000))"
                    }.joined(separator: "\n\n")
                }
                jobs.append((step, agent, m.id, prompt))
            }

            var results: [(UUID, String, Bool)] = []
            if jobs.count == 1, let j = jobs.first {
                let text = await runMember(j.1, prompt: j.3, conv: conv, convID: convID, msgID: j.2)
                results = [(j.0.id, text, messageFailed(convID, j.2, text))]
            } else {
                await withTaskGroup(of: (UUID, String, Bool).self) { tg in
                    for j in jobs {
                        tg.addTask { @MainActor in
                            let text = await self.runMember(j.1, prompt: j.3, conv: conv, convID: convID, msgID: j.2)
                            return (j.0.id, text, self.messageFailed(convID, j.2, text))
                        }
                    }
                    for await r in tg { results.append(r) }
                }
            }
            if Task.isCancelled { break }

            for (stepID, text, failed) in results {
                let needsHelp = Self.needsHelp(in: text)
                updatePlan(convID, planMsgID) { pl in
                    guard let i = pl.steps.firstIndex(where: { $0.id == stepID }) else { return }
                    pl.steps[i].status = failed ? .failed : .done
                    pl.steps[i].output = text
                }
                guard let current = plan(convID, planMsgID), let step = current.steps.first(where: { $0.id == stepID }) else { continue }
                if (failed || needsHelp != nil) && current.replans < maxReplans {
                    await replan(convID: convID, planMsgID: planMsgID, step: step, reason: failed ? "The step failed: \(text.prefix(400))" : "The agent asked for help: \(needsHelp ?? "")", failed: failed, conv: conv)
                }
            }
        }

        if Task.isCancelled { return }
        // Anything still pending could not run (its dependency failed).
        updatePlan(convID, planMsgID) { pl in
            for i in pl.steps.indices where pl.steps[i].status == .pending || pl.steps[i].status == .working { pl.steps[i].status = .skipped }
        }
        guard let finalPlan = plan(convID, planMsgID) else { return }
        let done = finalPlan.steps.filter { $0.status == .done }
        if done.isEmpty {
            updatePlan(convID, planMsgID) { $0.state = .failed }
            finishUsage(convID, planMsgID)
            return
        }

        // Synthesis (skip when a single step already is the answer).
        if done.count > 1 {
            var finalMsg = ChatMessage(role: .assistant, text: "")
            finalMsg.agentName = orchestratorLabel + tr(" · الخلاصة", " · Final")
            finalMsg.agentSymbol = "checkmark.seal"
            finalMsg.agentTint = 0
            finalMsg.isStreaming = true
            updateConversation(convID) { $0.messages.append(finalMsg) }
            do {
                let ctx = try makeContext(agent: nil, conv: conv)
                let system = systemPrompt(for: nil, extra: "You are the orchestrator. Merge the team's work into ONE polished, complete final answer for the user's task, in the user's language. Use the members' results; resolve conflicts; keep tables/numbers exact. Do not mention internal step ids.")
                let user = "Task:\n\(finalPlan.goal)\n\nTeam results:\n" + done.map { "### \(finalPlan.agent($0.agentID)?.name ?? $0.key)\n\($0.output.prefix(8000))" }.joined(separator: "\n\n")
                await runAgentLoop(ctx: ctx, system: system, history: [LLMMessage(role: .user, content: user)], convID: convID, msgID: finalMsg.id, useTools: false)
            } catch {
                updateMessage(convID, finalMsg.id) { $0.text = error.localizedDescription; $0.isError = true; $0.isStreaming = false }
            }
        }
        if Task.isCancelled { return }
        updatePlan(convID, planMsgID) { $0.state = .done }
        finishUsage(convID, planMsgID)
        updateConversation(convID) { $0.updatedAt = Date() }
    }

    func messageFailed(_ convID: UUID, _ msgID: UUID, _ text: String) -> Bool {
        let m = conversations.first { $0.id == convID }?.messages.first { $0.id == msgID }
        return (m?.isError ?? false) || text.trimmed.isEmpty
    }

    static func needsHelp(in text: String) -> String? {
        for line in text.components(separatedBy: "\n").reversed() {
            let t = line.trimmed
            if t.uppercased().hasPrefix("NEEDS_HELP:") { return String(t.dropFirst("NEEDS_HELP:".count)).trimmed }
        }
        return nil
    }

    private func finishUsage(_ convID: UUID, _ planMsgID: UUID) {
        let start = planUsageStart[planMsgID] ?? 0
        let used = settings.totalInputTokens + settings.totalOutputTokens - start
        planUsageStart[planMsgID] = nil
        if used > 0 {
            updatePlan(convID, planMsgID) { $0.usedTokens = used; $0.usedIsEstimate = false }
        } else if let conv = conversations.first(where: { $0.id == convID }), let idx = conv.messages.firstIndex(where: { $0.id == planMsgID }) {
            // Provider didn't report usage: estimate from characters (~3.5 chars/token, prompts counted roughly).
            var chars = 0
            for m in conv.messages[idx...] {
                chars += m.text.count
                for st in m.steps { chars += st.output.count }
            }
            let est = Int(Double(chars) / 3.5 * 2.2) + 1800
            updatePlan(convID, planMsgID) { $0.usedTokens = est; $0.usedIsEstimate = true }
        }
    }

    // MARK: Re-planning

    private func replan(convID: UUID, planMsgID: UUID, step: AutoStep, reason: String, failed: Bool, conv: Conversation) async {
        guard let p = plan(convID, planMsgID) else { return }
        updatePlan(convID, planMsgID) { $0.replans += 1 }
        let maxAgents = max(1, min(settings.maxAutoAgents, 6))
        let roster = p.agents.map { "- \($0.name): \($0.role) [tools: \($0.toolIDs.joined(separator: ","))]" }.joined(separator: "\n")
        let system = """
        You are the orchestrator of an AI team. A step needs re-planning.
        Team:
        \(roster)
        Return ONLY JSON: {"agent": null or {"name":"","role":"","symbol":"","systemPrompt":"","tools":[]}, "useAgent": "existing agent name or null", "task": "the new step instruction", "note": "one short sentence to the user"}
        Add a new agent only if no existing member fits (team limit \(maxAgents)). Tools allowed: \(BuiltinTool.allCases.map(\.rawValue).joined(separator: ", ")). Write in the user's language.
        """
        let user = "Overall task:\n\(p.goal)\n\nStep \(step.key) (\(p.agent(step.agentID)?.name ?? "")): \(step.task)\n\n\(reason)"
        var agentID: UUID?
        var newSpec: AutoAgentSpec?
        var task = step.task
        var note = ""
        if let ctx = try? makeContext(agent: nil, conv: conv) {
            let text = await collectText(ctx: ctx, system: system, messages: [LLMMessage(role: .user, content: user)])
            if let obj = JSON.extractObject(from: text) {
                note = obj["note"] as? String ?? ""
                if let t = (obj["task"] as? String)?.trimmed, !t.isEmpty { task = t }
                if let ra = obj["agent"] as? [String: Any], p.agents.count < maxAgents, let spec = makeSpec(ra, index: p.agents.count) {
                    newSpec = spec; agentID = spec.id
                } else if let name = obj["useAgent"] as? String, let a = matchAgent(name, in: p.agents) {
                    agentID = a.id
                }
            }
        }
        if agentID == nil {
            // Fallback: a tool-less generalist retries (covers models that choke on tool calls).
            if failed, p.agents.count < maxAgents {
                var spec = AutoAgentSpec(name: tr("المساعد الاحتياطي", "Backup assistant"))
                spec.role = tr("يكمّل الخطوة اللي تعثّرت", "Retries the failed step")
                spec.systemPrompt = Self.defaultSystemPrompt
                spec.symbol = "lifepreserver"
                spec.tint = 4
                newSpec = spec; agentID = spec.id
            } else {
                agentID = step.agentID
            }
        }
        guard let assignee = agentID else { return }
        let newKey = "\(step.key)r\(p.replans + 1)"
        let newStep = AutoStep(key: newKey, agentID: assignee, task: task,
                               after: failed ? step.after : [step.key],
                               note: note.isEmpty ? (failed ? tr("إعادة محاولة بعد التعثّر", "Retry after failure") : tr("مساعدة إضافية", "Extra help")) : note)
        updatePlan(convID, planMsgID) { pl in
            if let spec = newSpec { pl.agents.append(spec) }
            if let i = pl.steps.firstIndex(where: { $0.id == step.id }) { pl.steps.insert(newStep, at: i + 1) } else { pl.steps.append(newStep) }
            // Steps that relied on the original now rely on the new one.
            for i in pl.steps.indices where pl.steps[i].after.contains(step.key) && pl.steps[i].id != newStep.id {
                if failed { pl.steps[i].after = pl.steps[i].after.map { $0 == step.key ? newKey : $0 } }
                else { pl.steps[i].after.append(newKey) }
            }
        }
    }

    // MARK: Save team

    func saveAutoTeam(convID: UUID, planMsgID: UUID) {
        guard let p = plan(convID, planMsgID), p.savedGroupID == nil else { return }
        var memberIDs: [UUID] = []
        for spec in p.agents {
            var a = spec.asAgent()
            a.id = UUID()
            a.createdAt = Date()
            agents.insert(a, at: 0)
            memberIDs.append(a.id)
        }
        let parallel = p.steps.filter { $0.after.isEmpty }.count > 1
        var g = AgentGroup(name: String(p.summary.isEmpty ? p.goal.prefix(30) : p.summary.prefix(30)))
        g.memberIDs = memberIDs
        g.mode = parallel ? .parallel : .sequential
        g.sharedPrompt = tr("فريق انحفظ من الوضع التلقائي للمهمة: ", "Team saved from Auto mode for: ") + String(p.goal.prefix(200))
        groups.insert(g, at: 0)
        updatePlan(convID, planMsgID) { $0.savedGroupID = g.id }
        save()
        showToast(tr("انحفظ الفريق في الوكلاء ← الفرق ✓", "Team saved to Agents → Teams ✓"))
    }
}
