import Foundation

/// A small Codable JSON tree used for tool schemas and MCP payloads.
enum JSONValue: Codable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let n = try? c.decode(Double.self) { self = .number(n); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([JSONValue].self) { self = .array(a); return }
        if let o = try? c.decode([String: JSONValue].self) { self = .object(o); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    /// Foundation representation for JSONSerialization.
    var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n): return n
        case .string(let s): return s
        case .array(let a): return a.map { $0.any }
        case .object(let o): return o.mapValues { $0.any }
        }
    }

    init(any: Any?) {
        switch any {
        case nil: self = .null
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) } else { self = .number(n.doubleValue) }
        case let s as String: self = .string(s)
        case let a as [Any]: self = .array(a.map { JSONValue(any: $0) })
        case let o as [String: Any]: self = .object(o.mapValues { JSONValue(any: $0) })
        default: self = .null
        }
    }

    static let emptyObjectSchema: JSONValue = .object(["type": .string("object"), "properties": .object([:])])

    /// Remove keys that Gemini's OpenAPI-subset schema rejects.
    func sanitizedForGemini() -> JSONValue {
        switch self {
        case .object(let o):
            var out: [String: JSONValue] = [:]
            let banned: Set<String> = ["$schema", "additionalProperties", "$defs", "definitions", "$ref", "default", "examples", "const", "title"]
            for (k, v) in o where !banned.contains(k) { out[k] = v.sanitizedForGemini() }
            return .object(out)
        case .array(let a): return .array(a.map { $0.sanitizedForGemini() })
        default: return self
        }
    }
}

enum JSON {
    static func data(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [])) ?? Data("{}".utf8)
    }
    static func string(_ object: Any, pretty: Bool = false) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let d = try? JSONSerialization.data(withJSONObject: object, options: pretty ? [.prettyPrinted, .withoutEscapingSlashes] : [.withoutEscapingSlashes])
        else { return "\(object)" }
        return String(decoding: d, as: UTF8.self)
    }
    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
    static func object(_ string: String) -> [String: Any]? {
        object(Data(string.utf8))
    }
    /// Pull the first {...} JSON object out of free-form model text.
    static func extractObject(from text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return object(String(text[start...end]))
    }
}
