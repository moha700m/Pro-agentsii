import SwiftUI

struct MessageView: View {
    var message: ChatMessage
    var isLast: Bool
    var isRunning: Bool
    var onRegenerate: () -> Void
    var onPreview: (String) -> Void

    var body: some View {
        if message.role == .user { userBubble } else { assistantBlock }
    }

    // MARK: User

    private var userBubble: some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 6) {
                if let name = message.attachmentName {
                    Label(name, systemImage: "doc.text.fill")
                        .font(.plex(12, .medium))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Palette.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.stroke, lineWidth: 0.75))
                }
                if !message.text.isEmpty {
                    Text(message.text)
                        .font(.plex(16))
                        .foregroundStyle(Palette.onUserBubble)
                        .multilineTextAlignment(message.text.startsRTL == (currentLang == .ar) ? .leading : .trailing)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Palette.userBubble, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .textSelection(.enabled)
                        .contextMenu {
                            Button { UIPasteboard.general.string = message.text } label: { Label(tr("نسخ", "Copy"), systemImage: "doc.on.doc") }
                        }
                }
            }
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Assistant

    private var assistantBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AgentAvatar(symbol: message.agentSymbol ?? "sparkles", tint: message.agentTint ?? 0, size: 26)
                Text(message.agentName ?? "agentsii").font(.plex(14, .semibold))
                if let model = message.model {
                    Text(model).font(.plex(11, relativeTo: .caption)).foregroundStyle(Palette.faint).lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            if !message.reasoning.isEmpty {
                ReasoningView(text: message.reasoning, live: message.isStreaming && message.text.isEmpty)
            }

            ForEach(message.steps) { step in StepRow(step: step) }

            if message.isError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.danger)
                    Text(message.text).font(.plex(14)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(Palette.danger.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if message.text.isEmpty && message.isStreaming {
                TypingDots()
            } else {
                MarkdownView(text: message.text, onPreview: onPreview)
                    .environment(\.layoutDirection, message.text.startsRTL ? .rightToLeft : .leftToRight)
            }

            if !message.isStreaming && !message.text.isEmpty {
                HStack(spacing: 14) {
                    Button { UIPasteboard.general.string = message.text } label: { Image(systemName: "doc.on.doc") }
                        .accessibilityLabel(tr("نسخ", "Copy"))
                    ShareLink(item: message.text) { Image(systemName: "square.and.arrow.up") }
                    if isLast && !isRunning {
                        Button(action: onRegenerate) { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel(tr("أعد التوليد", "Regenerate"))
                    }
                    if let html = MarkdownParser.firstPreviewable(in: message.text) {
                        Button { onPreview(html) } label: { Label(tr("معاينة", "Preview"), systemImage: "play.rectangle").font(.plex(12, .medium)) }
                    }
                    Spacer()
                    if message.outputTokens > 0 {
                        Text("\(message.inputTokens)↑ \(message.outputTokens)↓").font(.plex(10, relativeTo: .caption2)).foregroundStyle(Palette.faint)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.muted)
                .buttonStyle(PressableStyle(scale: 0.85))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ReasoningView: View {
    var text: String
    var live: Bool
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(Motion.snappy) { expanded.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "brain").font(.system(size: 11, weight: .semibold))
                    Text(live ? tr("يفكّر…", "Thinking…") : tr("طريقة تفكيره", "Reasoning")).font(.plex(12, .medium))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .foregroundStyle(Palette.muted)
            }
            .buttonStyle(PressableStyle())
            if expanded {
                Text(text).font(.plex(13)).foregroundStyle(Palette.muted)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.bgRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .transition(.opacity)
            }
        }
    }
}

struct StepRow: View {
    var step: RunStep
    @State private var expanded = false

    private var icon: String {
        switch step.kind {
        case .toolCall: return "wrench.adjustable"
        case .plan: return "list.bullet.clipboard"
        case .delegation: return "arrowshape.turn.up.right"
        case .info: return "info.circle"
        case .error: return "exclamationmark.triangle"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { if !(step.detail.isEmpty && step.output.isEmpty) { withAnimation(Motion.snappy) { expanded.toggle() } } } label: {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(step.kind == .error ? Palette.danger : Palette.gold)
                        .frame(width: 22, height: 22)
                        .background((step.kind == .error ? Palette.danger : Palette.gold).opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Text(step.title).font(.plex(13, .medium)).foregroundStyle(Palette.text).lineLimit(1)
                    if step.kind == .delegation && !step.detail.isEmpty {
                        Text(step.detail).font(.plex(12)).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if step.done {
                        Image(systemName: step.kind == .error ? "xmark" : "checkmark").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(step.kind == .error ? Palette.danger : Palette.success)
                    } else {
                        ProgressView().controlSize(.mini)
                    }
                }
            }
            .buttonStyle(PressableStyle())
            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    if !step.detail.isEmpty { codeText(step.detail) }
                    if !step.output.isEmpty { codeText(String(step.output.prefix(1500))) }
                }
                .transition(.opacity)
            }
        }
        .padding(10)
        .background(Palette.card.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 0.6))
    }

    private func codeText(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(Palette.bgRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .environment(\.layoutDirection, .leftToRight)
            .textSelection(.enabled)
    }
}

struct TypingDots: View {
    @State private var phase = 0.0
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3) { i in
                    Circle()
                        .fill(Palette.gold)
                        .frame(width: 7, height: 7)
                        .opacity(0.35 + 0.65 * max(0, sin(t * 5 - Double(i) * 0.7)))
                }
            }
            .padding(.vertical, 8)
        }
        .accessibilityLabel(tr("يكتب", "Typing"))
    }
}
