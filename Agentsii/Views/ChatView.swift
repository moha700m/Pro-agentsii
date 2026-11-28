import SwiftUI
import UniformTypeIdentifiers
import PDFKit

struct ArtifactPayload: Identifiable {
    let id = UUID()
    var title: String
    var html: String
}

struct ChatView: View {
    let conversationID: UUID
    @Environment(AppStore.self) private var store
    @State private var draft = ""
    @State private var showModels = false
    @State private var showAgents = false
    @State private var showImporter = false
    @State private var attachment: (name: String, text: String)?
    @State private var artifact: ArtifactPayload?
    @FocusState private var focused: Bool

    private var conv: Conversation? { store.conversations.first { $0.id == conversationID } }
    private var isRunning: Bool { store.running.contains(conversationID) }

    var body: some View {
        ZStack {
            AppBackground()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if let conv, conv.messages.isEmpty {
                            ChatEmptyState(conversation: conv) { prompt in
                                draft = prompt
                                focused = true
                            }
                            .padding(.top, 30)
                        }
                        ForEach(conv?.messages ?? []) { m in
                            if m.kind == "autoPlan" {
                                AutoPlanCard(message: m, conversationID: conversationID)
                                    .id(m.id)
                            } else {
                            MessageView(message: m,
                                        isLast: m.id == conv?.messages.last?.id,
                                        isRunning: isRunning,
                                        onRegenerate: { store.regenerate(conversationID) },
                                        onPreview: { html in artifact = ArtifactPayload(title: m.agentName ?? "agentsii", html: html) })
                                .id(m.id)
                            }
                        }
                        Color.clear.frame(height: 4).id("bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .onChange(of: scrollSignature) { _, _ in
                    if store.scrollTarget == nil { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: store.scrollTarget) { _, target in
                    if let target { withAnimation(Motion.soft) { proxy.scrollTo(target, anchor: .top) } }
                }
                .onAppear {
                    proxy.scrollTo("bottom", anchor: .bottom)
                    Task { try? await Task.sleep(nanoseconds: 250_000_000); proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { header }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showModels = true } label: { Label(tr("غيّر النموذج", "Switch model"), systemImage: "cpu") }
                    Button { showAgents = true } label: { Label(tr("غيّر الوكيل", "Switch agent"), systemImage: "person.crop.circle") }
                    if let conv, !conv.messages.isEmpty {
                        ShareLink(item: transcript(conv)) { Label(tr("صدّر المحادثة", "Export chat"), systemImage: "square.and.arrow.up") }
                    }
                    Button(role: .destructive) {
                        store.stop(conversationID)
                        store.updateConversation(conversationID) { $0.messages = [] }
                        store.save()
                    } label: { Label(tr("امسح الرسائل", "Clear messages"), systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $showModels) {
            ModelPickerView(selection: conv?.model) { ref in
                store.updateConversation(conversationID) { $0.model = ref }
                store.save()
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showAgents) {
            AgentPickerView(agentID: conv?.agentID, groupID: conv?.groupID, isAuto: conv?.isAuto ?? false) { agentID, groupID, auto in
                store.updateConversation(conversationID) {
                    $0.agentID = agentID
                    $0.groupID = groupID
                    $0.mode = auto ? "auto" : nil
                    if let m = store.agent(agentID)?.model { $0.model = m }
                }
                store.save()
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $artifact) { a in ArtifactView(payload: a) }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.pdf, .plainText, .text, .json, .commaSeparatedText, .html, .sourceCode, .xml]) { result in
            if case .success(let url) = result { loadAttachment(url) }
        }
        .onAppear {
            if store.launchScreen == "models" { store.launchScreen = nil; showModels = true }
        }
    }

    private var scrollSignature: Int {
        guard let conv else { return 0 }
        let planSig = conv.messages.last?.autoPlan.map { $0.steps.count * 13 + $0.state.rawValue.count } ?? 0
        return conv.messages.count * 100_000 + (conv.messages.last?.text.count ?? 0) + (conv.messages.last?.steps.count ?? 0) * 7 + planSig
    }

    private var header: some View {
        let agent = store.agent(conv?.agentID)
        let group = store.group(conv?.groupID)
        return Button { showAgents = true } label: {
            VStack(spacing: 1) {
                Text(conv?.isAuto == true ? tr("تلقائي", "Auto") : (group?.name ?? agent?.name ?? tr("المساعد العام", "Assistant")))
                    .font(.plex(16, .semibold))
                    .foregroundStyle(Palette.text)
                Text(store.modelLabel(store.resolveModel(conversation: conv, agent: agent)))
                    .font(.plex(11, relativeTo: .caption))
                    .foregroundStyle(Palette.muted)
                    .environment(\.layoutDirection, .leftToRight)
            }
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: Composer

    private var composer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if conv?.isAuto == true {
                    chip(symbol: "wand.and.stars", text: tr("تلقائي · يبني فريق لمهمتك", "Auto · builds a team")) { showAgents = true }
                } else {
                    chip(symbol: store.group(conv?.groupID) != nil ? "person.3.fill" : (store.agent(conv?.agentID)?.symbol ?? "sparkles"),
                         text: store.group(conv?.groupID)?.name ?? store.agent(conv?.agentID)?.name ?? tr("المساعد العام", "Assistant")) { showAgents = true }
                }
                chip(symbol: "cpu", text: store.modelLabel(store.resolveModel(conversation: conv, agent: store.agent(conv?.agentID)))) { showModels = true }
                Spacer(minLength: 0)
            }
            if let attachment {
                HStack(spacing: 8) {
                    Image(systemName: "doc.text.fill").foregroundStyle(Palette.gold)
                    Text(attachment.name).font(.plex(13, .medium)).lineLimit(1)
                    Text("\(attachment.text.count) " + tr("حرف", "chars")).font(.plex(11)).foregroundStyle(Palette.faint)
                    Spacer()
                    Button { withAnimation(Motion.snappy) { self.attachment = nil } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.muted) }
                        .accessibilityLabel(tr("شيل المرفق", "Remove attachment"))
                }
                .padding(10)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(alignment: .bottom, spacing: 8) {
                Button { showImporter = true } label: {
                    Image(systemName: "paperclip")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(PressableStyle(scale: 0.9))
                .accessibilityLabel(tr("أرفق ملف", "Attach file"))

                TextField(conv?.isAuto == true ? tr("اكتب أي مهمة… وأنا أبني لها فريق", "Describe any task… I'll build the team")
                                               : tr("اكتب رسالتك… واستخدم @ لوكيل معيّن", "Message… use @ for a teammate"), text: $draft, axis: .vertical)
                    .font(.plex(16))
                    .lineLimit(1...6)
                    .focused($focused)
                    .padding(.vertical, 9)
                    .submitLabel(.return)

                Button(action: sendOrStop) {
                    Image(systemName: isRunning ? "stop.fill" : "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Palette.onGold)
                        .frame(width: 38, height: 38)
                        .background(canSend || isRunning ? Palette.gold : Palette.faint.opacity(0.5), in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PressableStyle(scale: 0.9))
                .disabled(!canSend && !isRunning)
                .accessibilityLabel(isRunning ? tr("وقّف", "Stop") : tr("أرسل", "Send"))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .glass(radius: 24)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(
            LinearGradient(stops: [.init(color: Palette.bg.opacity(0), location: 0),
                                   .init(color: Palette.bg.opacity(0.94), location: 0.28),
                                   .init(color: Palette.bg, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        )
        .animation(Motion.snappy, value: attachment?.name)
    }

    private var canSend: Bool { !draft.trimmed.isEmpty || attachment != nil }

    private func chip(symbol: String, text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(text).font(.plex(12, .medium, relativeTo: .caption)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.6)
            }
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .glass(radius: 14)
        }
        .buttonStyle(PressableStyle())
    }

    private func sendOrStop() {
        if isRunning { store.stop(conversationID); return }
        guard canSend else { return }
        let text = draft
        let att = attachment
        draft = ""
        attachment = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        store.send(text, in: conversationID, attachmentName: att?.name, attachmentText: att?.text)
    }

    private func loadAttachment(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var text = ""
        if url.pathExtension.lowercased() == "pdf" {
            text = PDFDocument(url: url)?.string ?? ""
        } else if let data = try? Data(contentsOf: url) {
            text = String(decoding: data, as: UTF8.self)
        }
        text = text.trimmed
        guard !text.isEmpty else { store.showToast(tr("ما قدرت أقرأ نص من الملف", "Couldn't read text from that file")); return }
        if text.count > 60_000 { text = String(text.prefix(60_000)) + "\n…[truncated]" }
        attachment = (url.lastPathComponent, text)
    }

    private func transcript(_ c: Conversation) -> String {
        c.messages.map { m in
            let who = m.role == .user ? tr("أنا", "Me") : (m.agentName ?? "agentsii")
            return "\(who):\n\(m.text)"
        }.joined(separator: "\n\n---\n\n")
    }
}

struct ChatEmptyState: View {
    @Environment(AppStore.self) private var store
    var conversation: Conversation
    var onPick: (String) -> Void

    var body: some View {
        let agent = store.agent(conversation.agentID)
        let group = store.group(conversation.groupID)
        VStack(alignment: .leading, spacing: 18) {
            if conversation.isAuto { autoHeader } else {
            HStack(spacing: 14) {
                if group != nil { AgentAvatar(symbol: "person.3.fill", tint: 5, size: 56) }
                else if let agent { AgentAvatar(symbol: agent.symbol, tint: agent.tint, size: 56) }
                else { BrandMark(size: 56) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(group?.name ?? agent?.name ?? tr("وش ودّك نسوي اليوم؟", "What are we doing today?"))
                        .font(.plex(22, .bold, relativeTo: .title2))
                    Text(group.map { _ in tr("المشرف بيوزّع طلبك على الفريق", "The supervisor will split your request across the team") }
                         ?? (agent?.role.isEmpty == false ? agent!.role : tr("اسألني أي شي، أو خلّني أدوّر وأحسب وأقرأ لك", "Ask anything, or let me search, calculate and read for you")))
                        .font(.plex(15)).foregroundStyle(Palette.muted)
                }
            }
            }
            if store.providers.isEmpty {
                Button {
                    store.selectedTab = .settings
                    store.launchScreen = "providers"
                } label: {
                    HStack {
                        Image(systemName: "key.horizontal.fill")
                        Text(tr("أضف مفتاح مزوّد عشان نبدأ", "Add a provider key to start"))
                        Spacer()
                        Image(systemName: "chevron.forward")
                    }
                    .font(.plex(15, .semibold))
                    .foregroundStyle(Palette.gold)
                    .card(radius: 16, padding: 14)
                }
                .buttonStyle(PressableStyle())
            }
            VStack(spacing: 10) {
                ForEach(suggestions, id: \.self) { s in
                    Button { onPick(s) } label: {
                        HStack {
                            Text(s).font(.plex(15)).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.backward").font(.system(size: 12)).foregroundStyle(Palette.faint)
                        }
                        .foregroundStyle(Palette.text)
                        .card(radius: 16, padding: 14)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
    }

    private var autoHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                AgentAvatar(symbol: "wand.and.stars", tint: 0, size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("عطني أي مهمة", "Give me any task"))
                        .font(.plex(24, .bold, relativeTo: .title2))
                    Text(tr("أفهمها، أكوّن لها فريق وكلاء مناسب، وأسلّمك النتيجة", "I'll understand it, assemble the right agent team, and deliver"))
                        .font(.plex(15)).foregroundStyle(Palette.muted)
                }
            }
            HStack(spacing: 8) {
                let titles = [tr("أخطط", "Plan"), tr("أكوّن الفريق", "Assemble"), tr("أسلّم", "Deliver")]
                let icons = ["list.bullet.clipboard", "person.3.fill", "checkmark.seal"]
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: 5) {
                        Image(systemName: icons[i]).font(.system(size: 11, weight: .semibold))
                        Text(titles[i]).font(.plex(12, .semibold, relativeTo: .caption))
                    }
                    .foregroundStyle(Palette.gold)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Palette.gold.opacity(0.10), in: Capsule())
                    if i < 2 { Image(systemName: "chevron.forward").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.faint) }
                }
            }
        }
    }

    private var suggestions: [String] {
        if conversation.isAuto {
            return [tr("ابحث عن أفضل ٣ جوالات للتصوير هالسنة واكتب لي مقارنة مختصرة", "Research the top 3 camera phones this year and write a short comparison"),
                    tr("خطّط لي رحلة ٣ أيام للعلا بميزانية ٤٠٠٠ ريال واحسب التكاليف", "Plan a 3-day AlUla trip on a 4,000 SAR budget with costs"),
                    tr("سوّ لي خطة محتوى شهر كامل لحساب مطعم في تويتر", "Make a month-long X content plan for a restaurant")]
        }
        if conversation.groupID != nil {
            return [tr("اكتبوا خطة تسويق أسبوعية لمتجر في حراج", "Write a weekly marketing plan for a small shop"),
                    tr("ابحثوا عن منافسين تطبيقنا واكتبوا مقارنة", "Research our competitors and write a comparison")]
        }
        return [tr("دوّر لي على أرخص دفاية هالوجين في السعودية", "Find the cheapest halogen heater in Saudi"),
                tr("سوّ لي صفحة هبوط سوداء وذهبية لتطبيق", "Build a black-and-gold landing page"),
                tr("كم يطلع 62 دولار بالريال مع ضريبة 15٪؟", "What's $62 in SAR with 15% VAT?")]
    }
}
