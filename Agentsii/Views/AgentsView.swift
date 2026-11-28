import SwiftUI

struct AgentsView: View {
    @Environment(AppStore.self) private var store
    @State private var segment = 0
    @State private var editingAgent: Agent?
    @State private var editingGroup: AgentGroup?
    @State private var showBuilder = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("", selection: $segment) {
                            Text(tr("الوكلاء", "Agents")).tag(0)
                            Text(tr("الفرق", "Teams")).tag(1)
                        }
                        .pickerStyle(.segmented)

                        if segment == 0 { agentsGrid } else { groupsList }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(tr("الوكلاء", "Agents"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showBuilder = true } label: { Label(tr("ابنِ وكيل بالوصف", "Build from a description"), systemImage: "wand.and.stars") }
                        Button { editingAgent = Agent(name: "") } label: { Label(tr("وكيل جديد", "New agent"), systemImage: "person.crop.circle.badge.plus") }
                        Button { editingGroup = AgentGroup(name: "") } label: { Label(tr("فريق جديد", "New team"), systemImage: "person.3") }
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("إضافة", "Add"))
                }
            }
            .sheet(item: $editingAgent) { a in AgentEditorView(agent: a) }
            .sheet(item: $editingGroup) { g in GroupEditorView(group: g) }
            .sheet(isPresented: $showBuilder) {
                AgentBuilderView { draft in
                    showBuilder = false
                    Task { try? await Task.sleep(nanoseconds: 450_000_000); editingAgent = draft }
                }
                .presentationDetents([.medium, .large])
            }
            .onAppear(perform: applyLaunch)
        }
    }

    private func applyLaunch() {
        switch store.launchScreen ?? "" {
        case "agentEditor": store.launchScreen = nil; editingAgent = store.agents.first
        case "group": store.launchScreen = nil; segment = 1; editingGroup = store.groups.first
        case "builder": store.launchScreen = nil; showBuilder = true
        default: break
        }
    }

    private var agentsGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { showBuilder = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Palette.onGold)
                        .frame(width: 40, height: 40)
                        .background(LinearGradient(colors: [Palette.gold, Palette.goldDeep], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("ابنِ وكيل بالوصف", "Build an agent from a description")).font(.plex(16, .semibold)).foregroundStyle(Palette.text)
                        Text(tr("قل لي وش تبيه يسوي، وأنا أجهّز تعليماته وأدواته", "Describe it and I'll draft its prompt and tools")).font(.plex(13)).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").foregroundStyle(Palette.faint)
                }
                .card(radius: 18, padding: 14)
            }
            .buttonStyle(PressableStyle())

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(store.activeAgents) { a in
                    AgentCard(agent: a)
                        .contextMenu {
                            Button { store.startChat(agentID: a.id) } label: { Label(tr("ابدأ محادثة", "Start chat"), systemImage: "bubble.left") }
                            Button { editingAgent = a } label: { Label(tr("تعديل", "Edit"), systemImage: "pencil") }
                            Button { store.duplicateAgent(a) } label: { Label(tr("نسخ الوكيل", "Duplicate"), systemImage: "plus.square.on.square") }
                            Button { var x = a; x.archived = true; store.upsertAgent(x) } label: { Label(tr("أرشفة", "Archive"), systemImage: "archivebox") }
                            Button(role: .destructive) { store.deleteAgent(a.id) } label: { Label(tr("حذف", "Delete"), systemImage: "trash") }
                        }
                        .onTapGesture { editingAgent = a }
                }
            }
            let archived = store.agents.filter(\.archived)
            if !archived.isEmpty {
                SectionTitle(tr("المؤرشفة", "Archived")).padding(.top, 8)
                ForEach(archived) { a in
                    HStack {
                        AgentAvatar(symbol: a.symbol, tint: a.tint, size: 30)
                        Text(a.name).font(.plex(15))
                        Spacer()
                        Button(tr("رجّعه", "Restore")) { var x = a; x.archived = false; store.upsertAgent(x) }
                            .font(.plex(13, .semibold))
                    }
                    .card(radius: 14, padding: 10)
                }
            }
        }
    }

    private var groupsList: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.groups.isEmpty {
                Text(tr("سوّ فريق من وكيلين أو أكثر، والمشرف يوزّع الشغل بينهم", "Create a team of two or more agents; a supervisor splits the work"))
                    .font(.plex(15)).foregroundStyle(Palette.muted)
                    .card()
            }
            ForEach(store.groups) { g in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        AgentAvatar(symbol: "person.3.fill", tint: 5, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.name).font(.plex(17, .semibold))
                            Text(g.mode.short + " · " + "\(g.memberIDs.count) " + tr("أعضاء", "members")).font(.plex(13)).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Button { editingGroup = g } label: { Image(systemName: "slider.horizontal.3") }
                            .buttonStyle(GhostButtonStyle())
                            .accessibilityLabel(tr("تعديل", "Edit"))
                    }
                    HStack(spacing: -8) {
                        ForEach(g.memberIDs.compactMap { store.agent($0) }) { a in
                            AgentAvatar(symbol: a.symbol, tint: a.tint, size: 30)
                                .background(Palette.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    if !g.sharedPrompt.isEmpty {
                        Text(g.sharedPrompt).font(.plex(14)).foregroundStyle(Palette.muted).lineLimit(2)
                    }
                    Button { store.startChat(groupID: g.id) } label: {
                        Label(tr("شغّل الفريق", "Run the team"), systemImage: "play.fill")
                    }
                    .buttonStyle(GoldButtonStyle(compact: true))
                }
                .card()
            }
        }
    }
}

struct AgentCard: View {
    @Environment(AppStore.self) private var store
    var agent: Agent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AgentAvatar(symbol: agent.symbol, tint: agent.tint, size: 42)
                Spacer()
                Button { store.startChat(agentID: agent.id) } label: {
                    Image(systemName: "bubble.left.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.gold)
                        .frame(width: 32, height: 32)
                        .background(Palette.gold.opacity(0.12), in: Circle())
                }
                .buttonStyle(PressableStyle(scale: 0.9))
                .accessibilityLabel(tr("ابدأ محادثة", "Start chat"))
            }
            Text(agent.name).font(.plex(16, .semibold)).lineLimit(1)
            Text(agent.role.isEmpty ? agent.systemPrompt : agent.role)
                .font(.plex(13)).foregroundStyle(Palette.muted).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
            HStack(spacing: 6) {
                Pill(text: "\(agent.toolIDs.count + agent.mcpServerIDs.count)", symbol: "wrench.adjustable")
                if !agent.skillIDs.isEmpty { Pill(text: "\(agent.skillIDs.count)", symbol: "book.closed") }
                if let m = agent.model { Pill(text: m.model, symbol: "cpu") }
            }
        }
        .card(radius: 20, padding: 14)
        .contentShape(Rectangle())
    }
}

// MARK: - Agent builder

struct AgentBuilderView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onDraft: (Agent) -> Void
    @State private var text = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("وصف الوكيل", "Describe your teammate")).font(.plex(20, .bold))
                    Text(tr("مثال: وكيل يرد على عملاء متجري في حراج بأسلوب محترم، ويحسب السعر مع الشحن.", "e.g. An agent that answers my shop's customers politely and calculates prices with shipping."))
                        .font(.plex(14)).foregroundStyle(Palette.muted)
                    TextEditor(text: $text)
                        .font(.plex(16))
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 140)
                        .padding(10)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 0.75))
                    if let error { Text(error).font(.plex(13)).foregroundStyle(Palette.danger) }
                    Button {
                        Task { await build() }
                    } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(Palette.onGold) }
                            Text(busy ? tr("يجهّز…", "Drafting…") : tr("جهّزه لي", "Draft it"))
                        }
                    }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(busy || text.trimmed.isEmpty)
                    Spacer()
                }
                .padding(20)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("إلغاء", "Cancel")) { dismiss() } } }
        }
    }

    private func build() async {
        busy = true; error = nil
        do {
            let draft = try await store.buildAgentDraft(from: text)
            busy = false
            onDraft(draft)
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }
}
