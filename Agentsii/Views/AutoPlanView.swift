import SwiftUI

/// The orchestrator's proposed team for one task, with live status while it runs.
struct AutoPlanCard: View {
    @Environment(AppStore.self) private var store
    var message: ChatMessage
    var conversationID: UUID

    private var plan: AutoPlan { message.autoPlan ?? AutoPlan(goal: "") }
    private var isBusy: Bool { store.running.contains(conversationID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if plan.state == .planning {
                planningSkeleton
            } else {
                if !plan.summary.isEmpty {
                    Text(plan.summary)
                        .font(.plex(15))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .environment(\.layoutDirection, plan.summary.startsRTL ? .rightToLeft : .leftToRight)
                }
                agentsStrip
                stepsList
                usageRow
                actions
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Palette.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [Palette.gold.opacity(0.55), Palette.stroke, Palette.gold.opacity(0.25)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                )
        )
        .shadow(color: Palette.gold.opacity(0.08), radius: 18, y: 8)
        .animation(Motion.soft, value: plan)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            AgentAvatar(symbol: AppStore.orchestratorSymbol, tint: 0, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("المنسّق", "Orchestrator")).font(.plex(15, .semibold))
                if let m = message.model {
                    Text(m).font(.plex(11, relativeTo: .caption)).foregroundStyle(Palette.faint).lineLimit(1)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            Spacer(minLength: 4)
            statePill
        }
    }

    private var statePill: some View {
        let (text, symbol, color): (String, String, Color) = {
            switch plan.state {
            case .planning: return (tr("يخطّط", "Planning"), "sparkles", Palette.gold)
            case .proposed: return (tr("الفريق جاهز", "Team ready"), "person.3.fill", Palette.gold)
            case .running: return (tr("الفريق يشتغل", "Running"), "bolt.fill", Palette.gold)
            case .done: return (tr("خلصنا", "Done"), "checkmark.seal.fill", Palette.success)
            case .failed: return (tr("تعثّر", "Failed"), "exclamationmark.triangle.fill", Palette.danger)
            case .cancelled: return (tr("انوقف", "Stopped"), "stop.circle.fill", Palette.muted)
            }
        }()
        return HStack(spacing: 5) {
            if plan.state == .planning || plan.state == .running {
                ProgressView().controlSize(.mini).tint(color)
            } else {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
            }
            Text(text).font(.plex(12, .semibold, relativeTo: .caption))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(color.opacity(0.12), in: Capsule())
    }

    private var planningSkeleton: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("أقرأ مهمتك وأختار أنسب فريق لها…", "Reading your task and picking the right team…"))
                .font(.plex(14)).foregroundStyle(Palette.muted)
            HStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Palette.cardHi)
                        .frame(width: 128, height: 84)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 0.75))
                        .opacity(0.55 + Double(i) * 0.12)
                }
            }
            .phaseAnimator([0.45, 1.0]) { v, phase in v.opacity(phase) } animation: { _ in .easeInOut(duration: 0.9) }
        }
    }

    // MARK: Agents

    private var agentsStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("الفريق", "The team") + " · \(plan.agents.count)")
                .font(.plex(12, .semibold, relativeTo: .caption)).foregroundStyle(Palette.faint)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(plan.agents) { a in agentCard(a) }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func agentCard(_ a: AutoAgentSpec) -> some View {
        let status = plan.status(of: a.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AgentAvatar(symbol: a.symbol, tint: a.tint, size: 30)
                Spacer(minLength: 0)
                statusChip(status)
            }
            Text(a.name).font(.plex(14, .semibold)).lineLimit(1)
            Text(a.role.isEmpty ? " " : a.role).font(.plex(12)).foregroundStyle(Palette.muted).lineLimit(2, reservesSpace: true)
            HStack(spacing: 4) {
                ForEach(capabilityIcons(a), id: \.self) { s in
                    Image(systemName: s).font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.faint)
                        .frame(width: 20, height: 20)
                        .background(Palette.cardHi, in: Circle())
                }
                if let m = a.model {
                    Text(m.model).font(.plex(10, relativeTo: .caption2)).foregroundStyle(Palette.faint).lineLimit(1)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
        }
        .padding(12)
        .frame(width: 168, alignment: .leading)
        .background(Palette.cardHi, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(status == .working ? Palette.gold.opacity(0.7) : Palette.stroke, lineWidth: status == .working ? 1.2 : 0.75))
    }

    private func capabilityIcons(_ a: AutoAgentSpec) -> [String] {
        var out = a.toolIDs.compactMap { BuiltinTool(rawValue: $0)?.symbol }
        if !a.skillIDs.isEmpty { out.append("book.closed") }
        if !a.mcpServerIDs.isEmpty { out.append("point.3.connected.trianglepath.dotted") }
        return Array(out.prefix(5))
    }

    private func statusChip(_ s: AutoPlan.AgentStatus) -> some View {
        let (text, color): (String, Color) = {
            switch s {
            case .planning: return (tr("مخطّط", "Planned"), Palette.muted)
            case .waiting: return (tr("بالانتظار", "Waiting"), Palette.faint)
            case .working: return (tr("يشتغل", "Working"), Palette.gold)
            case .done: return (tr("خلص", "Done"), Palette.success)
            case .failed: return (tr("تعثّر", "Failed"), Palette.danger)
            }
        }()
        return HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.plex(11, .semibold, relativeTo: .caption2))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }

    // MARK: Steps

    private var stepsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("الخطوات", "Steps") + " · \(plan.steps.count)")
                .font(.plex(12, .semibold, relativeTo: .caption)).foregroundStyle(Palette.faint)
            ForEach(Array(plan.steps.enumerated()), id: \.element.id) { i, s in
                HStack(alignment: .top, spacing: 10) {
                    stepIcon(s.status, index: i + 1)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(plan.agent(s.agentID)?.name ?? "—").font(.plex(13, .semibold))
                            if !s.after.isEmpty {
                                Text(tr("بعد ", "after ") + s.after.map { k in
                                    String((plan.steps.firstIndex { $0.key == k } ?? 0) + 1)
                                }.joined(separator: "، "))
                                .font(.plex(11, relativeTo: .caption)).foregroundStyle(Palette.faint)
                            } else if plan.steps.filter({ $0.after.isEmpty }).count > 1 {
                                Text(tr("بالتوازي", "parallel")).font(.plex(11, relativeTo: .caption)).foregroundStyle(Palette.faint)
                            }
                        }
                        Text(s.task).font(.plex(13)).foregroundStyle(Palette.muted).lineLimit(3)
                        if !s.note.isEmpty {
                            Label(s.note, systemImage: "arrow.triangle.2.circlepath")
                                .font(.plex(11, .medium, relativeTo: .caption)).foregroundStyle(Palette.gold)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func stepIcon(_ status: AutoStepStatus, index: Int) -> some View {
        ZStack {
            Circle().fill(status == .done ? Palette.success.opacity(0.15) : status == .failed ? Palette.danger.opacity(0.15) : Palette.cardHi)
            switch status {
            case .done: Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.success)
            case .failed: Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.danger)
            case .skipped: Image(systemName: "minus").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.faint)
            case .working: ProgressView().controlSize(.mini).tint(Palette.gold)
            case .pending: Text("\(index)").font(.plex(11, .semibold)).foregroundStyle(Palette.muted)
            }
        }
        .frame(width: 22, height: 22)
    }

    // MARK: Usage + actions

    private var usageRow: some View {
        HStack(spacing: 8) {
            Pill(text: tr("تقدير ", "Est. ") + "~" + plan.estimatedTokens.compactTokens + tr(" توكن", " tokens"), symbol: "gauge.with.dots.needle.33percent")
            if plan.usedTokens > 0 {
                Pill(text: tr("المستهلك ", "Used ") + (plan.usedIsEstimate ? "~" : "") + plan.usedTokens.compactTokens, symbol: "flame", tint: Palette.gold)
            }
            if plan.replans > 0 {
                Pill(text: tr("عدّل الخطة ×", "Re-planned ×") + "\(plan.replans)", symbol: "arrow.triangle.2.circlepath", tint: Palette.gold)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 10) {
            if plan.state == .proposed {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    store.startAutoPlan(convID: conversationID, planMsgID: message.id)
                } label: {
                    Label(tr("ابدأ", "Start"), systemImage: "play.fill")
                }
                .buttonStyle(GoldButtonStyle(compact: true))
                .disabled(isBusy)
                .accessibilityIdentifier("autoStart")
            }
            if plan.state != .planning {
                Button {
                    store.saveAutoTeam(convID: conversationID, planMsgID: message.id)
                } label: {
                    Label(plan.savedGroupID == nil ? tr("احفظ الفريق", "Save team") : tr("انحفظ", "Saved"),
                          systemImage: plan.savedGroupID == nil ? "square.and.arrow.down" : "checkmark")
                }
                .buttonStyle(GhostButtonStyle())
                .disabled(plan.savedGroupID != nil)
            }
            Spacer(minLength: 0)
        }
    }
}

extension Int {
    var compactTokens: String {
        if self >= 1000 { return String(format: "%.1fk", Double(self) / 1000).replacingOccurrences(of: ".0k", with: "k") }
        return "\(self)"
    }
}
