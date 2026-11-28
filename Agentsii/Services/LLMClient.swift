import Foundation

// MARK: - Provider-neutral types

struct LLMToolCall: Hashable {
    var id: String
    var name: String
    var arguments: String          // raw JSON text
    var thoughtSignature: String?  // Gemini 3 requires echoing this back
}

struct LLMToolSpec {
    var name: String
    var description: String
    var parameters: JSONValue
}

struct LLMMessage {
    enum Role: String { case user, assistant, tool }
    var role: Role
    var content: String
    var toolCalls: [LLMToolCall] = []
    var toolCallID: String?
    var toolName: String?
}

enum LLMEvent: Equatable {
    case text(String)
    case reasoning(String)
    case toolCall(LLMToolCall)
    case usage(input: Int, output: Int)
}

struct LLMRequest {
    var account: ProviderAccount
    var apiKey: String
    var model: String
    var system: String
    var messages: [LLMMessage]
    var tools: [LLMToolSpec]
    var temperature: Double?
}

struct LLMError: LocalizedError {
    var message: String
    var status: Int = 0
    var errorDescription: String? { message }
}

// MARK: - Streaming parsers (pure, unit-tested)

/// OpenAI-compatible `chat/completions` SSE parser (OpenAI, OpenRouter, Venice, custom).
struct OpenAIStreamParser {
    private var pending: [Int: LLMToolCall] = [:]
    private(set) var finished = false

    /// Feed one SSE line; returns the events it produced.
    mutating func consume(line: String) -> [LLMEvent] {
        guard line.hasPrefix("data:") else { return [] }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { finished = true; return flush() }
        guard let obj = JSON.object(payload) else { return [] }
        var events: [LLMEvent] = []
        if let usage = obj["usage"] as? [String: Any] {
            let i = usage["prompt_tokens"] as? Int ?? 0
            let o = usage["completion_tokens"] as? Int ?? 0
            if i + o > 0 { events.append(.usage(input: i, output: o)) }
        }
        guard let choices = obj["choices"] as? [[String: Any]], let choice = choices.first else { return events }
        if let delta = choice["delta"] as? [String: Any] {
            if let r = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String), !r.isEmpty {
                events.append(.reasoning(r))
            }
            if let c = delta["content"] as? String, !c.isEmpty { events.append(.text(c)) }
            if let calls = delta["tool_calls"] as? [[String: Any]] {
                for call in calls {
                    let index = call["index"] as? Int ?? 0
                    var current = pending[index] ?? LLMToolCall(id: "", name: "", arguments: "")
                    if let id = call["id"] as? String, !id.isEmpty { current.id = id }
                    if let fn = call["function"] as? [String: Any] {
                        if let n = fn["name"] as? String, !n.isEmpty { current.name += n }
                        if let a = fn["arguments"] as? String { current.arguments += a }
                    }
                    pending[index] = current
                }
            }
        }
        if let reason = choice["finish_reason"] as? String, !reason.isEmpty {
            events.append(contentsOf: flush())
        }
        return events
    }

    mutating func flush() -> [LLMEvent] {
        let calls = pending.keys.sorted().compactMap { pending[$0] }.filter { !$0.name.isEmpty }
        pending.removeAll()
        return calls.enumerated().map { i, c in
            var c = c
            if c.id.isEmpty { c.id = "call_\(i)_\(UUID().uuidString.prefix(6))" }
            return .toolCall(c)
        }
    }
}

/// Anthropic Messages API SSE parser.
struct AnthropicStreamParser {
    private var blocks: [Int: LLMToolCall] = [:]
    private var inputTokens = 0

    mutating func consume(line: String) -> [LLMEvent] {
        guard line.hasPrefix("data:"), let obj = JSON.object(String(line.dropFirst(5)).trimmed) else { return [] }
        let type = obj["type"] as? String ?? ""
        switch type {
        case "message_start":
            if let msg = obj["message"] as? [String: Any], let u = msg["usage"] as? [String: Any] {
                inputTokens = u["input_tokens"] as? Int ?? 0
            }
            return []
        case "content_block_start":
            let index = obj["index"] as? Int ?? 0
            if let block = obj["content_block"] as? [String: Any], block["type"] as? String == "tool_use" {
                blocks[index] = LLMToolCall(id: block["id"] as? String ?? "", name: block["name"] as? String ?? "", arguments: "")
            }
            return []
        case "content_block_delta":
            let index = obj["index"] as? Int ?? 0
            guard let delta = obj["delta"] as? [String: Any] else { return [] }
            switch delta["type"] as? String {
            case "text_delta": return [.text(delta["text"] as? String ?? "")]
            case "thinking_delta": return [.reasoning(delta["thinking"] as? String ?? "")]
            case "input_json_delta":
                blocks[index]?.arguments += delta["partial_json"] as? String ?? ""
                return []
            default: return []
            }
        case "content_block_stop":
            let index = obj["index"] as? Int ?? 0
            if var call = blocks.removeValue(forKey: index) {
                if call.arguments.trimmed.isEmpty { call.arguments = "{}" }
                return [.toolCall(call)]
            }
            return []
        case "message_delta":
            if let u = obj["usage"] as? [String: Any] {
                return [.usage(input: inputTokens, output: u["output_tokens"] as? Int ?? 0)]
            }
            return []
        case "error":
            let msg = (obj["error"] as? [String: Any])?["message"] as? String ?? "Anthropic error"
            return [.text("\n\n⚠︎ \(msg)")]
        default:
            return []
        }
    }
}

/// Gemini `streamGenerateContent?alt=sse` parser.
struct GeminiStreamParser {
    mutating func consume(line: String) -> [LLMEvent] {
        guard line.hasPrefix("data:"), let obj = JSON.object(String(line.dropFirst(5)).trimmed) else { return [] }
        var events: [LLMEvent] = []
        if let cands = obj["candidates"] as? [[String: Any]], let content = cands.first?["content"] as? [String: Any],
           let parts = content["parts"] as? [[String: Any]] {
            for part in parts {
                if let fc = part["functionCall"] as? [String: Any] {
                    let args = fc["args"] ?? [String: Any]()
                    events.append(.toolCall(LLMToolCall(id: "gem_\(UUID().uuidString.prefix(8))",
                                                        name: fc["name"] as? String ?? "",
                                                        arguments: JSON.string(args),
                                                        thoughtSignature: part["thoughtSignature"] as? String)))
                } else if let t = part["text"] as? String {
                    if part["thought"] as? Bool == true { events.append(.reasoning(t)) } else { events.append(.text(t)) }
                }
            }
        }
        if let u = obj["usageMetadata"] as? [String: Any] {
            let i = u["promptTokenCount"] as? Int ?? 0
            let o = u["candidatesTokenCount"] as? Int ?? 0
            if i + o > 0 { events.append(.usage(input: i, output: o)) }
        }
        return events
    }
}

// MARK: - Client

enum LLMClient {
    static func trimmedBase(_ s: String) -> String {
        var b = s.trimmed
        while b.hasSuffix("/") { b.removeLast() }
        return b
    }

    static func stream(_ r: LLMRequest) -> AsyncThrowingStream<LLMEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try buildRequest(r)
                    let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if !(200..<300).contains(status) {
                        var body = ""
                        for try await line in bytes.lines { body += line; if body.count > 4000 { break } }
                        throw LLMError(message: describeHTTPError(status: status, body: body), status: status)
                    }
                    var openAI = OpenAIStreamParser()
                    var anthropic = AnthropicStreamParser()
                    var gemini = GeminiStreamParser()
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        let events: [LLMEvent]
                        switch r.account.kind {
                        case .anthropic: events = anthropic.consume(line: line)
                        case .google: events = gemini.consume(line: line)
                        default: events = openAI.consume(line: line)
                        }
                        for e in events { continuation.yield(e) }
                    }
                    if r.account.kind.isOpenAICompatible && !openAI.finished {
                        for e in openAI.flush() { continuation.yield(e) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func describeHTTPError(status: Int, body: String) -> String {
        var msg = body
        if let obj = JSON.object(body) {
            if let e = obj["error"] as? [String: Any], let m = e["message"] as? String { msg = m }
            else if let e = obj["error"] as? String { msg = e }
            else if let m = obj["message"] as? String { msg = m }
        }
        let prefix: String
        switch status {
        case 401, 403: prefix = tr("المفتاح غير صحيح أو ما له صلاحية", "Key rejected")
        case 404: prefix = tr("النموذج أو الرابط غير موجود", "Model or URL not found")
        case 429: prefix = tr("وصلت حد الاستخدام عند المزوّد", "Rate limited by provider")
        case 400: prefix = tr("المزوّد رفض الطلب", "Provider rejected the request")
        default: prefix = tr("خطأ من المزوّد", "Provider error")
        }
        return "\(prefix) (\(status)): \(msg.prefix(400))"
    }

    // MARK: Request builders

    static func buildRequest(_ r: LLMRequest) throws -> URLRequest {
        let base = trimmedBase(r.account.baseURL.isEmpty ? r.account.kind.defaultBaseURL : r.account.baseURL)
        switch r.account.kind {
        case .anthropic: return try anthropicRequest(r, base: base)
        case .google: return try geminiRequest(r, base: base)
        default: return try openAIRequest(r, base: base)
        }
    }

    private static func url(_ s: String) throws -> URL {
        guard let u = URL(string: s), u.scheme?.hasPrefix("http") == true else {
            throw LLMError(message: tr("رابط المزوّد غير صالح: ", "Invalid provider URL: ") + s)
        }
        return u
    }

    static func openAIRequest(_ r: LLMRequest, base: String) throws -> URLRequest {
        var req = URLRequest(url: try url(base + "/chat/completions"))
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !r.apiKey.isEmpty { req.setValue("Bearer \(r.apiKey)", forHTTPHeaderField: "Authorization") }
        if r.account.kind == .openrouter {
            req.setValue("https://github.com/moha700m/Pro-agentsii", forHTTPHeaderField: "HTTP-Referer")
            req.setValue("agentsii", forHTTPHeaderField: "X-Title")
        }
        var messages: [[String: Any]] = []
        if !r.system.isEmpty { messages.append(["role": "system", "content": r.system]) }
        for m in r.messages {
            switch m.role {
            case .user: messages.append(["role": "user", "content": m.content])
            case .assistant:
                var d: [String: Any] = ["role": "assistant", "content": m.content]
                if !m.toolCalls.isEmpty {
                    d["tool_calls"] = m.toolCalls.map { ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": $0.arguments.isEmpty ? "{}" : $0.arguments]] as [String: Any] }
                }
                messages.append(d)
            case .tool:
                messages.append(["role": "tool", "tool_call_id": m.toolCallID ?? "", "content": m.content])
            }
        }
        var body: [String: Any] = ["model": r.model, "messages": messages, "stream": true]
        if let t = r.temperature { body["temperature"] = t }
        if r.account.kind == .openai || r.account.kind == .openrouter { body["stream_options"] = ["include_usage": true] }
        if !r.tools.isEmpty {
            body["tools"] = r.tools.map { ["type": "function", "function": ["name": $0.name, "description": $0.description, "parameters": $0.parameters.any]] as [String: Any] }
        }
        req.httpBody = JSON.data(body)
        return req
    }

    static func anthropicRequest(_ r: LLMRequest, base: String) throws -> URLRequest {
        let root = base.hasSuffix("/v1") ? String(base.dropLast(3)) : base
        var req = URLRequest(url: try url(root + "/v1/messages"))
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(r.apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        var messages: [[String: Any]] = []
        func append(role: String, block: [String: Any]) {
            if var last = messages.last, last["role"] as? String == role, var blocks = last["content"] as? [[String: Any]] {
                blocks.append(block); last["content"] = blocks; messages[messages.count - 1] = last
            } else {
                messages.append(["role": role, "content": [block]])
            }
        }
        for m in r.messages {
            switch m.role {
            case .user: append(role: "user", block: ["type": "text", "text": m.content.isEmpty ? "." : m.content])
            case .assistant:
                if !m.content.isEmpty { append(role: "assistant", block: ["type": "text", "text": m.content]) }
                for c in m.toolCalls {
                    append(role: "assistant", block: ["type": "tool_use", "id": c.id, "name": c.name, "input": JSON.object(c.arguments) ?? [String: Any]()])
                }
            case .tool:
                append(role: "user", block: ["type": "tool_result", "tool_use_id": m.toolCallID ?? "", "content": m.content])
            }
        }
        var body: [String: Any] = ["model": r.model, "max_tokens": 8192, "messages": messages, "stream": true]
        if !r.system.isEmpty { body["system"] = r.system }
        if let t = r.temperature { body["temperature"] = min(max(t, 0), 1) }
        if !r.tools.isEmpty {
            body["tools"] = r.tools.map { ["name": $0.name, "description": $0.description, "input_schema": $0.parameters.any] as [String: Any] }
        }
        req.httpBody = JSON.data(body)
        return req
    }

    static func geminiRequest(_ r: LLMRequest, base: String) throws -> URLRequest {
        let model = r.model.hasPrefix("models/") ? String(r.model.dropFirst(7)) : r.model
        var req = URLRequest(url: try url(base + "/v1beta/models/\(model):streamGenerateContent?alt=sse"))
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(r.apiKey, forHTTPHeaderField: "x-goog-api-key")
        var contents: [[String: Any]] = []
        func append(role: String, part: [String: Any]) {
            if var last = contents.last, last["role"] as? String == role, var parts = last["parts"] as? [[String: Any]] {
                parts.append(part); last["parts"] = parts; contents[contents.count - 1] = last
            } else {
                contents.append(["role": role, "parts": [part]])
            }
        }
        for m in r.messages {
            switch m.role {
            case .user: append(role: "user", part: ["text": m.content.isEmpty ? "." : m.content])
            case .assistant:
                if !m.content.isEmpty { append(role: "model", part: ["text": m.content]) }
                for c in m.toolCalls {
                    var p: [String: Any] = ["functionCall": ["name": c.name, "args": JSON.object(c.arguments) ?? [String: Any]()]]
                    if let sig = c.thoughtSignature { p["thoughtSignature"] = sig }
                    append(role: "model", part: p)
                }
            case .tool:
                append(role: "user", part: ["functionResponse": ["name": m.toolName ?? "", "response": ["result": m.content]]])
            }
        }
        var body: [String: Any] = ["contents": contents]
        if !r.system.isEmpty { body["systemInstruction"] = ["parts": [["text": r.system]]] }
        if let t = r.temperature { body["generationConfig"] = ["temperature": t] }
        if !r.tools.isEmpty {
            body["tools"] = [["functionDeclarations": r.tools.map { ["name": $0.name, "description": $0.description, "parameters": $0.parameters.sanitizedForGemini().any] as [String: Any] }]]
        }
        req.httpBody = JSON.data(body)
        return req
    }

    // MARK: Model listing

    static func listModels(account: ProviderAccount, apiKey: String) async throws -> [String] {
        let base = trimmedBase(account.baseURL.isEmpty ? account.kind.defaultBaseURL : account.baseURL)
        var req: URLRequest
        switch account.kind {
        case .anthropic:
            let root = base.hasSuffix("/v1") ? String(base.dropLast(3)) : base
            req = URLRequest(url: try url(root + "/v1/models?limit=100"))
            req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .google:
            req = URLRequest(url: try url(base + "/v1beta/models?pageSize=200"))
            req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        default:
            req = URLRequest(url: try url(base + "/models"))
            if !apiKey.isEmpty { req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        }
        req.timeoutInterval = 30
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw LLMError(message: describeHTTPError(status: status, body: String(decoding: data, as: UTF8.self)), status: status)
        }
        let obj: Any = (try? JSONSerialization.jsonObject(with: data)) ?? [String: Any]()
        var ids: [String] = []
        if account.kind == .google, let d = obj as? [String: Any], let models = d["models"] as? [[String: Any]] {
            for m in models {
                let methods = m["supportedGenerationMethods"] as? [String] ?? []
                guard methods.contains("generateContent"), var name = m["name"] as? String else { continue }
                if name.hasPrefix("models/") { name.removeFirst(7) }
                ids.append(name)
            }
        } else if let d = obj as? [String: Any], let list = d["data"] as? [[String: Any]] {
            ids = list.compactMap { $0["id"] as? String }
            if account.kind == .venice {
                // Venice lists image/tts models too; keep text ones.
                ids = list.filter { ($0["type"] as? String ?? "text") == "text" }.compactMap { $0["id"] as? String }
            }
        } else if let list = obj as? [[String: Any]] {
            ids = list.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
        }
        return Array(Set(ids)).sorted()
    }
}
