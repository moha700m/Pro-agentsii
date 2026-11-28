import SwiftUI

enum MDBlock: Hashable {
    case heading(Int, String)
    case bullet(String)
    case numbered(String, String)
    case quote(String)
    case code(String, String)
    case paragraph(String)
    case rule
}

enum MarkdownParser {
    static func parse(_ text: String) -> [MDBlock] {
        var blocks: [MDBlock] = []
        var paragraph: [String] = []
        var inCode = false
        var codeLang = ""
        var codeLines: [String] = []

        func flushParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] }
        }

        for raw in text.components(separatedBy: "\n") {
            let line = raw
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                if inCode {
                    blocks.append(.code(codeLang, codeLines.joined(separator: "\n")))
                    inCode = false; codeLines = []; codeLang = ""
                } else {
                    flushParagraph()
                    inCode = true
                    codeLang = String(t.dropFirst(3)).trimmed
                }
                continue
            }
            if inCode { codeLines.append(line); continue }
            if t.isEmpty { flushParagraph(); continue }
            if t == "---" || t == "***" { flushParagraph(); blocks.append(.rule); continue }
            if t.hasPrefix("#") {
                let level = t.prefix(while: { $0 == "#" }).count
                if level <= 6, t.dropFirst(level).hasPrefix(" ") {
                    flushParagraph()
                    blocks.append(.heading(level, String(t.dropFirst(level)).trimmed))
                    continue
                }
            }
            if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("• ") {
                flushParagraph(); blocks.append(.bullet(String(t.dropFirst(2)))); continue
            }
            if t.hasPrefix("> ") { flushParagraph(); blocks.append(.quote(String(t.dropFirst(2)))); continue }
            if let dot = t.firstIndex(where: { $0 == "." || $0 == ")" }), t[t.startIndex..<dot].allSatisfy(\.isNumber),
               !t[t.startIndex..<dot].isEmpty, t[t.index(after: dot)...].hasPrefix(" ") {
                flushParagraph()
                blocks.append(.numbered(String(t[t.startIndex..<dot]), String(t[t.index(after: dot)...]).trimmed))
                continue
            }
            paragraph.append(line)
        }
        if inCode { blocks.append(.code(codeLang, codeLines.joined(separator: "\n"))) }
        flushParagraph()
        return blocks
    }

    /// First HTML or SVG code block that can be previewed as an artifact.
    static func firstPreviewable(in text: String) -> String? {
        guard text.contains("```") else { return nil }
        for b in parse(text) {
            if case .code(let lang, let code) = b {
                let l = lang.lowercased()
                if l == "html" || l == "svg" || code.trimmed.lowercased().hasPrefix("<!doctype html") || code.trimmed.lowercased().hasPrefix("<html") {
                    return l == "svg" ? "<html><body style='margin:0;display:grid;place-items:center;height:100vh'>\(code)</body></html>" : code
                }
            }
        }
        return nil
    }

    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

struct MarkdownView: View {
    var text: String
    var onPreview: (String) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(MarkdownParser.parse(text).enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: MDBlock) -> some View {
        switch block {
        case .heading(let level, let s):
            Text(MarkdownParser.inline(s))
                .font(.plex(level == 1 ? 22 : (level == 2 ? 19 : 17), .bold, relativeTo: .title3))
                .padding(.top, 4)
        case .paragraph(let s):
            Text(MarkdownParser.inline(s)).font(.plex(16)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        case .bullet(let s):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(Palette.gold).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 1 }
                Text(MarkdownParser.inline(s)).font(.plex(16)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        case .numbered(let n, let s):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(n + ".").font(.plex(15, .semibold)).foregroundStyle(Palette.gold)
                Text(MarkdownParser.inline(s)).font(.plex(16)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        case .quote(let s):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(Palette.gold.opacity(0.7)).frame(width: 3)
                Text(MarkdownParser.inline(s)).font(.plex(15)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        case .code(let lang, let code):
            CodeBlockView(language: lang, code: code, onPreview: onPreview)
        case .rule:
            Rectangle().fill(Palette.stroke).frame(height: 1)
        }
    }
}

struct CodeBlockView: View {
    var language: String
    var code: String
    var onPreview: (String) -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(language.isEmpty ? "code" : language).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(Palette.muted)
                Spacer()
                if ["html", "svg"].contains(language.lowercased()) {
                    Button { onPreview(MarkdownParser.firstPreviewable(in: "```\(language)\n\(code)\n```") ?? code) } label: {
                        Label(tr("معاينة", "Preview"), systemImage: "play.fill").font(.system(size: 11, weight: .semibold))
                    }
                }
                Button {
                    UIPasteboard.general.string = code
                    withAnimation(Motion.snappy) { copied = true }
                    Task { try? await Task.sleep(nanoseconds: 1_400_000_000); withAnimation { copied = false } }
                } label: {
                    Label(copied ? tr("تم النسخ", "Copied") : tr("نسخ", "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .foregroundStyle(Palette.gold)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color(light: 0x1A1813, dark: 0x1A1A1F))
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color(light: 0xECE6DA, dark: 0xE6E1D6))
                    .padding(12)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .background(Color(light: 0x12110E, dark: 0x0F0F12))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 0.75))
        .environment(\.layoutDirection, .leftToRight)
    }
}
