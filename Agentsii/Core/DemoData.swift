import Foundation

@MainActor
enum DemoData {

    static func starterSkills() -> [Skill] {
        [
            Skill(name: "saudi-copywriter",
                  summary: tr("يكتب إعلانات ومنشورات تسويقية باللهجة السعودية", "Writes Saudi-dialect marketing copy"),
                  instructions: """
                  - Write in natural Saudi dialect, short punchy lines.
                  - Give 3 variants: short (≤ 80 chars), medium, and a thread/caption.
                  - Avoid emojis unless the user asks. No exaggerated claims.
                  - End with a clear call to action.
                  """),
            Skill(name: "code-reviewer",
                  summary: tr("يراجع الكود ويطلع الأخطاء والتحسينات", "Reviews code for bugs and improvements"),
                  instructions: """
                  1. Summarize what the code does in 2 lines.
                  2. List bugs first (severity: high/med/low) with the exact line or snippet.
                  3. Then security issues, then performance, then style.
                  4. Give a corrected snippet for each high-severity bug.
                  """),
            Skill(name: "report-summarizer",
                  summary: tr("يلخّص التقارير والملفات الطويلة بنقاط واضحة", "Summarizes long reports into clear points"),
                  instructions: """
                  - Start with a 3-line executive summary.
                  - Then key numbers in a table.
                  - Then risks and recommended next steps.
                  - Quote the source section for each important claim.
                  """),
        ]
    }

    static func starterAgents(skills: [Skill]) -> [Agent] {
        var researcher = Agent(name: tr("الباحث", "Researcher"))
        researcher.role = tr("يدوّر في الويب ويجيب لك المعلومة بمصادرها", "Researches the web and cites sources")
        researcher.symbol = "globe.desk"
        researcher.tint = 1
        researcher.systemPrompt = tr("""
        أنت باحث دقيق. استخدم بحث الويب وقراءة الصفحات قبل ما تجاوب على أي سؤال يحتاج معلومة حديثة.
        - اكتب الجواب بنقاط مختصرة باللهجة السعودية.
        - حط رابط المصدر جنب كل معلومة مهمة.
        - إذا المصادر متعارضة، وضّح الفرق.
        """, """
        You are a meticulous researcher. Use web search and page reading before answering anything time-sensitive.
        - Answer in concise bullets.
        - Cite the source URL next to each key fact.
        - If sources disagree, say so.
        """)
        researcher.toolIDs = [BuiltinTool.webSearch.rawValue, BuiltinTool.webFetch.rawValue, BuiltinTool.currentTime.rawValue]

        var writer = Agent(name: tr("الكاتب", "Writer"))
        writer.role = tr("يكتب محتوى تسويقي ومنشورات بأسلوب سعودي", "Writes marketing copy in a Saudi voice")
        writer.symbol = "pencil.and.scribble"
        writer.tint = 3
        writer.systemPrompt = tr("أنت كاتب محتوى سعودي محترف. اكتب بأسلوب قريب وواضح بدون مبالغة، وحمّل مهارة saudi-copywriter قبل أي إعلان.",
                                 "You are a professional copywriter. Write clearly without hype; load the saudi-copywriter skill before writing ads.")
        writer.toolIDs = [BuiltinTool.saveMemory.rawValue]
        writer.skillIDs = skills.filter { $0.name == "saudi-copywriter" }.map(\.id)
        writer.temperature = 0.9

        var coder = Agent(name: tr("المبرمج", "Engineer"))
        coder.role = tr("يبني صفحات وأكواد ويراجعها", "Builds and reviews code")
        coder.symbol = "chevron.left.forwardslash.chevron.right"
        coder.tint = 2
        coder.systemPrompt = tr("أنت مهندس برمجيات خبير. اكتب كود نظيف وكامل. إذا طلب المستخدم صفحة، رجّعها كملف HTML واحد كامل داخل ```html عشان يقدر يعاينها.",
                                "You are an expert engineer. Write complete, clean code. For web pages, return one complete ```html file so it can be previewed.")
        coder.toolIDs = [BuiltinTool.webFetch.rawValue, BuiltinTool.calculator.rawValue]
        coder.skillIDs = skills.filter { $0.name == "code-reviewer" }.map(\.id)
        coder.temperature = 0.3

        return [researcher, writer, coder]
    }

    static func seedStarterContent(into store: AppStore) {
        if store.skills.isEmpty { store.skills = starterSkills() }
        if store.agents.isEmpty { store.agents = starterAgents(skills: store.skills) }
        if store.groups.isEmpty, store.agents.count >= 2 {
            var g = AgentGroup(name: tr("فريق الإطلاق", "Launch team"))
            g.sharedPrompt = tr("نشتغل على إطلاق منتج في السعودية. كل واحد يركّز على تخصصه.", "We are launching a product. Each member sticks to their specialty.")
            g.memberIDs = store.agents.prefix(2).map(\.id)
            g.mode = .sequential
            store.groups = [g]
        }
        store.save()
    }

    /// Rich demo state for simulator screenshots (no real keys anywhere).
    static func seed(into store: AppStore) {
        store.providers = []
        store.skills = starterSkills()
        store.agents = starterAgents(skills: store.skills)
        var openai = ProviderAccount(kind: .openai, name: "OpenAI", baseURL: ProviderKind.openai.defaultBaseURL)
        openai.keyHint = "••••a1f3"; openai.models = ["gpt-5.1", "gpt-5-mini"]
        var anthropic = ProviderAccount(kind: .anthropic, name: "Anthropic", baseURL: ProviderKind.anthropic.defaultBaseURL)
        anthropic.keyHint = "••••9c2e"; anthropic.models = ["claude-sonnet-4-5", "claude-opus-4-1"]
        var venice = ProviderAccount(kind: .venice, name: "Venice", baseURL: ProviderKind.venice.defaultBaseURL)
        venice.keyHint = "••••77b0"; venice.models = ["venice-uncensored", "qwen3-235b"]
        store.providers = [anthropic, openai, venice]
        store.settings.defaultModel = ModelRef(providerID: anthropic.id, model: "claude-sonnet-4-5")

        var mcp = MCPServer(name: "DeepWiki", url: "https://mcp.deepwiki.com/mcp")
        mcp.tools = [
            MCPToolInfo(name: "read_wiki_structure", description: "Get a list of documentation topics for a GitHub repository", inputSchema: .emptyObjectSchema),
            MCPToolInfo(name: "read_wiki_contents", description: "View documentation about a GitHub repository", inputSchema: .emptyObjectSchema),
            MCPToolInfo(name: "ask_wiki_question", description: "Ask any question about a GitHub repository", inputSchema: .emptyObjectSchema),
        ]
        mcp.lastStatus = "ok"; mcp.lastCheckedAt = Date()
        store.mcpServers = [mcp]
        if let i = store.agents.firstIndex(where: { $0.tint == 2 }) { store.agents[i].mcpServerIDs = [mcp.id] }

        var g = AgentGroup(name: tr("فريق الإطلاق", "Launch team"))
        g.sharedPrompt = tr("نطلق تطبيق agentsii في السعودية.", "We are launching agentsii in Saudi Arabia.")
        g.memberIDs = store.agents.prefix(2).map(\.id)
        store.groups = [g]

        store.memories = [
            MemoryItem(text: tr("اسمي محمد وأفضّل الردود القصيرة باللهجة السعودية", "My name is Mohammed and I prefer short replies"), approved: true, source: "agentsii"),
            MemoryItem(text: tr("أشتغل على متجر في حراج للمنتجات الشتوية", "I run a winter-products shop on Haraj"), approved: true, source: tr("الباحث", "Researcher")),
            MemoryItem(text: tr("يفضّل الدفع بمدى و Apple Pay", "Prefers mada and Apple Pay"), approved: false, source: tr("الكاتب", "Writer")),
        ]

        let researcher = store.agents[0]
        var c1 = Conversation(title: tr("أفضل دفايات الشتاء للبيع في حراج", "Best winter heaters to sell"), agentID: researcher.id,
                              model: ModelRef(providerID: anthropic.id, model: "claude-sonnet-4-5"))
        var u1 = ChatMessage(role: .user, text: tr("وش أكثر دفاية تنطلب في السعودية هالشتاء؟ وكم سعرها تقريبًا؟", "Which heater sells most in Saudi this winter, and roughly for how much?"))
        u1.createdAt = Date().addingTimeInterval(-300)
        var a1 = ChatMessage(role: .assistant, text: tr("""
        ## الخلاصة
        أكثر شي ينطلب هالشتاء **دفايات الهالوجين** و**الدفايات الزيتية**، وبعدها البطانيات الكهربائية.

        - **هالوجين 1200 واط**: من 119 إلى 183 ريال في نون وأمازون، والطلب عليها عالي بالشمال والقصيم.
        - **دفاية زيت 11 ريشة**: بين 229 و 349 ريال، ومناسبة للغرف الكبيرة.
        - **بطانية كهربائية مزدوجة**: حوالي 149 ريال، وتنباع بسرعة في حراج.

        > نصيحة: اكتب في الإعلان «ضمان سنتين» و«قطع أمان عند الانقلاب»، الناس تسأل عنها كثير.

        ```python
        landed = 62 * 3.75 * 1.15 * 1.15
        print(round(landed))  # 307
        ```
        """, """
        ## Bottom line
        **Halogen heaters** and **oil-filled radiators** lead this winter, followed by electric blankets.

        - **1200 W halogen**: SAR 119–183 on noon and Amazon.
        - **11-fin oil radiator**: SAR 229–349, great for large rooms.
        - **Dual electric blanket**: about SAR 149.

        > Tip: mention the 2-year warranty and tip-over cut-off in your ad.
        """), agentName: researcher.name, agentSymbol: researcher.symbol, agentTint: researcher.tint, model: "claude-sonnet-4-5")
        a1.steps = [
            RunStep(kind: .toolCall, title: tr("بحث الويب", "Web search"), detail: "{\n  \"query\": \"أكثر دفاية مبيعا السعودية 2026\"\n}", output: "1. noon.com …\n2. amazon.sa …", done: true),
            RunStep(kind: .toolCall, title: tr("قراءة صفحة", "Read a web page"), detail: "{\n  \"url\": \"https://www.noon.com/saudi-en/heaters\"\n}", output: "HTTP 200 …", done: true),
        ]
        a1.reasoning = "Looking at current listings on noon and Amazon.sa, then comparing prices…"
        a1.inputTokens = 4210; a1.outputTokens = 386
        c1.messages = [u1, a1]
        c1.updatedAt = Date().addingTimeInterval(-200)

        var c2 = Conversation(title: tr("إعلان تلقرام لـ agentsii", "Telegram ad for agentsii"), groupID: g.id)
        let writer = store.agents[1]
        c2.messages = [
            ChatMessage(role: .user, text: tr("اكتبوا لي إعلان قصير لتطبيق agentsii", "Write a short ad for agentsii")),
            ChatMessage(role: .assistant, text: tr("خطة الفريق:\n\n1. **الباحث**: يطلع أبرز ميزة تفرق عن المنافسين\n2. **الكاتب**: يكتب إعلان قصير بناءً عليها", "Team plan:\n\n1. **Researcher**: find the key differentiator\n2. **Writer**: write a short ad"),
                        agentName: tr("المشرف", "Supervisor"), agentSymbol: "person.crop.circle.badge.checkmark", agentTint: 5, model: "claude-sonnet-4-5",
                        steps: [RunStep(kind: .delegation, title: researcher.name, detail: "", done: true), RunStep(kind: .delegation, title: writer.name, detail: "", done: true)]),
            ChatMessage(role: .assistant, text: tr("فريق وكلاء ذكيين في جوالك، بمفاتيحك أنت. وكلاء، أدوات، مهارات، و MCP.\nحمّل agentsii وخلّ فريقك يشتغل عنك.", "An AI team in your pocket, on your own keys."),
                        agentName: writer.name, agentSymbol: writer.symbol, agentTint: writer.tint, model: "gpt-5.1"),
        ]
        c2.updatedAt = Date().addingTimeInterval(-3600)

        var c3 = Conversation(title: tr("صفحة هبوط بسيطة", "Simple landing page"), agentID: store.agents[2].id)
        c3.messages = [
            ChatMessage(role: .user, text: tr("سوّ لي صفحة هبوط سوداء وذهبي", "Make me a black and gold landing page")),
            ChatMessage(role: .assistant, text: "```html\n<!doctype html><html dir=\"rtl\"><body style=\"background:#0b0b0d;color:#e2b25a;font-family:system-ui;display:grid;place-items:center;height:100vh\"><h1>agentsii</h1></body></html>\n```",
                        agentName: store.agents[2].name, agentSymbol: store.agents[2].symbol, agentTint: 2, model: "gpt-5.1"),
        ]
        c3.updatedAt = Date().addingTimeInterval(-86400)
        store.conversations = [c1, c2, c3]
        store.settings.onboarded = true
        store.settings.totalInputTokens = 48210
        store.settings.totalOutputTokens = 9120
    }

    /// CI live check: real streaming chat against a free, key-less OpenAI-compatible endpoint plus a real MCP server.
    static func prepareLiveTest(into store: AppStore) -> UUID {
        store.isDemo = true
        var p = ProviderAccount(kind: .custom, name: "Pollinations (test)", baseURL: "https://text.pollinations.ai/openai")
        p.models = ["openai"]
        store.providers = [p]
        store.settings.defaultModel = ModelRef(providerID: p.id, model: "openai")
        store.settings.onboarded = true
        let mcp = MCPServer(name: "DeepWiki", url: "https://mcp.deepwiki.com/mcp")
        store.mcpServers = [mcp]
        store.skills = starterSkills()
        store.agents = []
        store.groups = []
        let id = store.newConversation()
        return id
    }
}
