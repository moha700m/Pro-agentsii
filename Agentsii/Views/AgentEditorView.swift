import SwiftUI

struct AgentEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var agent: Agent
    @State private var showModels = false

    private let symbols = ["sparkles", "globe.desk", "pencil.and.scribble", "chevron.left.forwardslash.chevron.right", "chart.line.uptrend.xyaxis",
                           "cart", "briefcase", "graduationcap", "stethoscope", "scalemass", "camera.aperture", "music.note", "megaphone", "shield.lefthalf.filled",
                           "brain.head.profile", "bubble.left.and.bubble.right", "doc.text.magnifyingglass", "hammer"]

    private var isNew: Bool { !store.agents.contains { $0.id == agent.id } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        AgentAvatar(symbol: agent.symbol, tint: agent.tint, size: 56)
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(tr("اسم الوكيل", "Agent name"), text: $agent.name).font(.plex(18, .semibold))
                            TextField(tr("وش دوره؟ (سطر واحد)", "Role (one line)"), text: $agent.role).font(.plex(14))
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(symbols, id: \.self) { s in
                                Button { withAnimation(Motion.snappy) { agent.symbol = s } } label: {
                                    Image(systemName: s).font(.system(size: 16, weight: .medium))
                                        .frame(width: 38, height: 38)
                                        .foregroundStyle(agent.symbol == s ? Palette.onGold : Palette.text)
                                        .background(agent.symbol == s ? Palette.gold : Palette.bgRaised, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                }
                                .buttonStyle(PressableStyle(scale: 0.9))
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    HStack(spacing: 12) {
                        ForEach(0..<Palette.tints.count, id: \.self) { i in
                            Circle().fill(Palette.tints[i]).frame(width: 26, height: 26)
                                .overlay(Circle().strokeBorder(Palette.text, lineWidth: agent.tint == i ? 2 : 0))
                                .onTapGesture { withAnimation(Motion.snappy) { agent.tint = i } }
                                .accessibilityLabel("tint \(i)")
                        }
                    }
                }

                Section(tr("التعليمات (System prompt)", "Instructions (system prompt)")) {
                    TextEditor(text: $agent.systemPrompt)
                        .font(.plex(15))
                        .frame(minHeight: 160)
                }

                Section(tr("النموذج", "Model")) {
                    Button { showModels = true } label: {
                        HStack {
                            Text(agent.model?.model ?? tr("حسب المحادثة / الافتراضي", "Conversation default"))
                                .foregroundStyle(Palette.text)
                            Spacer()
                            Image(systemName: "chevron.forward").foregroundStyle(Palette.faint)
                        }
                    }
                    if agent.model != nil {
                        Button(tr("رجّعه للافتراضي", "Use default"), role: .destructive) { agent.model = nil }
                    }
                    VStack(alignment: .leading) {
                        Text(tr("الإبداع", "Creativity") + String(format: " · %.1f", agent.temperature)).font(.plex(14))
                        Slider(value: $agent.temperature, in: 0...1.2, step: 0.1)
                    }
                }

                Section(tr("الأدوات", "Tools")) {
                    ForEach(BuiltinTool.allCases) { t in
                        Toggle(isOn: Binding(get: { agent.toolIDs.contains(t.rawValue) },
                                             set: { on in if on { agent.toolIDs.append(t.rawValue) } else { agent.toolIDs.removeAll { $0 == t.rawValue } } })) {
                            Label { VStack(alignment: .leading) { Text(t.title).font(.plex(15)); Text(t.subtitle).font(.plex(12)).foregroundStyle(Palette.muted) } }
                                icon: { Image(systemName: t.symbol).foregroundStyle(Palette.gold) }
                        }
                    }
                }

                Section(tr("المهارات", "Skills")) {
                    if store.skills.isEmpty { Text(tr("ما فيه مهارات. أضفها من تبويب الأدوات.", "No skills yet. Add them in Tools.")).font(.plex(13)).foregroundStyle(Palette.muted) }
                    ForEach(store.skills) { s in
                        Toggle(isOn: Binding(get: { agent.skillIDs.contains(s.id) },
                                             set: { on in if on { agent.skillIDs.append(s.id) } else { agent.skillIDs.removeAll { $0 == s.id } } })) {
                            VStack(alignment: .leading) { Text(s.name).font(.plex(15)); Text(s.summary).font(.plex(12)).foregroundStyle(Palette.muted) }
                        }
                    }
                }

                Section(tr("خوادم MCP", "MCP servers")) {
                    if store.mcpServers.isEmpty { Text(tr("ما فيه خوادم. أضفها من تبويب الأدوات.", "No servers yet. Add them in Tools.")).font(.plex(13)).foregroundStyle(Palette.muted) }
                    ForEach(store.mcpServers) { s in
                        Toggle(isOn: Binding(get: { agent.mcpServerIDs.contains(s.id) },
                                             set: { on in if on { agent.mcpServerIDs.append(s.id) } else { agent.mcpServerIDs.removeAll { $0 == s.id } } })) {
                            VStack(alignment: .leading) { Text(s.name).font(.plex(15)); Text("\(s.tools.count) " + tr("أداة", "tools")).font(.plex(12)).foregroundStyle(Palette.muted) }
                        }
                    }
                }

                Section {
                    Toggle(tr("يستخدم الذاكرة المعتمدة", "Uses approved memories"), isOn: $agent.useMemory)
                }

                if !isNew {
                    Section {
                        Button { save(); store.startChat(agentID: agent.id) } label: { Label(tr("احفظ وابدأ محادثة", "Save & start chat"), systemImage: "bubble.left") }
                        Button(role: .destructive) { store.deleteAgent(agent.id); dismiss() } label: { Label(tr("احذف الوكيل", "Delete agent"), systemImage: "trash") }
                    }
                }
            }
            .font(.plex(15))
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(isNew ? tr("وكيل جديد", "New agent") : agent.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("حفظ", "Save")) { save() }.disabled(agent.name.trimmed.isEmpty).fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showModels) {
                ModelPickerView(selection: agent.model) { agent.model = $0 }
            }
        }
    }

    private func save() {
        agent.name = agent.name.trimmed
        store.upsertAgent(agent)
        dismiss()
    }
}

struct GroupEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var group: AgentGroup
    @State private var showModels = false

    private var isNew: Bool { !store.groups.contains { $0.id == group.id } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(tr("اسم الفريق", "Team name"), text: $group.name).font(.plex(18, .semibold))
                }
                Section(tr("تعليمات مشتركة للفريق", "Shared team instructions")) {
                    TextEditor(text: $group.sharedPrompt).font(.plex(15)).frame(minHeight: 100)
                }
                Section(tr("طريقة الشغل", "Collaboration mode")) {
                    Picker(tr("الطريقة", "Mode"), selection: $group.mode) {
                        ForEach(GroupMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Text(tr("المشرف يقسم طلبك على الأعضاء ويجمع الخلاصة. تقدر تكلم عضو مباشرة بكتابة @اسمه.",
                            "The supervisor splits your request and merges the result. Mention a member with @name to talk to them directly."))
                        .font(.plex(12)).foregroundStyle(Palette.muted)
                }
                Section(tr("الأعضاء", "Members")) {
                    ForEach(store.activeAgents) { a in
                        Button {
                            if group.memberIDs.contains(a.id) { group.memberIDs.removeAll { $0 == a.id } } else { group.memberIDs.append(a.id) }
                        } label: {
                            HStack(spacing: 12) {
                                AgentAvatar(symbol: a.symbol, tint: a.tint, size: 32)
                                Text(a.name).foregroundStyle(Palette.text)
                                Spacer()
                                Image(systemName: group.memberIDs.contains(a.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(group.memberIDs.contains(a.id) ? Palette.gold : Palette.faint)
                            }
                        }
                    }
                }
                Section(tr("نموذج المشرف", "Supervisor model")) {
                    Button { showModels = true } label: {
                        HStack {
                            Text(group.supervisorModel?.model ?? tr("حسب المحادثة / الافتراضي", "Conversation default")).foregroundStyle(Palette.text)
                            Spacer()
                            Image(systemName: "chevron.forward").foregroundStyle(Palette.faint)
                        }
                    }
                }
                if !isNew {
                    Section {
                        Button(role: .destructive) { store.deleteGroup(group.id); dismiss() } label: { Label(tr("احذف الفريق", "Delete team"), systemImage: "trash") }
                    }
                }
            }
            .font(.plex(15))
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(isNew ? tr("فريق جديد", "New team") : group.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("حفظ", "Save")) { store.upsertGroup(group); dismiss() }
                        .disabled(group.name.trimmed.isEmpty || group.memberIDs.isEmpty)
                        .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showModels) { ModelPickerView(selection: group.supervisorModel) { group.supervisorModel = $0 } }
        }
    }
}
