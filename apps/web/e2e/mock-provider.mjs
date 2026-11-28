// Minimal OpenAI-compatible server used by e2e tests (no real provider, no secrets).
import { createServer } from "node:http";

const PORT = Number(process.env.MOCK_PORT ?? 4010);
const KEY = "sk-mock-agentsii-test";

createServer(async (req, res) => {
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
    const payload = JSON.parse(body);
    const last = payload.messages.at(-1);
    const text = typeof last.content === "string" ? last.content : last.content.map((p) => p.text ?? "").join("");
    const reply = `مرحبا! وصلتني رسالتك: «${text}». هذا رد تجريبي يتدفق كلمة كلمة.`;
    res.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-cache" });
    const base = { id: "chatcmpl-mock", object: "chat.completion.chunk", created: Math.floor(Date.now() / 1000), model: payload.model };
    res.write(`data: ${JSON.stringify({ ...base, choices: [{ index: 0, delta: { role: "assistant", content: "" }, finish_reason: null }] })}\n\n`);
    for (const word of reply.split(/(?<= )/)) {
      res.write(`data: ${JSON.stringify({ ...base, choices: [{ index: 0, delta: { content: word }, finish_reason: null }] })}\n\n`);
      await new Promise((r) => setTimeout(r, 30));
    }
    res.write(`data: ${JSON.stringify({ ...base, choices: [{ index: 0, delta: {}, finish_reason: "stop" }], usage: { prompt_tokens: 12, completion_tokens: 20, total_tokens: 32 } })}\n\n`);
    res.write("data: [DONE]\n\n");
    return res.end();
  }
  res.writeHead(404).end();
}).listen(PORT, "127.0.0.1", () => console.log(`mock provider on http://127.0.0.1:${PORT}/v1`));
