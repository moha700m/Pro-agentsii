import { agent, and, asc, desc, eq, run } from "@agentsii/db";
import { db } from "./db";

export async function listAgentOptions(userId: string) {
  return db().select({ id: agent.id, name: agent.name }).from(agent).where(eq(agent.userId, userId)).orderBy(asc(agent.createdAt));
}

export async function hasActiveRun(userId: string, conversationId: string) {
  const rows = await db().select({ id: run.id }).from(run)
    .where(and(eq(run.userId, userId), eq(run.conversationId, conversationId), eq(run.status, "running"))).orderBy(desc(run.createdAt)).limit(1);
  return rows.length > 0;
}
