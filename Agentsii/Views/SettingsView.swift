import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var path: [String] = []
    @State private var confirmWipe = false
    @State private var showModels = false

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    NavigationLink(value: "providers") {
                        settingRow("key.horizontal.fill", tr("المزوّدين والمفاتيح", "Providers & keys"),
                                   store.providers.isEmpty ? tr("أضف مفتاحك", "Add your key") : "\(store.providers.count)")
                    }
                    Button { showModels = true } label: {
                        settingRow("cpu", tr("النموذج الافتراضي", "Default model"), store.settings.defaultModel?.model ?? "—")
                    }
                    NavigationLink(value: "memory") {
                        settingRow("brain.head.profile", tr("الذاكرة", "Memory"),
                                   store.pendingMemoryCount > 0 ? "\(store.pendingMemoryCount) " + tr("تنتظر موافقتك", "pending") : "\(store.memories.count)")
                    }
                }

                Section {
                    Toggle(isOn: Binding(get: { store.settings.autoStartEnabled }, set: { store.settings.autoStart = $0; store.save() })) {
                        settingLabel("play.circle", tr("ابدأ الفريق على طول بدون تأكيد", "Start the team without asking"))
                    }
                    Stepper(value: Binding(get: { store.settings.maxAutoAgents }, set: { store.settings.autoMaxAgents = $0; store.save() }), in: 1...6) {
                        settingRow("person.3", tr("أقصى عدد وكلاء", "Max agents"), "\(store.settings.maxAutoAgents)")
                    }
                    Stepper(value: Binding(get: { store.settings.maxAutoSteps }, set: { store.settings.autoMaxSteps = $0; store.save() }), in: 1...8) {
                        settingRow("list.number", tr("أقصى عدد خطوات", "Max steps"), "\(store.settings.maxAutoSteps)")
                    }
                } header: {
                    Text(tr("الوضع التلقائي", "Auto mode"))
                } footer: {
                    Text(tr("المنسّق يقرأ مهمتك ويكوّن لها فريق. الحدود تتحكم بالتكلفة، وتشوف تقدير التوكنات قبل ما تبدأ.",
                            "The orchestrator reads your task and builds a team. Limits keep cost in check; you see a token estimate before starting."))
                        .font(.plex(12))
                }

                Section(tr("المظهر واللغة", "Look & language")) {
                    Picker(selection: Binding(get: { store.settings.language }, set: { store.setLanguage($0) })) {
                        ForEach(Lang.allCases) { Text($0.title).tag($0) }
                    } label: { settingLabel("globe", tr("اللغة", "Language")) }
                    Picker(selection: Binding(get: { store.settings.theme }, set: { store.settings.theme = $0; store.save() })) {
                        ForEach(ThemeChoice.allCases) { Text($0.title).tag($0) }
                    } label: { settingLabel("circle.lefthalf.filled", tr("المظهر", "Theme")) }
                }

                Section(tr("الوكلاء والأدوات", "Agents & tools")) {
                    Stepper(value: Binding(get: { store.settings.maxToolRounds }, set: { store.settings.maxToolRounds = $0; store.save() }), in: 1...12) {
                        settingRow("arrow.triangle.2.circlepath", tr("أقصى جولات أدوات", "Max tool rounds"), "\(store.settings.maxToolRounds)")
                    }
                    Toggle(isOn: Binding(get: { store.settings.autoApproveMemory }, set: { store.settings.autoApproveMemory = $0; store.save() })) {
                        settingLabel("checkmark.shield", tr("اعتمد الذكريات تلقائيًا", "Auto-approve memories"))
                    }
                }

                Section(tr("الاستهلاك", "Usage")) {
                    settingRow("arrow.up.circle", tr("توكنات مُدخلة", "Input tokens"), store.settings.totalInputTokens.formatted())
                    settingRow("arrow.down.circle", tr("توكنات مُخرجة", "Output tokens"), store.settings.totalOutputTokens.formatted())
                    Text(tr("الفاتورة من المزوّد نفسه على مفتاحك. الأرقام تقريبية حسب ما يرجّعه المزوّد.",
                            "Billing happens at your provider on your key. Numbers are as reported by the provider."))
                        .font(.plex(12)).foregroundStyle(Palette.muted)
                }

                Section(tr("الخصوصية", "Privacy")) {
                    Label(tr("المفاتيح في Keychain على جهازك فقط", "Keys live only in this device's Keychain"), systemImage: "lock.shield")
                    Label(tr("المحادثات محفوظة على جهازك ومشفّرة بحماية iOS", "Chats are stored on-device with iOS data protection"), systemImage: "iphone.gen3")
                    Label(tr("ما فيه سيرفر وسيط، الطلب يروح للمزوّد مباشرة", "No middle server; requests go straight to your provider"), systemImage: "arrow.left.arrow.right")
                }
                .font(.plex(14))

                Section {
                    Button(role: .destructive) { confirmWipe = true } label: { Label(tr("امسح كل البيانات والمفاتيح", "Erase all data & keys"), systemImage: "trash") }
                } footer: {
                    Text("agentsii 1.0 · © moha700m").font(.plex(12)).frame(maxWidth: .infinity).padding(.top, 8)
                }
            }
            .font(.plex(15))
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(tr("الإعدادات", "Settings"))
            .navigationDestination(for: String.self) { key in
                switch key {
                case "providers": ProvidersView()
                case "memory": MemoryView()
                default: EmptyView()
                }
            }
            .confirmationDialog(tr("أكيد؟ بينمسح كل شي وما يرجع.", "Are you sure? This can't be undone."), isPresented: $confirmWipe, titleVisibility: .visible) {
                Button(tr("امسح الكل", "Erase everything"), role: .destructive) { store.wipeEverything() }
            }
            .sheet(isPresented: $showModels) {
                ModelPickerView(selection: store.settings.defaultModel) { store.settings.defaultModel = $0; store.save() }
            }
            .onAppear(perform: applyLaunch)
            .onChange(of: store.launchScreen) { _, _ in applyLaunch() }
        }
    }

    private func applyLaunch() {
        switch store.launchScreen ?? "" {
        case "providers", "addProvider": path = ["providers"]
        case "memory": store.launchScreen = nil; path = ["memory"]
        default: break
        }
    }

    private func settingLabel(_ symbol: String, _ title: String) -> some View {
        Label { Text(title).font(.plex(15)) } icon: { Image(systemName: symbol).foregroundStyle(Palette.gold) }
    }

    private func settingRow(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack {
            settingLabel(symbol, title).foregroundStyle(Palette.text)
            Spacer()
            Text(value).font(.plex(14)).foregroundStyle(Palette.muted).lineLimit(1)
        }
    }
}

// MARK: - Providers

struct ProvidersView: View {
    @Environment(AppStore.self) private var store
    @State private var adding = false
    @State private var rotating: ProviderAccount?
    @State private var newKey = ""
    @State private var refreshing: UUID?
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                ForEach(store.providers) { p in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: p.kind.symbol)
                                .foregroundStyle(Palette.gold)
                                .frame(width: 36, height: 36)
                                .background(Palette.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.plex(16, .semibold))
                                Text(p.keyHint.isEmpty ? tr("بدون مفتاح", "No key") : p.keyHint)
                                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.muted)
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                            Spacer()
                            if refreshing == p.id { ProgressView() } else { Pill(text: "\(p.models.count)", symbol: "cpu", tint: Palette.gold) }
                        }
                        HStack(spacing: 8) {
                            Button(tr("حدّث النماذج", "Refresh models")) { Task { await refresh(p.id) } }
                            Button(tr("غيّر المفتاح", "Rotate key")) { newKey = ""; rotating = p }
                        }
                        .buttonStyle(GhostButtonStyle())
                        .font(.plex(13))
                    }
                    .padding(.vertical, 4)
                    .swipeActions {
                        Button(role: .destructive) { store.deleteProvider(p.id) } label: { Label(tr("حذف", "Delete"), systemImage: "trash") }
                    }
                }
                Button { adding = true } label: { Label(tr("أضف مزوّد", "Add provider"), systemImage: "plus.circle.fill").font(.plex(15, .semibold)) }
            } footer: {
                Text(tr("كل مشترك يحط مفتاحه. ينحفظ في Keychain ويطلع منه آخر ٤ حروف بس. اسحب لليسار للحذف.",
                        "Bring your own key. It's stored in the Keychain; only the last 4 characters are shown. Swipe to delete."))
            }
            if let error {
                Section { Text(error).font(.plex(13)).foregroundStyle(Palette.danger) }
            }
        }
        .font(.plex(15))
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle(tr("المزوّدين", "Providers"))
        .sheet(isPresented: $adding) { AddProviderView() }
        .alert(tr("مفتاح جديد", "New key"), isPresented: Binding(get: { rotating != nil }, set: { if !$0 { rotating = nil } })) {
            SecureField("key", text: $newKey)
            Button(tr("حفظ", "Save")) {
                if let p = rotating, !newKey.trimmed.isEmpty {
                    store.rotateKey(p.id, key: newKey)
                    Task { await refresh(p.id) }
                }
                newKey = ""; rotating = nil
            }
            Button(tr("إلغاء", "Cancel"), role: .cancel) { rotating = nil }
        }
        .onAppear {
            if store.launchScreen == "addProvider" { adding = true }
            store.launchScreen = nil
        }
    }

    private func refresh(_ id: UUID) async {
        refreshing = id; error = nil
        do { try await store.refreshModels(id) } catch { self.error = error.localizedDescription }
        refreshing = nil
    }
}

struct AddProviderView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var kind: ProviderKind = .openai
    @State private var name = ""
    @State private var baseURL = ProviderKind.openai.defaultBaseURL
    @State private var key = ""
    @State private var busy = false
    @State private var error: String?

    private let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("المزوّد", "Provider")) {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(ProviderKind.allCases) { k in
                            Button {
                                withAnimation(Motion.snappy) {
                                    kind = k
                                    baseURL = k.defaultBaseURL
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: k.symbol).font(.system(size: 18, weight: .semibold))
                                    Text(k == .custom ? tr("مخصص", "Custom") : k.displayName).font(.plex(11, .medium)).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity, minHeight: 64)
                                .foregroundStyle(kind == k ? Palette.onGold : Palette.text)
                                .background(kind == k ? Palette.gold : Palette.bgRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    TextField(tr("اسم يميّزه (اختياري)", "Label (optional)"), text: $name)
                    TextField(tr("رابط الـ API", "API base URL"), text: $baseURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .environment(\.layoutDirection, .leftToRight)
                    SecureField(kind.keyPlaceholder, text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .environment(\.layoutDirection, .leftToRight)
                } footer: {
                    Text(kind == .custom
                         ? tr("أي API متوافق مع OpenAI (Groq، Together، DeepSeek، Ollama، LM Studio…).", "Any OpenAI-compatible API (Groq, Together, DeepSeek, Ollama, LM Studio…).")
                         : tr("المفتاح ينحفظ في Keychain وما يطلع من جوالك إلا للمزوّد.", "The key is saved to the Keychain and only sent to the provider."))
                }
                if let error { Section { Text(error).font(.plex(13)).foregroundStyle(Palette.danger) } }
            }
            .font(.plex(15))
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(tr("أضف مزوّد", "Add provider"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button(tr("حفظ", "Save")) { Task { await save() } }
                            .disabled((key.trimmed.isEmpty && !kind.keyOptional) || baseURL.trimmed.isEmpty)
                            .fontWeight(.semibold)
                    }
                }
            }
        }
    }

    private func save() async {
        busy = true; error = nil
        let p = store.addProvider(kind: kind, name: name, baseURL: baseURL, key: key)
        key = ""
        do {
            try await store.refreshModels(p.id)
            busy = false
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            store.showToast(tr("تم ✓ لقيت \(store.provider(p.id)?.models.count ?? 0) نموذج", "Saved ✓ \(store.provider(p.id)?.models.count ?? 0) models"))
            dismiss()
        } catch {
            busy = false
            self.error = tr("انحفظ المفتاح بس ما قدرت أجيب النماذج: ", "Key saved, but listing models failed: ") + error.localizedDescription
                + tr("\nتقدر تضيف معرّف النموذج يدوي من شاشة النموذج.", "\nYou can add a model id manually from the model picker.")
        }
    }
}

// MARK: - Memory

struct MemoryView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: MemoryItem?
    @State private var segment = 0

    var body: some View {
        let items = store.memories.filter { segment == 0 ? $0.approved : !$0.approved }
        List {
            Section {
                Picker("", selection: $segment) {
                    Text(tr("المعتمدة", "Approved")).tag(0)
                    Text(tr("تنتظر موافقتك", "Pending") + (store.pendingMemoryCount > 0 ? " (\(store.pendingMemoryCount))" : "")).tag(1)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            } footer: {
                Text(tr("ذاكرة مكشوفة: تشوف كل شي محفوظ وتعدّله أو تحذفه. الوكلاء ما يستخدمون إلا المعتمد.",
                        "White-box memory: see, edit or delete everything. Agents only use approved items."))
            }
            Section {
                if items.isEmpty {
                    Text(segment == 0 ? tr("ما فيه ذكريات معتمدة للحين", "No approved memories yet") : tr("ما فيه شي ينتظر", "Nothing pending"))
                        .font(.plex(14)).foregroundStyle(Palette.muted)
                }
                ForEach(items) { m in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(m.text).font(.plex(15))
                        HStack(spacing: 6) {
                            Pill(text: m.agentID.flatMap { store.agent($0)?.name } ?? tr("كل الوكلاء", "All agents"), symbol: "person.crop.circle")
                            if !m.source.isEmpty { Pill(text: m.source, symbol: "sparkles") }
                            Spacer()
                            Text(m.updatedAt.relativeLabel).font(.plex(11)).foregroundStyle(Palette.faint)
                        }
                        if !m.approved {
                            HStack {
                                Button { var x = m; x.approved = true; store.upsertMemory(x) } label: { Label(tr("اعتمد", "Approve"), systemImage: "checkmark") }
                                    .buttonStyle(GoldButtonStyle(compact: true))
                                Button(role: .destructive) { store.deleteMemory(m.id) } label: { Label(tr("ارفض", "Reject"), systemImage: "xmark") }
                                    .buttonStyle(GhostButtonStyle())
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = m }
                    .swipeActions {
                        Button(role: .destructive) { store.deleteMemory(m.id) } label: { Label(tr("حذف", "Delete"), systemImage: "trash") }
                    }
                }
            }
        }
        .font(.plex(15))
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle(tr("الذاكرة", "Memory"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = MemoryItem(text: "", approved: true, source: tr("يدوي", "Manual")) } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("أضف ذكرى", "Add memory"))
            }
        }
        .sheet(item: $editing) { m in MemoryEditor(item: m) }
    }
}

struct MemoryEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var item: MemoryItem

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("المعلومة", "Fact")) {
                    TextField(tr("مثال: أفضّل الردود القصيرة", "e.g. I prefer short answers"), text: $item.text, axis: .vertical)
                        .lineLimit(2...6)
                }
                Section(tr("لمين؟", "Applies to")) {
                    Picker(tr("الوكيل", "Agent"), selection: $item.agentID) {
                        Text(tr("كل الوكلاء", "All agents")).tag(UUID?.none)
                        ForEach(store.activeAgents) { a in Text(a.name).tag(UUID?.some(a.id)) }
                    }
                    Toggle(tr("معتمدة", "Approved"), isOn: $item.approved)
                }
            }
            .font(.plex(15))
            .navigationTitle(tr("ذكرى", "Memory"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("حفظ", "Save")) { store.upsertMemory(item); dismiss() }.disabled(item.text.trimmed.isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
