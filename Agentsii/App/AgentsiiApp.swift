import SwiftUI

@main
struct AgentsiiApp: App {
    @State private var store: AppStore

    init() {
        Appearance.configure()
        _store = State(initialValue: AppStore.bootstrap())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .top) {
            if store.settings.onboarded {
                MainTabs()
                    .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
            if let toast = store.toast {
                ToastView(text: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .animation(Motion.soft, value: store.settings.onboarded)
        .animation(Motion.snappy, value: store.toast)
        .id(store.settings.language)
        .environment(\.layoutDirection, store.settings.language == .ar ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: store.settings.language == .ar ? "ar" : "en"))
        .preferredColorScheme(colorScheme)
        .font(.plex(16))
        .foregroundStyle(Palette.text)
        .tint(Palette.gold)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { store.saveNow() }
        }
        .task { await LiveTest.runIfRequested(store) }
    }

    private var colorScheme: ColorScheme? {
        switch store.settings.theme {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

struct MainTabs: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.selectedTab) {
            ChatListView()
                .tabItem { Label(tr("المحادثات", "Chats"), systemImage: "bubble.left.and.text.bubble.right") }
                .tag(AppTab.chats)
            AgentsView()
                .tabItem { Label(tr("الوكلاء", "Agents"), systemImage: "person.3.sequence") }
                .tag(AppTab.agents)
            ToolsHubView()
                .tabItem { Label(tr("الأدوات", "Tools"), systemImage: "wrench.and.screwdriver") }
                .tag(AppTab.tools)
            SettingsView()
                .tabItem { Label(tr("الإعدادات", "Settings"), systemImage: "gearshape") }
                .tag(AppTab.settings)
                .badge(store.pendingMemoryCount)
        }
        .onAppear(perform: applyLaunchScreen)
    }

    private func applyLaunchScreen() {
        guard let screen = store.launchScreen else { return }
        switch screen {
        case "agents", "agentEditor", "group", "builder": store.selectedTab = .agents
        case "tools", "mcp", "skill": store.selectedTab = .tools
        case "settings", "providers", "memory", "addProvider": store.selectedTab = .settings
        case "chat", "groupChat", "artifact", "models":
            store.selectedTab = .chats
            let idx = screen == "groupChat" ? 1 : (screen == "artifact" ? 2 : 0)
            if store.conversations.indices.contains(idx) { store.openConversationID = store.conversations[idx].id }
        default: store.selectedTab = .chats
        }
    }
}

/// Simulator-only end-to-end check driven by launch arguments (used by CI screenshots).
@MainActor
enum LiveTest {
    static func runIfRequested(_ store: AppStore) async {
        guard UserDefaults.standard.bool(forKey: "liveTest") else { return }
        let groupMode = UserDefaults.standard.string(forKey: "liveMode") == "group"
        var convID = DemoData.prepareLiveTest(into: store)
        if groupMode {
            var analyst = Agent(name: "المحلل")
            analyst.role = "يحلل الفكرة ويطلع أقوى ميزة"
            analyst.systemPrompt = "أنت محلل منتجات. جاوب بثلاث نقاط قصيرة فقط."
            analyst.toolIDs = []
            analyst.tint = 1
            analyst.symbol = "chart.line.uptrend.xyaxis"
            var writer = Agent(name: "الكاتب")
            writer.role = "يكتب إعلان قصير باللهجة السعودية"
            writer.systemPrompt = "أنت كاتب إعلانات سعودي. اكتب سطرين فقط بدون إيموجي."
            writer.toolIDs = []
            writer.tint = 3
            writer.symbol = "pencil.and.scribble"
            store.agents = [analyst, writer]
            let g = AgentGroup(name: "فريق الإطلاق", sharedPrompt: "نطلق تطبيق agentsii", memberIDs: [analyst.id, writer.id], mode: .sequential)
            store.groups = [g]
            store.conversations.removeAll()
            convID = store.newConversation(groupID: g.id)
        }
        if let server = store.mcpServers.first { await store.refreshMCPTools(server.id) }
        store.selectedTab = .chats
        store.openConversationID = convID
        try? await Task.sleep(nanoseconds: 800_000_000)
        let prompt = groupMode ? "اكتبوا لي إعلان قصير لتطبيق agentsii (وكلاء ذكاء اصطناعي بمفاتيحك أنت)" : UserDefaults.standard.string(forKey: "livePrompt")
            ?? "كم الساعة الحين في الرياض؟ استخدم أداة الوقت، وبعدها احسب 1250*3.75 بالحاسبة، وجاوب بسطرين باللهجة السعودية."
        store.send(prompt, in: convID)
        // Wait for the run to finish, then dump the transcript so CI can assert on it.
        for _ in 0..<(groupMode ? 420 : 180) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !store.running.contains(convID) { break }
        }
        let conv = store.conversations.first { $0.id == convID }
        let dump: [String: Any] = [
            "mcpTools": store.mcpServers.first?.tools.count ?? 0,
            "mcpStatus": store.mcpServers.first?.lastStatus ?? "",
            "messages": (conv?.messages ?? []).map { m in
                ["role": m.role.rawValue, "agent": m.agentName ?? "", "text": m.text, "isError": m.isError,
                 "steps": m.steps.map { ["title": $0.title, "detail": $0.detail, "output": String($0.output.prefix(300)), "done": $0.done] as [String: Any] }] as [String: Any]
            },
        ]
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(groupMode ? "livetest-group.json" : "livetest.json")
        try? JSON.data(dump).write(to: url)
    }
}
