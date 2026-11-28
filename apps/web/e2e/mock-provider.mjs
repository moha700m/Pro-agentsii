// Minimal OpenAI-compatible server + tiny MCP server + a test web page, for e2e tests.
// No real provider, no secrets. Behaviour is scripted from the last user message:
//   "calc …"/"احسب …"  → calls the calculator tool, then reports the result
//   "fetch …"/"اجلب …" → calls web_fetch on the local test page (needs approval)
//   "mcp …"            → calls the MCP echo tool (needs approval)
//   planner prompt     → returns a 2-agent team plan JSON
import { createServer } from "node:http";

const PORT = Number(process.env.MOCK_PORT ?? 4010);
const KEY = "sk-mock-agentsii-test";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const textOf = (m) => (typeof m?.content === "string" ? m.content : (m?.content ?? []).map((p) => p.text ?? "").join(""));

function decide(payload) {
  const msgs = payload.messages;
  const system = msgs.filter((m) => m.role === "system").map(textOf).join("\n");
  const last = msgs.at(-1);
  const lastUser = [...msgs].reverse().find((m) => m.role === "user");
  const userText = textOf(lastUser);
  const tools = (payload.tools ?? []).map((t) => t.function.name);

  if (system.includes("orchestrator of agentsii") && system.includes("Return ONLY this JSON")) {
    return { text: JSON.stringify({
      summary: "فريق صغير: باحث يحسب، وكاتب يصيغ.",
      agents: [
        { name: "الحاسب", role: "يحسب الأرقام", systemPrompt: "احسب بدقة باستخدام الآلة الحاسبة.", tools: ["calculator"] },
        { name: "الكاتب", role: "يصيغ الجواب", systemPrompt: "اكتب جواباً مختصراً وواضحاً.", tools: [] },
      ],
      steps: [
        { id: "s1", agent: "الحاسب", task: "احسب 12*7", after: [] },
        { id: "s2", agent: "الكاتب", task: "اكتب فقرة قصيرة عن الفريق", after: [] },
        { id: "s3", agent: "الكاتب", task: "اجمع النتائج", after: ["s1", "s2"] },
      ],
    }) };
  }
  if (last.role === "tool") {
    return { text: `تم. نتيجة الأداة: ${textOf(last).slice(0, 300)}` };
  }
  if (/calc|احسب/i.test(userText) && tools.includes("calculator")) return { tool: { name: "calculator", args: { expression: "12*7" } } };
  if (/fetch|اجلب/i.test(userText) && tools.includes("web_fetch")) return { tool: { name: "web_fetch", args: { url: `http://127.0.0.1:${PORT}/page` } } };
  const mcpTool = tools.find((t) => t.startsWith("mcp_"));
  if (/\bmcp\b/i.test(userText) && mcpTool) return { tool: { name: mcpTool, args: { text: "hello from agentsii" } } };
  if (system.includes("Merge the team's work")) return { text: "الخلاصة النهائية من الفريق: 12×7 = 84، والفريق أنجز المهمة." };
  return { text: `مرحبا! وصلتني رسالتك: «${textOf(last)}». هذا رد تجريبي يتدفق كلمة كلمة.` };
}

async function chat(req, res, payload) {
  const d = decide(payload);
  const base = { id: "chatcmpl-mock", created: Math.floor(Date.now() / 1000), model: payload.model };
  const usage = { prompt_tokens: 12, completion_tokens: 20, total_tokens: 32 };
  if (!payload.stream) {
    const message = d.tool
      ? { role: "assistant", content: null, tool_calls: [{ id: `call_${Date.now()}`, type: "function", function: { name: d.tool.name, arguments: JSON.stringify(d.tool.args) } }] }
      : { role: "assistant", content: d.text };
    res.writeHead(200, { "content-type": "application/json" });
    return res.end(JSON.stringify({ ...base, object: "chat.completion", choices: [{ index: 0, message, finish_reason: d.tool ? "tool_calls" : "stop" }], usage }));
  }
  res.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-cache" });
  const chunk = (delta, finish_reason = null, extra = {}) => res.write(`data: ${JSON.stringify({ ...base, object: "chat.completion.chunk", choices: [{ index: 0, delta, finish_reason }], ...extra })}\n\n`);
  chunk({ role: "assistant", content: "" });
  if (d.tool) {
    chunk({ tool_calls: [{ index: 0, id: `call_${Date.now()}`, type: "function", function: { name: d.tool.name, arguments: JSON.stringify(d.tool.args) } }] });
    chunk({}, "tool_calls", { usage });
  } else {
    for (const word of d.text.split(/(?<= )/)) { chunk({ content: word }); await sleep(30); }
    chunk({}, "stop", { usage });
  }
  res.write("data: [DONE]\n\n");
  res.end();
}

function mcp(res, msg) {
  const reply = (result) => { res.writeHead(200, { "content-type": "application/json" }); res.end(JSON.stringify({ jsonrpc: "2.0", id: msg.id, result })); };
  if (msg.id === undefined) { res.writeHead(202); return res.end(); }
  switch (msg.method) {
    case "initialize": return reply({ protocolVersion: msg.params?.protocolVersion ?? "2025-06-18", capabilities: { tools: {} }, serverInfo: { name: "mock-mcp", version: "1.0.0" } });
    case "tools/list": return reply({ tools: [{ name: "echo", description: "Echo text back", inputSchema: { type: "object", properties: { text: { type: "string" } }, required: ["text"] } }] });
    case "tools/call": return reply({ content: [{ type: "text", text: `echo: ${msg.params?.arguments?.text ?? ""}` }] });
    case "ping": return reply({});
    default:
      res.writeHead(200, { "content-type": "application/json" });
      return res.end(JSON.stringify({ jsonrpc: "2.0", id: msg.id, error: { code: -32601, message: "Method not found" } }));
  }
}

createServer(async (req, res) => {
  if (req.method === "GET" && req.url === "/page") {
    res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
    return res.end("<html><head><title>Test page</title></head><body><h1>agentsii test page</h1><p>The secret word is falcon.</p></body></html>");
  }
  if (req.url === "/mcp") {
    if (req.method !== "POST") { res.writeHead(405); return res.end(); }
    let body = "";
    for await (const c of req) body += c;
    return mcp(res, JSON.parse(body));
  }
  if (req.headers.authorization !== `Bearer ${KEY}`) {
    res.writeHead(401, { "content-type": "application/json" });
    return res.end(JSON.stringify({ error: { message: "Incorrect API key" } }));
  }
  if (req.method === "GET" && req.url === "/v1/models") {
    res.writeHead(200, { "content-type": "application/json" });
    return res.end(JSON.stringify({ data: [{ id: "mock-fast" }, { id: "mock-smart" }] }));
  }
  if (req.method === "POST" && req.url === "/v1/chat/completions") {
    let body = "";
    for await (const c of req) body += c;
    return chat(req, res, JSON.parse(body));
  }
  res.writeHead(404).end();
}).listen(PORT, "127.0.0.1", () => console.log(`mock provider on http://127.0.0.1:${PORT}/v1`));
