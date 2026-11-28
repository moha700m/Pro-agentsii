/** Converts the agent's final ModelMessages into persisted UIMessage parts (text, reasoning, tool calls). */
import type { ModelMessage } from "ai";

type Part = Record<string, unknown> & { type: string };

export function modelMessagesToUIParts(messages: ModelMessage[]): Part[] {
  const parts: Part[] = [];
  const byCall = new Map<string, Part>();
  let first = true;
  for (const m of messages) {
    if (m.role === "assistant") {
      if (!first) parts.push({ type: "step-start" });
      first = false;
      const content = typeof m.content === "string" ? [{ type: "text" as const, text: m.content }] : m.content;
      for (const c of content) {
        if (c.type === "text" && c.text) parts.push({ type: "text", text: c.text, state: "done" });
        else if (c.type === "reasoning" && c.text) parts.push({ type: "reasoning", text: c.text, state: "done" });
        else if (c.type === "tool-call") {
          const p: Part = { type: `tool-${c.toolName}`, toolCallId: c.toolCallId, state: "input-available", input: c.input };
          byCall.set(c.toolCallId, p);
          parts.push(p);
        }
      }
    } else if (m.role === "tool") {
      for (const c of m.content) {
        if (c.type !== "tool-result") continue;
        const p = byCall.get(c.toolCallId);
        if (!p) continue;
        const out = c.output as { type: string; value?: unknown; reason?: string };
        if (out.type === "error-text" || out.type === "error-json") { p.state = "output-error"; p.errorText = typeof out.value === "string" ? out.value : JSON.stringify(out.value); }
        else if (out.type === "execution-denied") { p.state = "output-denied"; }
        else { p.state = "output-available"; p.output = out.value; }
      }
    }
  }
  return parts;
}
