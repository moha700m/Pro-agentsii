import Foundation

/// Tools that ship inside the app and run on-device.
enum BuiltinTool: String, CaseIterable, Identifiable {
    case webSearch = "web_search"
    case webFetch = "web_fetch"
    case calculator = "calculator"
    case currentTime = "current_time"
    case saveMemory = "save_memory"

    var id: String { rawValue }
    static let defaultIDs: [String] = BuiltinTool.allCases.map(\.rawValue)

    var title: String {
        switch self {
        case .webSearch: return tr("بحث الويب", "Web search")
        case .webFetch: return tr("قراءة صفحة", "Read a web page")
        case .calculator: return tr("الحاسبة", "Calculator")
        case .currentTime: return tr("الوقت والتاريخ", "Date & time")
        case .saveMemory: return tr("حفظ في الذاكرة", "Save to memory")
        }
    }

    var subtitle: String {
        switch self {
        case .webSearch: return tr("يدوّر في الإنترنت ويرجع روابط ومقتطفات", "Searches the web and returns links and snippets")
        case .webFetch: return tr("يفتح رابط ويقرأ نصّه", "Opens a URL and reads its text")
        case .calculator: return tr("يحسب العمليات بدقة", "Evaluates math precisely")
        case .currentTime: return tr("يعرف الوقت الحين بأي منطقة", "Current time in any time zone")
        case .saveMemory: return tr("يقترح معلومة يحفظها، وأنت توافق", "Proposes a memory for you to approve")
        }
    }

    var symbol: String {
        switch self {
        case .webSearch: return "magnifyingglass"
        case .webFetch: return "doc.text.magnifyingglass"
        case .calculator: return "function"
        case .currentTime: return "clock"
        case .saveMemory: return "brain.head.profile"
        }
    }

    var spec: LLMToolSpec {
        func schema(_ props: [String: JSONValue], required: [String]) -> JSONValue {
            .object(["type": .string("object"), "properties": .object(props), "required": .array(required.map { .string($0) })])
        }
        let str: (String) -> JSONValue = { .object(["type": .string("string"), "description": .string($0)]) }
        switch self {
        case .webSearch:
            return LLMToolSpec(name: rawValue, description: "Search the web. Returns top results with title, URL and snippet.",
                               parameters: schema(["query": str("Search query")], required: ["query"]))
        case .webFetch:
            return LLMToolSpec(name: rawValue, description: "Fetch a web page (http/https) and return its readable text (truncated).",
                               parameters: schema(["url": str("Absolute URL")], required: ["url"]))
        case .calculator:
            return LLMToolSpec(name: rawValue, description: "Evaluate an arithmetic expression. Supports + - * / ^ % parentheses and sqrt().",
                               parameters: schema(["expression": str("e.g. (1200*3.75)+15%")], required: ["expression"]))
        case .currentTime:
            return LLMToolSpec(name: rawValue, description: "Get the current date and time. Default time zone Asia/Riyadh.",
                               parameters: schema(["timezone": str("IANA time zone, e.g. Asia/Riyadh")], required: []))
        case .saveMemory:
            return LLMToolSpec(name: rawValue, description: "Propose a durable fact or preference about the user to remember. The user approves it before it is used.",
                               parameters: schema(["fact": str("One short fact, in the user's language")], required: ["fact"]))
        }
    }
}

enum ToolRuntime {
    static func webSearch(_ query: String) async -> String {
        var comps = URLComponents(string: "https://html.duckduckgo.com/html/")!
        comps.queryItems = [URLQueryItem(name: "q", value: query)]
        var req = URLRequest(url: comps.url!)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        guard let result = try? await URLSession.shared.data(for: req) else { return "Search failed: network error." }
        let data = result.0
        let html = String(decoding: data, as: UTF8.self)
        let results = parseDuckDuckGo(html)
        if results.isEmpty { return "No results (the search page may be rate-limited). Try web_fetch on a specific site." }
        return results.prefix(8).enumerated().map { i, r in "\(i + 1). \(r.title)\n\(r.url)\n\(r.snippet)" }.joined(separator: "\n\n")
    }

    struct SearchResult { var title: String; var url: String; var snippet: String }

    static func parseDuckDuckGo(_ html: String) -> [SearchResult] {
        var out: [SearchResult] = []
        let blocks = html.components(separatedBy: "class=\"result__a\"").dropFirst()
        for block in blocks {
            guard let hrefRange = block.range(of: "href=\"") else { continue }
            let afterHref = block[hrefRange.upperBound...]
            guard let hrefEnd = afterHref.firstIndex(of: "\"") else { continue }
            var link = String(afterHref[..<hrefEnd]).replacingOccurrences(of: "&amp;", with: "&")
            if let r = link.range(of: "uddg=") {
                let enc = link[r.upperBound...].split(separator: "&").first.map(String.init) ?? ""
                link = enc.removingPercentEncoding ?? enc
            }
            if link.hasPrefix("//") { link = "https:" + link }
            let titleStart = afterHref[hrefEnd...].firstIndex(of: ">").map { afterHref.index(after: $0) }
            var title = ""
            if let ts = titleStart, let te = afterHref[ts...].range(of: "</a>") { title = stripTags(String(afterHref[ts..<te.lowerBound])) }
            var snippet = ""
            if let s = block.range(of: "class=\"result__snippet\""), let gt = block[s.upperBound...].firstIndex(of: ">"),
               let end = block[gt...].range(of: "</a>") {
                snippet = stripTags(String(block[block.index(after: gt)..<end.lowerBound]))
            }
            if link.contains("duckduckgo.com/y.js") { continue } // ads
            out.append(SearchResult(title: title, url: link, snippet: snippet))
        }
        return out
    }

    static func webFetch(_ urlString: String) async -> String {
        guard let url = URL(string: urlString.trimmed), let scheme = url.scheme, ["http", "https"].contains(scheme) else {
            return "Invalid URL."
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 25
        req.setValue("Mozilla/5.0 (iPhone) agentsii", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let ct = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
            var text = String(decoding: data.prefix(2_000_000), as: UTF8.self)
            if ct.contains("html") || text.contains("<html") { text = htmlToText(text) }
            let limit = 12_000
            if text.count > limit { text = String(text.prefix(limit)) + "\n…[truncated]" }
            return "HTTP \(status)\n\(text)"
        } catch {
            return "Fetch failed: \(error.localizedDescription)"
        }
    }

    static func htmlToText(_ html: String) -> String {
        var s = html
        for tag in ["script", "style", "noscript", "svg", "head"] {
            s = s.replacingOccurrences(of: "<\(tag)[^>]*>[\\s\\S]*?</\(tag)>", with: " ", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "<(br|/p|/div|/li|/h[1-6]|/tr)[^>]*>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = stripTags(s)
        s = s.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n\\s*\\n+", with: "\n\n", options: .regularExpression)
        return s.trimmed
    }

    static func stripTags(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmed
    }

    static func currentTime(_ tz: String?) -> String {
        let zone = TimeZone(identifier: (tz?.isEmpty == false ? tz! : "Asia/Riyadh")) ?? TimeZone(identifier: "Asia/Riyadh")!
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "EEEE yyyy-MM-dd HH:mm:ss"
        return "\(f.string(from: Date())) (\(zone.identifier), UTC\(zone.secondsFromGMT() >= 0 ? "+" : "")\(zone.secondsFromGMT() / 3600))"
    }
}

/// Safe arithmetic evaluator (no NSExpression, so bad input can't crash the app).
struct Calculator {
    enum CalcError: Error { case invalid }
    private var chars: [Character] = []
    private var pos = 0

    static func evaluate(_ expression: String) -> String {
        var c = Calculator()
        let cleaned = expression
            .replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "٫", with: ".")
        let latin = String(cleaned.map { ch -> Character in
            if let v = ch.unicodeScalars.first?.value, (0x0660...0x0669).contains(v) {
                return Character(String(v - 0x0660))
            }
            return ch
        })
        c.chars = Array(latin.filter { !$0.isWhitespace })
        do {
            let v = try c.parseExpression()
            guard c.pos == c.chars.count, v.isFinite else { return "Error: invalid expression" }
            if v == v.rounded(), abs(v) < 1e15 { return String(Int64(v)) }
            return String(format: "%.10g", v)
        } catch { return "Error: invalid expression" }
    }

    private mutating func peek() -> Character? { pos < chars.count ? chars[pos] : nil }

    private mutating func parseExpression() throws -> Double {
        var v = try parseTerm()
        while let c = peek(), c == "+" || c == "-" {
            pos += 1
            let rhs = try parseTerm()
            // "x + y%" means x plus y percent of x
            if rhs.isNaN { throw CalcError.invalid }
            v = c == "+" ? v + rhs : v - rhs
        }
        return v
    }

    private mutating func parseTerm() throws -> Double {
        var v = try parsePower()
        while let c = peek(), c == "*" || c == "/" {
            pos += 1
            let rhs = try parsePower()
            if c == "/" { guard rhs != 0 else { throw CalcError.invalid }; v /= rhs } else { v *= rhs }
        }
        return v
    }

    private mutating func parsePower() throws -> Double {
        let base = try parseUnary()
        if peek() == "^" { pos += 1; return pow(base, try parsePower()) }
        return base
    }

    private mutating func parseUnary() throws -> Double {
        if peek() == "-" { pos += 1; return -(try parseUnary()) }
        if peek() == "+" { pos += 1; return try parseUnary() }
        var v = try parsePrimary()
        if peek() == "%" { pos += 1; v /= 100 }
        return v
    }

    private mutating func parsePrimary() throws -> Double {
        if peek() == "(" {
            pos += 1
            let v = try parseExpression()
            guard peek() == ")" else { throw CalcError.invalid }
            pos += 1
            return v
        }
        if peek()?.isLetter == true {
            var name = ""
            while let c = peek(), c.isLetter { name.append(c); pos += 1 }
            guard peek() == "(" else {
                if name == "pi" { return Double.pi }
                throw CalcError.invalid
            }
            let arg = try parsePrimary()
            switch name {
            case "sqrt": return sqrt(arg)
            case "abs": return abs(arg)
            case "round": return arg.rounded()
            case "ln": return log(arg)
            case "log": return log10(arg)
            default: throw CalcError.invalid
            }
        }
        var num = ""
        while let c = peek(), c.isNumber || c == "." { num.append(c); pos += 1 }
        guard let v = Double(num) else { throw CalcError.invalid }
        return v
    }
}
