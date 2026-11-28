import Testing
import Foundation
@testable import Agentsii

struct StreamParserTests {
    @Test func openAITextAndToolCalls() {
        var p = OpenAIStreamParser()
        var events: [LLMEvent] = []
        let lines = [
            #"data: {"choices":[{"index":0,"delta":{"role":"assistant","content":"هلا"}}]}"#,
            #"data: {"choices":[{"index":0,"delta":{"content":" والله"}}]}"#,
            #"data: {"choices":[{"index":0,"delta":{"reasoning":"thinking"}}]}"#,
            #"data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"current_time","arguments":"{\"tz\":"}}]}}]}"#,
            #"data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\"Asia/Riyadh\"}"}}]}}]}"#,
            #"data: {"choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}"#,
            "data: [DONE]",
        ]
        for l in lines { events += p.consume(line: l) }
        #expect(events.contains(.text("هلا")))
        #expect(events.contains(.reasoning("thinking")))
        let calls = events.compactMap { e -> LLMToolCall? in if case .toolCall(let c) = e { return c }; return nil }
        #expect(calls.count == 1)
        #expect(calls.first?.name == "current_time")
        #expect(calls.first?.arguments == #"{"tz":"Asia/Riyadh"}"#)
    }

    @Test func anthropicToolUse() {
        var p = AnthropicStreamParser()
        var events: [LLMEvent] = []
        let lines = [
            #"data: {"type":"message_start","message":{"usage":{"input_tokens":12}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"tu_1","name":"calculator"}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"expression\":"}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"\"2+2\"}"}}"#,
            #"data: {"type":"content_block_stop","index":1}"#,
            #"data: {"type":"message_delta","delta":{},"usage":{"output_tokens":7}}"#,
        ]
        for l in lines { events += p.consume(line: l) }
        #expect(events.contains(.text("Hi")))
        #expect(events.contains(.toolCall(LLMToolCall(id: "tu_1", name: "calculator", arguments: #"{"expression":"2+2"}"#))))
        #expect(events.contains(.usage(input: 12, output: 7)))
    }

    @Test func geminiParts() {
        var p = GeminiStreamParser()
        let e = p.consume(line: #"data: {"candidates":[{"content":{"parts":[{"text":"مرحبا"},{"functionCall":{"name":"web_search","args":{"query":"x"}}}]}}]}"#)
        #expect(e.first == .text("مرحبا"))
        if case .toolCall(let c) = e.last { #expect(c.name == "web_search") } else { Issue.record("no tool call") }
    }
}

struct ToolTests {
    @Test(arguments: [("2+2", "4"), ("(1200*3.75)", "4500"), ("10/4", "2.5"), ("2^10", "1024"), ("100*15%", "15"), ("sqrt(81)", "9"), ("٢+٣", "5"), ("1/0", "Error: invalid expression"), ("2+", "Error: invalid expression")])
    func calculator(_ input: String, _ expected: String) {
        #expect(Calculator.evaluate(input) == expected)
    }

    @Test func duckDuckGoParsing() {
        let html = ##"<a rel="nofollow" class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Fa&rut=x">Example <b>A</b></a><a class="result__snippet" href="#">Snippet &amp; more</a>"##
        let r = ToolRuntime.parseDuckDuckGo(html)
        #expect(r.first?.url == "https://example.com/a")
        #expect(r.first?.title == "Example A")
        #expect(r.first?.snippet == "Snippet & more")
    }

    @Test func htmlToText() {
        let t = ToolRuntime.htmlToText("<html><head><title>x</title></head><body><script>bad()</script><p>Hello</p><p>World</p></body></html>")
        #expect(t.contains("Hello"))
        #expect(!t.contains("bad()"))
    }

    @Test func mcpSSEExtraction() {
        let body = "event: message\ndata: {\"jsonrpc\":\"2.0\",\"id\":3,\"result\":{\"tools\":[]}}\n\n"
        let msg = MCPClient.extractResponse(data: Data(body.utf8), contentType: "text/event-stream", id: 3)
        #expect(msg?["result"] != nil)
    }
}

struct MarkdownTests {
    @Test func blocks() {
        let md = "## عنوان\n- نقطة\n1. أول\n```html\n<html></html>\n```\nنص عادي"
        let b = MarkdownParser.parse(md)
        #expect(b.first == .heading(2, "عنوان"))
        #expect(b.contains(.bullet("نقطة")))
        #expect(b.contains(.numbered("1", "أول")))
        #expect(b.contains(.code("html", "<html></html>")))
        #expect(MarkdownParser.firstPreviewable(in: md) == "<html></html>")
    }

    @Test func rtlDetection() {
        #expect("مرحبا hello".startsRTL)
        #expect(!"hello مرحبا".startsRTL)
    }
}

@MainActor
struct EngineTests {
    @Test func mentions() {
        let a = Agent(name: "الباحث")
        let b = Agent(name: "Writer")
        let found = AppStore.mentionedMembers(in: "يا @الباحث دوّر لي", members: [a, b])
        #expect(found.map(\.name) == ["الباحث"])
    }

    @Test func requestBodies() throws {
        let acct = ProviderAccount(kind: .anthropic, name: "A", baseURL: "https://api.anthropic.com")
        let req = LLMRequest(account: acct, apiKey: "k", model: "claude", system: "sys",
                             messages: [LLMMessage(role: .user, content: "hi"),
                                        LLMMessage(role: .assistant, content: "", toolCalls: [LLMToolCall(id: "t1", name: "calculator", arguments: "{\"expression\":\"1+1\"}")]),
                                        LLMMessage(role: .tool, content: "2", toolCallID: "t1", toolName: "calculator")],
                             tools: [BuiltinTool.calculator.spec], temperature: 0.5)
        let r = try LLMClient.buildRequest(req)
        #expect(r.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        let body = try #require(JSON.object(r.httpBody ?? Data()))
        let msgs = try #require(body["messages"] as? [[String: Any]])
        #expect(msgs.count == 3)
        #expect(msgs[2]["role"] as? String == "user")
    }

    @Test func toolNameSanitized() {
        let s = MCPServer(name: "x", url: "https://x")
        let n = AppStore.mcpToolName(server: s, tool: "read wiki/structure")
        #expect(n.hasPrefix("mcp_"))
        #expect(!n.contains(" ") && !n.contains("/"))
        #expect(n.count <= 64)
    }
}

@MainActor
struct AutoModeTests {
    @Test func parsesFencedPlanWithThinking() {
        let raw = """
        <think>hmm</think>
        Sure! ```json
        {"summary":"فريق صغير","agents":[{"name":"الباحث","role":"يبحث","tools":["web_search","bogus_tool"]}],"steps":[{"id":"s1","agent":"الباحث","task":"ابحث","after":[]}]}
        ```
        """
        let obj = AppStore.parsePlanJSON(raw)
        #expect(obj != nil)
        #expect((obj?["agents"] as? [[String: Any]])?.count == 1)
        #expect(AppStore.parsePlanJSON("no json here") == nil)
        #expect(AppStore.parsePlanJSON(#"{"foo":1}"#) == nil)
    }

    @Test func sanitizesAndCapsPlan() {
        let store = AppStore()
        var agents: [[String: Any]] = []
        for i in 0..<6 { agents.append(["name": "A\(i)", "role": "r", "tools": ["calculator", "nope"], "model": "not-a-model"]) }
        var steps: [[String: Any]] = []
        for i in 0..<9 { steps.append(["id": "s\(i)", "agent": "A\(i % 6)", "task": "t\(i)", "after": i == 0 ? ["s5"] : ["s\(i - 1)"]]) }
        var plan = AutoPlan(goal: "g")
        store.buildPlan(&plan, from: ["summary": "x", "agents": agents, "steps": steps], maxAgents: 3, maxSteps: 4)
        #expect(plan.agents.count <= 3)
        #expect(plan.steps.count == 4)
        #expect(plan.steps[0].after.isEmpty)          // forward reference dropped
        #expect(plan.steps[1].after == ["s0"])
        #expect(plan.agents.allSatisfy { $0.toolIDs == ["calculator"] && $0.model == nil })
        #expect(AutoPlan.estimate(agents: plan.agents, steps: plan.steps) > 0)
    }

    @Test func detectsNeedsHelp() {
        #expect(AppStore.needsHelp(in: "done\nNEEDS_HELP: a lawyer") == "a lawyer")
        #expect(AppStore.needsHelp(in: "all good") == nil)
    }

    @Test func oldConversationDecodesWithoutMode() throws {
        let c = Conversation()
        var obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as! [String: Any]
        obj.removeValue(forKey: "mode")
        let back = try JSONDecoder().decode(Conversation.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(back.isAuto == false)
    }
}

struct MarkdownTableTests {
    @Test func parsesPipeTable() {
        let md = "قبل\n| البند | المبلغ |\n|---|---:|\n| السكن | 1200 |\n| الأكل | 750 |\nبعد"
        let blocks = MarkdownParser.parse(md)
        #expect(blocks.count == 3)
        if case .table(let rows) = blocks[1] {
            #expect(rows.count == 3)
            #expect(rows[0] == ["البند", "المبلغ"])
            #expect(rows[2] == ["الأكل", "750"])
        } else { Issue.record("expected table") }
    }
}
