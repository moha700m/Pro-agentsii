import { conversation, eq, message, run } from "@agentsii/db";
import { db } from "@/lib/db";

export async function finishRun(r: {
  runId: string; conversationId: string; messageId: string; parts: unknown[]; metadata: Record<string, unknown>;
  status: "succeeded" | "failed"; error?: string; inputTokens?: number; outputTokens?: number;
}) {
  "use step";
  if (r.parts.length) {
    await db().insert(message).values({ id: r.messageId, conversationId: r.conversationId, role: "assistant", parts: r.parts, metadata: r.metadata })
      .onConflictDoUpdate({ target: message.id, set: { parts: r.parts, metadata: r.metadata } });
  }
  await db().update(run).set({
    status: r.status, error: r.error?.slice(0, 500) ?? null,
    inputTokens: r.inputTokens ?? null, outputTokens: r.outputTokens ?? null, finishedAt: new Date(),
  }).where(eq(run.id, r.runId));
  await db().update(conversation).set({ updatedAt: new Date() }).where(eq(conversation.id, r.conversationId));
}
