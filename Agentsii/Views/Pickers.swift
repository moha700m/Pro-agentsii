import SwiftUI
import WebKit

struct ModelPickerView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var selection: ModelRef?
    var onPick: (ModelRef) -> Void
    @State private var query = ""
    @State private var customProvider: UUID?
    @State private var customModel = ""
    @State private var makeDefault = false

    var body: some View {
        NavigationStack {
            List {
                if store.providers.isEmpty {
                    Section {
                        Text(tr("ما أضفت أي مزوّد للحين. روح للإعدادات ← المزوّدين وحط مفتاحك.", "No providers yet. Add a key in Settings → Providers."))
                            .font(.plex(15)).foregroundStyle(Palette.muted)
                    }
                }
                ForEach(store.providers) { p in
                    Section {
                        let models = p.models.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
                        ForEach(models.prefix(query.isEmpty ? 60 : 200), id: \.self) { m in
                            let ref = ModelRef(providerID: p.id, model: m)
                            Button {
                                pick(ref)
                            } label: {
                                HStack {
                                    Text(m).font(.plex(15)).foregroundStyle(Palette.text)
                                        .environment(\.layoutDirection, .leftToRight)
                                    Spacer()
                                    if ref == selection { Image(systemName: "checkmark").foregroundStyle(Palette.gold) }
                                    if ref == store.settings.defaultModel { Pill(text: tr("الافتراضي", "Default"), tint: Palette.gold) }
                                }
                            }
                        }
                        if p.models.isEmpty {
                            Text(tr("ما فيه نماذج، اضغط تحديث من صفحة المزوّد أو أضف واحد يدويًا", "No models. Refresh from the provider page or add one manually"))
                                .font(.plex(13)).foregroundStyle(Palette.muted)
                        }
                        Button { customProvider = p.id } label: {
                            Label(tr("أضف معرّف نموذج يدوي", "Add a custom model id"), systemImage: "plus")
                                .font(.plex(14, .medium))
                        }
                    } header: {
                        Label(p.name, systemImage: p.kind.symbol).font(.plex(13, .semibold))
                    }
                }
                Section {
                    Toggle(tr("خلّه النموذج الافتراضي لكل المحادثات الجديدة", "Also make it the default for new chats"), isOn: $makeDefault)
                        .font(.plex(14))
                }
            }
            .searchable(text: $query, prompt: tr("دوّر نموذج", "Search models"))
            .navigationTitle(tr("النموذج", "Model"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("إغلاق", "Close")) { dismiss() } } }
            .alert(tr("معرّف النموذج", "Model id"), isPresented: Binding(get: { customProvider != nil }, set: { if !$0 { customProvider = nil } })) {
                TextField("model-id", text: $customModel)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button(tr("إضافة", "Add")) {
                    if let pid = customProvider, !customModel.trimmed.isEmpty {
                        store.addCustomModel(pid, model: customModel)
                        pick(ModelRef(providerID: pid, model: customModel.trimmed))
                    }
                    customModel = ""
                    customProvider = nil
                }
                Button(tr("إلغاء", "Cancel"), role: .cancel) { customProvider = nil }
            }
        }
    }

    private func pick(_ ref: ModelRef) {
        if makeDefault { store.settings.defaultModel = ref; store.save() }
        UISelectionFeedbackGenerator().selectionChanged()
        onPick(ref)
        dismiss()
    }
}

struct AgentPickerView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var agentID: UUID?
    var groupID: UUID?
    var isAuto: Bool = false
    var onPick: (UUID?, UUID?, Bool) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(symbol: "wand.and.stars", tint: 0, title: tr("تلقائي", "Auto"), subtitle: tr("يكوّن فريق وكلاء حسب مهمتك", "Builds an agent team for your task"),
                        selected: isAuto) { onPick(nil, nil, true); dismiss() }
                    row(symbol: "sparkles", tint: 0, title: tr("المساعد العام", "General assistant"), subtitle: tr("كل الأدوات والمهارات المفعّلة", "All enabled tools and skills"),
                        selected: !isAuto && agentID == nil && groupID == nil) { onPick(nil, nil, false); dismiss() }
                }
                if !store.activeAgents.isEmpty {
                    Section(tr("الوكلاء", "Agents")) {
                        ForEach(store.activeAgents) { a in
                            row(symbol: a.symbol, tint: a.tint, title: a.name, subtitle: a.role, selected: !isAuto && agentID == a.id && groupID == nil) { onPick(a.id, nil, false); dismiss() }
                        }
                    }
                }
                if !store.groups.isEmpty {
                    Section(tr("الفرق", "Teams")) {
                        ForEach(store.groups) { g in
                            row(symbol: "person.3.fill", tint: 5, title: g.name, subtitle: "\(g.memberIDs.count) " + tr("أعضاء", "members") + " · " + g.mode.short,
                                selected: !isAuto && groupID == g.id) { onPick(nil, g.id, false); dismiss() }
                        }
                    }
                }
            }
            .navigationTitle(tr("مين يشتغل معك؟", "Who's working with you?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("إغلاق", "Close")) { dismiss() } } }
        }
    }

    private func row(symbol: String, tint: Int, title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                AgentAvatar(symbol: symbol, tint: tint, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.plex(15, .semibold)).foregroundStyle(Palette.text)
                    if !subtitle.isEmpty { Text(subtitle).font(.plex(13)).foregroundStyle(Palette.muted).lineLimit(1) }
                }
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(Palette.gold) }
            }
        }
    }
}

// MARK: - Artifact preview

struct ArtifactView: View {
    var payload: ArtifactPayload
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HTMLView(html: payload.html)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(tr("معاينة", "Preview"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("إغلاق", "Close")) { dismiss() } }
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: payload.html) { Image(systemName: "square.and.arrow.up") }
                    }
                }
        }
    }
}

struct HTMLView: UIViewRepresentable {
    var html: String
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {
        web.loadHTMLString(html, baseURL: nil)
    }
}
