import { isProviderId, isValidModelId } from "@agentsii/core";
import { conversation, eq, message, run } from "@agentsii/db";
import {
  convertToModelMessages, createIdGenerator, createUIMessageStreamResponse, streamText, toUIMessageStream,
  validateUIMessages, type UIMessage,
} from "ai";
import { z } from "zod";
import { getConversation, loadMessages, titleFrom } from "@/lib/conversations";
import { db } from "@/lib/db";
import { resolveKey } from "@/lib/keys";
import { createModel } from "@/lib/models";
import { BASE_INSTRUCTIONS } from "@/lib/prompts";
import { rateLimit } from "@/lib/rate-limit";
import { apiUser } from "@/lib/session";

export const maxDuration = 300;

const Body = z.object({
  id: z.string().uuid(),
  message: z.object({ id: z.string().min(1).max(100), role: z.literal("user"), parts: z.array(z.any()).min(1).max(50) }).passthrough(),
  provider: z.string(),
  model: z.string(),
});

function err(status: number, code: string, message: string) {
  return Response.json({ error: code, message }, { status });
}

/** Never forward raw provider errors (they can echo request details); map to a safe code the UI localizes. */
function safeError(e: unknown): string {
  const err = e as { statusCode?: number; lastError?: { statusCode?: number } };
  const status = err?.statusCode ?? err?.lastError?.statusCode;
  const msg = `${status ?? ""} ${e instanceof Error ? e.message : String(e)}`;
  const code =
    /401|403|unauthori[sz]ed|forbidden|invalid.*key|incorrect api key/i.test(msg) ? "provider_auth"
    : /402|payment required|insufficient (funds|balance|credit)/i.test(msg) ? "provider_balance"
    : /429|rate limit|quota/i.test(msg) ? "provider_rate_limit"
    : /404|not found|does not exist|unknown model/i.test(msg) ? "provider_model"
    : "provider_error";
  return JSON.stringify({ error: code });
}

export async function POST(req: Request) {
  const user = await apiUser();
  if (user instanceof Response) return user;

  const rl = rateLimit(`chat:${user.id}`, 30, 60_000);
  if (!rl.ok) return err(429, "rate_limited", `Too many requests. Retry in ${rl.retryAfter}s.`);

  const parsed = Body.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return err(400, "invalid_body", "Invalid request body.");
  const { id, provider, model } = parsed.data;
  if (!isProviderId(provider) || !isValidModelId(model)) return err(400, "invalid_model", "Unknown provider or model.");

  const creds = await resolveKey(user.id, provider);
  if (!creds) return err(400, "no_key", "Add an API key for this provider in Settings → Keys.");

  let convo = await getConversation(user.id, id);
  const incoming = parsed.data.message as unknown as UIMessage;
  if (!convo) {
    const exists = await db().select({ id: conversation.id }).from(conversation).where(eq(conversation.id, id)).limit(1);
    if (exists.length) return err(404, "not_found", "Conversation not found.");
    [convo] = await db().insert(conversation).values({ id, userId: user.id, title: titleFrom(incoming), provider, model }).returning();
  }

  const previous = await loadMessages(id);
  let messages: UIMessage[];
  try {
    messages = await validateUIMessages({ messages: [...previous.filter((m) => m.id !== incoming.id), incoming] });
  } catch {
    return err(400, "invalid_message", "Message failed validation.");
  }

  await db().insert(message).values({ id: incoming.id, conversationId: id, role: "user", parts: incoming.parts }).onConflictDoNothing();
  await db().update(conversation).set({ provider, model, updatedAt: new Date() }).where(eq(conversation.id, id));
  const [runRow] = await db().insert(run).values({ userId: user.id, conversationId: id, kind: "chat", status: "running", provider, model, startedAt: new Date() }).returning({ id: run.id });

  let languageModel;
  try {
    languageModel = await createModel(provider, model, creds);
  } catch (e) {
    await db().update(run).set({ status: "failed", error: String((e as Error).message).slice(0, 500), finishedAt: new Date() }).where(eq(run.id, runRow!.id));
    return err(400, "provider_setup", "Could not set up this provider.");
  }

  let usage: { inputTokens?: number; outputTokens?: number } = {};
  let failure: string | undefined;

  const result = streamText({
    model: languageModel,
    instructions: BASE_INSTRUCTIONS,
    messages: await convertToModelMessages(messages),
    onError: ({ error }) => {
      failure = error instanceof Error ? error.message : String(error);
      console.error("[chat] provider error", { runId: runRow!.id, provider, model, error: failure.slice(0, 300) });
    },
  });
  // Keep generating (and persisting) even if the client disconnects mid-stream.
  result.consumeStream();

  return createUIMessageStreamResponse({
    stream: toUIMessageStream({
      stream: result.stream,
      originalMessages: messages,
      generateMessageId: createIdGenerator({ prefix: "msg", size: 16 }),
      sendReasoning: true,
      messageMetadata: ({ part }) => {
        if (part.type === "start") return { provider, model, createdAt: Date.now() };
        if (part.type === "finish") {
          usage = { inputTokens: part.totalUsage.inputTokens, outputTokens: part.totalUsage.outputTokens };
          return { usage };
        }
      },
      onError: (e) => safeError(e),
      onEnd: async ({ messages: all }) => {
        const reply = all[all.length - 1];
        if (reply && reply.role === "assistant" && reply.parts.length > 0) {
          await db().insert(message).values({ id: reply.id, conversationId: id, role: "assistant", parts: reply.parts, metadata: (reply.metadata as Record<string, unknown>) ?? null })
            .onConflictDoUpdate({ target: message.id, set: { parts: reply.parts } });
        }
        await db().update(run).set({
          status: failure ? "failed" : "succeeded",
          error: failure?.slice(0, 500) ?? null,
          inputTokens: usage.inputTokens ?? null,
          outputTokens: usage.outputTokens ?? null,
          finishedAt: new Date(),
        }).where(eq(run.id, runRow!.id));
        await db().update(conversation).set({ updatedAt: new Date() }).where(eq(conversation.id, id));
      },
    }),
  });
}
