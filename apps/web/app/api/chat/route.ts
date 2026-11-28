import { isProviderId, isValidModelId } from "@agentsii/core";
import { agent, and, conversation, eq, message, run } from "@agentsii/db";
import { convertToModelMessages, createIdGenerator, createUIMessageStreamResponse, validateUIMessages, type UIMessage } from "ai";
import { start } from "workflow/api";
import { z } from "zod";
import { getConversation, loadMessages, titleFrom } from "@/lib/conversations";
import { db } from "@/lib/db";
import { resolveKey } from "@/lib/keys";
import { rateLimit } from "@/lib/rate-limit";
import { apiUser } from "@/lib/session";
import { runToUIStream } from "@/lib/ui-stream";
import { chatRun } from "@/workflows/chat-run";

export const maxDuration = 300;

const Body = z.object({
  id: z.string().uuid(),
  message: z.object({ id: z.string().min(1).max(100), role: z.literal("user"), parts: z.array(z.any()).min(1).max(50) }).passthrough(),
  provider: z.string(),
  model: z.string(),
  mode: z.enum(["chat", "team"]).default("chat"),
  agentId: z.string().uuid().nullish(),
});

const newMessageId = createIdGenerator({ prefix: "msg", size: 16 });

function err(status: number, code: string, message: string) {
  return Response.json({ error: code, message }, { status });
}

export async function POST(req: Request) {
  const user = await apiUser();
  if (user instanceof Response) return user;

  const rl = rateLimit(`chat:${user.id}`, 30, 60_000);
  if (!rl.ok) return err(429, "rate_limited", `Too many requests. Retry in ${rl.retryAfter}s.`);

  const parsed = Body.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return err(400, "invalid_body", "Invalid request body.");
  const { id, provider, model, mode } = parsed.data;
  const agentId = parsed.data.agentId ?? null;
  if (!isProviderId(provider) || !isValidModelId(model)) return err(400, "invalid_model", "Unknown provider or model.");
  if (!(await resolveKey(user.id, provider))) return err(400, "no_key", "Add an API key for this provider in Settings → Keys.");
  if (agentId) {
    const own = await db().select({ id: agent.id }).from(agent).where(and(eq(agent.id, agentId), eq(agent.userId, user.id))).limit(1);
    if (!own.length) return err(404, "agent_not_found", "Agent not found.");
  }

  let convo = await getConversation(user.id, id);
  const incoming = parsed.data.message as unknown as UIMessage;
  if (!convo) {
    const exists = await db().select({ id: conversation.id }).from(conversation).where(eq(conversation.id, id)).limit(1);
    if (exists.length) return err(404, "not_found", "Conversation not found.");
    [convo] = await db().insert(conversation).values({ id, userId: user.id, title: titleFrom(incoming), provider, model, agentId }).returning();
  }

  const active = await db().select({ id: run.id }).from(run).where(and(eq(run.conversationId, id), eq(run.status, "running"))).limit(1);
  if (active.length) return err(409, "run_active", "A run is still in progress in this chat.");

  const previous = await loadMessages(id);
  let messages: UIMessage[];
  try {
    messages = await validateUIMessages({ messages: [...previous.filter((m) => m.id !== incoming.id), incoming] });
  } catch {
    return err(400, "invalid_message", "Message failed validation.");
  }
  // Data parts (team cards, approvals) are UI-only; the model sees text, reasoning and tool calls.
  const modelMessages = await convertToModelMessages(messages.map((m) => ({ ...m, parts: m.parts.filter((p) => !p.type.startsWith("data-")) })), { ignoreIncompleteToolCalls: true });
  const goal = incoming.parts.map((p) => (p.type === "text" ? p.text : "")).join("\n").trim();

  await db().insert(message).values({ id: incoming.id, conversationId: id, role: "user", parts: incoming.parts }).onConflictDoNothing();
  await db().update(conversation).set({ provider, model, agentId, updatedAt: new Date() }).where(eq(conversation.id, id));
  const messageId = newMessageId();
  const [runRow] = await db().insert(run).values({ userId: user.id, conversationId: id, kind: mode, status: "running", provider, model, agentId, messageId, startedAt: new Date() }).returning({ id: run.id });

  try {
    const wf = await start(chatRun, [{ runId: runRow!.id, userId: user.id, conversationId: id, messageId, mode, agentId, provider, model, messages: modelMessages, goal }]);
    await db().update(run).set({ workflowRunId: wf.runId }).where(eq(run.id, runRow!.id));
    return createUIMessageStreamResponse({
      stream: wf.readable.pipeThrough(runToUIStream({ messageId })),
      headers: { "x-workflow-run-id": wf.runId },
    });
  } catch (e) {
    console.error("[chat] failed to start run", { runId: runRow!.id, error: String((e as Error).message).slice(0, 300) });
    await db().update(run).set({ status: "failed", error: "start_failed", finishedAt: new Date() }).where(eq(run.id, runRow!.id));
    return err(500, "provider_error", "Could not start the run.");
  }
}
