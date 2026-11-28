import SwiftUI

struct ToolsHubView: View {
    @Environment(AppStore.self) private var store
    @State private var editingSkill: Skill?
    @State private var editingServer: MCPServer?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        mcpSection
                        skillsSection
                        builtinSection
                    }
                    .padding(16)
                }
            }
            .navigationTitle(tr("الأدوات", "Tools"))
            .sheet(item: $editingSkill) { s in SkillEditorView(skill: s) }
            .sheet(item: $editingServer) { s in MCPServerEditorView(server: s) }
            .onAppear {
                switch store.launchScreen ?? "" {
                case "mcp": store.launchScreen = nil; editingServer = store.mcpServers.first
                case "skill": store.launchScreen = nil; editingSkill = store.skills.first
                default: break
                }
            }
        }
    }

    // MARK: MCP

    private var mcpSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(tr("خوادم MCP", "MCP servers"), trailing: AnyView(
                Button { editingServer = MCPServer(name: "", url: "") } label: { Label(tr("أضف", "Add"), systemImage: "plus").font(.plex(13, .semibold)) }
            ))
            if store.mcpServers.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("وصّل خوادم MCP بعيدة (Streamable HTTP) عشان وكلاءك يستخدمون أدواتها.", "Connect remote MCP servers (Streamable HTTP) so your agents can use their tools."))
                        .font(.plex(14)).foregroundStyle(Palette.muted)
                    Button {
                        let s = MCPServer(name: "DeepWiki", url: "https://mcp.deepwiki.com/mcp")
                        store.saveMCPServer(s, token: nil)
                        Task { await store.refreshMCPTools(s.id) }
                    } label: { Label(tr("جرّب DeepWiki (مجاني بدون مفتاح)", "Try DeepWiki (free, no key)"), systemImage: "bolt.horizontal") }
                    .buttonStyle(GhostButtonStyle())
                }
                .card()
            }
            ForEach(store.mcpServers) { s in
                Button { editingServer = s } label: { MCPServerRow(server: s) }
                    .buttonStyle(PressableStyle())
            }
        }
    }

    // MARK: Skills

    private var skillsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(tr("المهارات", "Skills"), trailing: AnyView(
                Button { editingSkill = Skill(name: "", summary: "", instructions: "") } label: { Label(tr("أضف", "Add"), systemImage: "plus").font(.plex(13, .semibold)) }
            ))
            Text(tr("المهارة تعليمات جاهزة. الوكيل يشوف اسمها ووصفها، ويحمّلها كاملة لما يحتاجها.",
                    "A skill is a reusable playbook. Agents see its name and summary and load the full instructions only when needed."))
                .font(.plex(13)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
            ForEach(store.skills) { s in
                Button { editingSkill = s } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "book.closed.fill")
                            .foregroundStyle(Palette.gold)
                            .frame(width: 36, height: 36)
                            .background(Palette.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).font(.plex(15, .semibold)).foregroundStyle(Palette.text).environment(\.layoutDirection, .leftToRight)
                            Text(s.summary).font(.plex(13)).foregroundStyle(Palette.muted).lineLimit(2)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(get: { s.enabled }, set: { v in var x = s; x.enabled = v; store.upsertSkill(x) }))
                            .labelsHidden()
                    }
                    .card(radius: 16, padding: 12)
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    // MARK: Built-ins

    private var builtinSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(tr("الأدوات المدمجة (للمساعد العام)", "Built-in tools (general assistant)"))
            VStack(spacing: 0) {
                ForEach(BuiltinTool.allCases) { t in
                    HStack(spacing: 12) {
                        Image(systemName: t.symbol).foregroundStyle(Palette.gold).frame(width: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.title).font(.plex(15, .medium))
                            Text(t.subtitle).font(.plex(12)).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(get: { store.settings.defaultToolIDs.contains(t.rawValue) },
                                                 set: { on in
                                                     if on { store.settings.defaultToolIDs.append(t.rawValue) } else { store.settings.defaultToolIDs.removeAll { $0 == t.rawValue } }
                                                     store.save()
                                                 }))
                            .labelsHidden()
                    }
                    .padding(.vertical, 10)
                    if t != BuiltinTool.allCases.last { Divider().overlay(Palette.stroke) }
                }
            }
            .card(radius: 18, padding: 14)
        }
    }
}

struct MCPServerRow: View {
    var server: MCPServer
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .foregroundStyle(Palette.tint(1))
                .frame(width: 36, height: 36)
                .background(Palette.tint(1).opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(server.name).font(.plex(15, .semibold)).foregroundStyle(Palette.text)
                    Circle().fill(server.lastStatus == "ok" ? Palette.success : (server.lastStatus.isEmpty ? Palette.faint : Palette.danger)).frame(width: 7, height: 7)
                }
                Text(server.url).font(.plex(12)).foregroundStyle(Palette.muted).lineLimit(1).environment(\.layoutDirection, .leftToRight)
            }
            Spacer()
            Pill(text: "\(server.tools.count) " + tr("أداة", "tools"), symbol: "wrench.adjustable", tint: Palette.gold)
        }
        .card(radius: 16, padding: 12)
        .opacity(server.enabled ? 1 : 0.55)
    }
}

struct MCPServerEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var server: MCPServer
    @State private var token = ""
    @State private var tokenTouched = false
    @State private var testing = false

    private var isNew: Bool { !store.mcpServers.contains { $0.id == server.id } }
    private var live: MCPServer { store.mcpServers.first { $0.id == server.id } ?? server }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(tr("الاسم", "Name"), text: $server.name)
                    TextField("https://example.com/mcp", text: $server.url)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .environment(\.layoutDirection, .leftToRight)
                    SecureField(server.hasToken ? tr("التوكن محفوظ (اكتب جديد لتغييره)", "Token saved (type to replace)") : tr("توكن Bearer (اختياري)", "Bearer token (optional)"), text: $token)
                        .onChange(of: token) { _, _ in tokenTouched = true }
                    Toggle(tr("مفعّل", "Enabled"), isOn: $server.enabled)
                } footer: {
                    Text(tr("يدعم MCP عن بعد عبر Streamable HTTP. التوكن ينحفظ في Keychain.", "Supports remote MCP over Streamable HTTP. Tokens are stored in the Keychain."))
                }

                Section {
                    Button {
                        Task { await test() }
                    } label: {
                        HStack {
                            if testing { ProgressView() }
                            Text(testing ? tr("يتصل…", "Connecting…") : tr("احفظ واختبر الاتصال", "Save & test connection"))
                        }
                    }
                    .disabled(testing || server.url.trimmed.isEmpty)
                    if !live.lastStatus.isEmpty {
                        Label(live.lastStatus == "ok" ? tr("متصل ✓", "Connected ✓") : live.lastStatus,
                              systemImage: live.lastStatus == "ok" ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(live.lastStatus == "ok" ? Palette.success : Palette.danger)
                            .font(.plex(13))
                    }
                }

                if !live.tools.isEmpty {
                    Section(tr("الأدوات المتاحة", "Available tools") + " (\(live.tools.count))") {
                        ForEach(live.tools) { t in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.name).font(.system(size: 14, weight: .semibold, design: .monospaced)).environment(\.layoutDirection, .leftToRight)
                                Text(t.description).font(.plex(12)).foregroundStyle(Palette.muted).lineLimit(3)
                            }
                        }
                    }
                }

                if !isNew {
                    Section {
                        Button(role: .destructive) { store.deleteMCPServer(server.id); dismiss() } label: { Label(tr("احذف الخادم", "Delete server"), systemImage: "trash") }
                    }
                }
            }
            .font(.plex(15))
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(isNew ? tr("خادم MCP جديد", "New MCP server") : server.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("إغلاق", "Close")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("حفظ", "Save")) { persist(); dismiss() }
                        .disabled(server.url.trimmed.isEmpty)
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func persist() {
        if server.name.trimmed.isEmpty { server.name = URL(string: server.url)?.host ?? "MCP" }
        server.tools = live.tools
        server.lastStatus = live.lastStatus
        if tokenTouched { server.hasToken = !token.trimmed.isEmpty }
        store.saveMCPServer(server, token: tokenTouched ? token : nil)
        tokenTouched = false
    }

    private func test() async {
        testing = true
        persist()
        await store.refreshMCPTools(server.id)
        testing = false
        UINotificationFeedbackGenerator().notificationOccurred(live.lastStatus == "ok" ? .success : .error)
    }
}

struct SkillEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var skill: Skill
    private var isNew: Bool { !store.skills.contains { $0.id == skill.id } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(tr("اسم المهارة (بالإنجليزي أفضل)", "Skill id (e.g. sales-replies)"), text: $skill.name)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField(tr("وصف قصير: متى يستخدمها الوكيل؟", "Short summary: when should agents use it?"), text: $skill.summary, axis: .vertical)
                    Toggle(tr("مفعّلة", "Enabled"), isOn: $skill.enabled)
                }
                Section(tr("التعليمات الكاملة (Markdown)", "Full instructions (Markdown)")) {
                    TextEditor(text: $skill.instructions)
                        .font(.system(size: 14, design: .monospaced))
                        .frame(minHeight: 220)
                        .environment(\.layoutDirection, skill.instructions.startsRTL ? .rightToLeft : .leftToRight)
                }
                if !isNew {
                    Section { Button(role: .destructive) { store.deleteSkill(skill.id); dismiss() } label: { Label(tr("احذف المهارة", "Delete skill"), systemImage: "trash") } }
                }
            }
            .font(.plex(15))
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(isNew ? tr("مهارة جديدة", "New skill") : skill.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("حفظ", "Save")) { store.upsertSkill(skill); dismiss() }
                        .disabled(skill.name.trimmed.isEmpty || skill.instructions.trimmed.isEmpty)
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
