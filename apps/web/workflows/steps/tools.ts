import { assertSafeOutboundUrl } from "@agentsii/core";
import { evaluate } from "@agentsii/core/calc";
import { FatalError } from "workflow";
import { env } from "@/lib/env";
import { callServerTool, getServer } from "@/lib/mcp";

export async function calculatorStep({ expression }: { expression: string }) {
  "use step";
  try {
    return { expression, result: evaluate(expression) };
  } catch (e) {
    return { expression, error: (e as Error).message };
  }
}

export async function currentTimeStep({ timezone }: { timezone?: string }) {
  "use step";
  const tz = timezone || "Asia/Riyadh";
  const now = new Date();
  try {
    const local = new Intl.DateTimeFormat("en-CA", { timeZone: tz, dateStyle: "full", timeStyle: "long" }).format(now);
    return { timezone: tz, local, iso: now.toISOString() };
  } catch {
    return { error: `unknown timezone: ${tz}`, iso: now.toISOString() };
  }
}

function htmlToText(html: string) {
  return html
    .replace(/<(script|style|noscript|svg|head)[\s\S]*?<\/\1>/gi, " ")
    .replace(/<br\s*\/?>|<\/(p|div|li|h[1-6]|tr|section|article)>/gi, "\n")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'")
    .replace(/[ \t]+/g, " ").replace(/\n\s*\n+/g, "\n\n").trim();
}

/** Fetches a public URL. Every hop is re-checked by the SSRF guard; size and time are capped. */
export async function webFetchStep({ url }: { url: string }) {
  "use step";
  let target = url;
  for (let hop = 0; hop < 4; hop++) {
    try {
      await assertSafeOutboundUrl(target, { allowPrivate: env.allowPrivateEndpoints });
    } catch (e) {
      return { url: target, error: `blocked: ${(e as Error).message}` };
    }
    const res = await fetch(target, { redirect: "manual", signal: AbortSignal.timeout(15_000), headers: { "user-agent": "agentsii/1.0 (+web_fetch)", accept: "text/html,application/json,text/plain;q=0.9,*/*;q=0.5" } });
    if (res.status >= 300 && res.status < 400 && res.headers.get("location")) {
      target = new URL(res.headers.get("location")!, target).toString();
      continue;
    }
    const type = res.headers.get("content-type") ?? "";
    const reader = res.body?.getReader();
    let bytes = 0;
    const chunks: Uint8Array[] = [];
    while (reader) {
      const { done, value } = await reader.read();
      if (done) break;
      bytes += value.byteLength;
      chunks.push(value);
      if (bytes > 2_000_000) { await reader.cancel(); break; }
    }
    const raw = new TextDecoder().decode(Buffer.concat(chunks));
    const text = /html/i.test(type) ? htmlToText(raw) : raw;
    const title = /<title[^>]*>([\s\S]*?)<\/title>/i.exec(raw)?.[1]?.trim();
    return { url: target, status: res.status, contentType: type.split(";")[0], title, text: text.slice(0, 12_000), truncated: text.length > 12_000 };
  }
  return { url: target, error: "too many redirects" };
}

export async function mcpCallStep(userId: string, serverId: string, toolName: string, args: Record<string, unknown>) {
  "use step";
  const row = await getServer(userId, serverId);
  if (!row || !row.enabled) throw new FatalError("MCP server not available");
  return callServerTool(row, toolName, args);
}
mcpCallStep.maxRetries = 1;
