import SwiftUI

struct ChatListView: View {
    @Environment(AppStore.self) private var store
    @State private var path: [UUID] = []
    @State private var query = ""

    private var filtered: [Conversation] {
        let list = store.conversations.sorted { ($0.pinned ? 1 : 0, $0.updatedAt) > ($1.pinned ? 1 : 0, $1.updatedAt) }
        guard !query.trimmed.isEmpty else { return list }
        return list.filter { c in
            c.title.localizedCaseInsensitiveContains(query) || c.messages.contains { $0.text.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                AppBackground()
                if store.conversations.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(filtered) { c in
                            NavigationLink(value: c.id) { ConversationRow(conversation: c) }
                                .listRowBackground(Color.clear)
                                .listRowSeparatorTint(Palette.stroke)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { store.deleteConversation(c.id) } label: {
                                        Label(tr("حذف", "Delete"), systemImage: "trash")
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    Button { store.updateConversation(c.id) { $0.pinned.toggle() }; store.save() } label: {
                                        Label(c.pinned ? tr("إلغاء التثبيت", "Unpin") : tr("تثبيت", "Pin"), systemImage: c.pinned ? "pin.slash" : "pin")
                                    }
                                    .tint(Palette.gold)
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .searchable(text: $query, prompt: tr("دوّر في المحادثات", "Search chats"))
                }
            }
            .navigationTitle(tr("المحادثات", "Chats"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { open(store.newConversation(auto: true)) } label: { Label(tr("تلقائي (فريق حسب المهمة)", "Auto (team per task)"), systemImage: "wand.and.stars") }
                        Button { open(store.newConversation()) } label: { Label(tr("المساعد العام", "General assistant"), systemImage: "bubble.left") }
                        if !store.activeAgents.isEmpty {
                            Section(tr("مع وكيل", "With an agent")) {
                                ForEach(store.activeAgents) { a in
                                    Button { open(store.newConversation(agentID: a.id)) } label: { Label(a.name, systemImage: a.symbol) }
                                }
                            }
                        }
                        if !store.groups.isEmpty {
                            Section(tr("مع فريق", "With a team")) {
                                ForEach(store.groups) { g in
                                    Button { open(store.newConversation(groupID: g.id)) } label: { Label(g.name, systemImage: "person.3") }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "square.and.pencil")
                    } primaryAction: {
                        open(store.newConversation(auto: true))
                    }
                    .accessibilityLabel(tr("محادثة جديدة", "New chat"))
                }
            }
            .navigationDestination(for: UUID.self) { id in ChatView(conversationID: id) }
            .onAppear(perform: consumeDeepLink)
            .onChange(of: store.openConversationID) { _, _ in consumeDeepLink() }
        }
    }

    private func open(_ id: UUID) { path = [id] }

    private func consumeDeepLink() {
        guard let id = store.openConversationID else { return }
        store.openConversationID = nil
        path = [id]
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            BrandMark(size: 72)
            Text(tr("ابدأ أول محادثة", "Start your first chat")).font(.plex(22, .bold, relativeTo: .title2))
            Text(tr("اكتب أي مهمة وأنا أكوّن لها فريق وكلاء", "Describe any task and I'll assemble an agent team"))
                .font(.plex(15)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            Button { open(store.newConversation(auto: true)) } label: { Label(tr("مهمة جديدة · تلقائي", "New task · Auto"), systemImage: "wand.and.stars") }
                .buttonStyle(GoldButtonStyle(compact: true))
        }
        .padding(32)
    }
}

struct ConversationRow: View {
    @Environment(AppStore.self) private var store
    var conversation: Conversation

    var body: some View {
        let agent = store.agent(conversation.agentID)
        let group = store.group(conversation.groupID)
        HStack(spacing: 12) {
            if conversation.isAuto {
                AgentAvatar(symbol: "wand.and.stars", tint: 0, size: 44)
            } else if group != nil {
                AgentAvatar(symbol: "person.3.fill", tint: 5, size: 44)
            } else {
                AgentAvatar(symbol: agent?.symbol ?? "sparkles", tint: agent?.tint ?? 0, size: 44)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if conversation.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Palette.gold) }
                    Text(conversation.title.isEmpty ? tr("محادثة جديدة", "New chat") : conversation.title)
                        .font(.plex(16, .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    if store.running.contains(conversation.id) {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text(conversation.updatedAt.relativeLabel).font(.plex(11, relativeTo: .caption)).foregroundStyle(Palette.faint)
                    }
                }
                Text(preview).font(.plex(14)).foregroundStyle(Palette.muted).lineLimit(2)
                HStack(spacing: 6) {
                    if conversation.isAuto { Pill(text: tr("تلقائي", "Auto"), symbol: "wand.and.stars", tint: Palette.gold) }
                    else if let g = group { Pill(text: g.name, symbol: "person.3", tint: Palette.tint(5)) }
                    else if let a = agent { Pill(text: a.name, symbol: a.symbol, tint: Palette.tint(a.tint)) }
                    if let m = conversation.model { Pill(text: m.model, symbol: "cpu") }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var preview: String {
        guard let last = conversation.messages.last(where: { !$0.text.isEmpty && !$0.isStreaming }) ?? conversation.messages.last(where: { !$0.text.isEmpty }) else { return tr("ما فيه رسائل للحين", "No messages yet") }
        return last.text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "#", with: "").replacingOccurrences(of: "*", with: "")
    }
}
