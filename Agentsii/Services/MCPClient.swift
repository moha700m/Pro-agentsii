import Foundation

/// Minimal MCP client over Streamable HTTP (JSON-RPC 2.0, JSON or SSE responses).
final class MCPClient {
    let url: URL
    private let token: String?
    private var sessionID: String?
    private var protocolVersion = "2025-06-18"
    private var nextID = 1
    private(set) var initialized = false
    private(set) var serverName = ""

    init(url: URL, token: String?) {
        self.url = url
        self.token = (token?.isEmpty ?? true) ? nil : token
    }

    struct RPCError: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    private func makeRequest(body: [String: Any]) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let sessionID { req.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id") }
        if initialized { req.setValue(protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version") }
        req.httpBody = JSON.data(body)
        return req
    }

    /// Parse either a JSON body or an SSE stream and return the JSON-RPC message with the given id.
    static func extractResponse(data: Data, contentType: String, id: Int) -> [String: Any]? {
        if !contentType.contains("event-stream"), let obj = JSON.object(data) { return obj }
        let text = String(decoding: data, as: UTF8.self)
        var buffer = ""
        var found: [String: Any]?
        func flush() {
            defer { buffer = "" }
            guard !buffer.isEmpty, let obj = JSON.object(buffer) else { return }
            if (obj["id"] as? Int) == id || (obj["id"] as? String) == String(id) { found = obj }
        }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line.hasPrefix("data:") {
                buffer += line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            } else if line.isEmpty {
                flush()
            }
        }
        flush()
        if found == nil, let obj = JSON.object(data) { return obj }
        return found
    }

    @discardableResult
    func rpc(_ method: String, params: [String: Any] = [:]) async throws -> [String: Any] {
        let id = nextID
        nextID += 1
        let req = makeRequest(body: ["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        let (data, resp) = try await URLSession.shared.data(for: req)
        let http = resp as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        if let sid = http?.value(forHTTPHeaderField: "Mcp-Session-Id"), !sid.isEmpty { sessionID = sid }
        if status == 401 || status == 403 {
            throw RPCError(message: tr("الخادم يطلب توكن صحيح (\(status))", "Server needs a valid token (\(status))"))
        }
        if status == 404, sessionID != nil, initialized {
            // Session expired: start over once.
            sessionID = nil; initialized = false
            try await initialize()
            return try await rpc(method, params: params)
        }
        guard (200..<300).contains(status) else {
            throw RPCError(message: "MCP HTTP \(status): \(String(decoding: data.prefix(300), as: UTF8.self))")
        }
        let ct = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
        guard let msg = Self.extractResponse(data: data, contentType: ct, id: id) else {
            throw RPCError(message: tr("رد غير مفهوم من خادم MCP", "Unreadable MCP response"))
        }
        if let err = msg["error"] as? [String: Any] {
            throw RPCError(message: "MCP: \(err["message"] as? String ?? "error")")
        }
        return msg["result"] as? [String: Any] ?? [:]
    }

    private func notify(_ method: String) async {
        let req = makeRequest(body: ["jsonrpc": "2.0", "method": method])
        _ = try? await URLSession.shared.data(for: req)
    }

    func initialize() async throws {
        let result = try await rpc("initialize", params: [
            "protocolVersion": protocolVersion,
            "capabilities": [String: Any](),
            "clientInfo": ["name": "agentsii-ios", "version": "1.0"],
        ])
        if let v = result["protocolVersion"] as? String { protocolVersion = v }
        serverName = (result["serverInfo"] as? [String: Any])?["name"] as? String ?? ""
        initialized = true
        await notify("notifications/initialized")
    }

    func listTools() async throws -> [MCPToolInfo] {
        if !initialized { try await initialize() }
        var tools: [MCPToolInfo] = []
        var cursor: String?
        repeat {
            var params: [String: Any] = [:]
            if let cursor { params["cursor"] = cursor }
            let result = try await rpc("tools/list", params: params)
            for t in result["tools"] as? [[String: Any]] ?? [] {
                guard let name = t["name"] as? String else { continue }
                let schema = t["inputSchema"].map { JSONValue(any: $0) } ?? .emptyObjectSchema
                tools.append(MCPToolInfo(name: name, description: t["description"] as? String ?? "", inputSchema: schema))
            }
            cursor = result["nextCursor"] as? String
        } while cursor != nil && tools.count < 500
        return tools
    }

    /// Returns (text, isError).
    func callTool(name: String, arguments: [String: Any]) async throws -> (String, Bool) {
        if !initialized { try await initialize() }
        let result = try await rpc("tools/call", params: ["name": name, "arguments": arguments])
        var parts: [String] = []
        for c in result["content"] as? [[String: Any]] ?? [] {
            switch c["type"] as? String {
            case "text": parts.append(c["text"] as? String ?? "")
            case "resource":
                if let r = c["resource"] as? [String: Any] { parts.append(r["text"] as? String ?? (r["uri"] as? String ?? "")) }
            case "image": parts.append("[image]")
            default: break
            }
        }
        if parts.isEmpty, let structured = result["structuredContent"] { parts.append(JSON.string(structured)) }
        return (parts.joined(separator: "\n"), result["isError"] as? Bool ?? false)
    }
}
