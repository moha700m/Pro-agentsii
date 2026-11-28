import "server-only";
import { and, asc, conversation, desc, eq, message } from "@agentsii/db";
import type { UIMessage } from "ai";
import { db } from "./db";

export async function listConversations(userId: string, limit = 100) {
  return db().select({ id: conversation.id, title: conversation.title, updatedAt: conversation.updatedAt, model: conversation.model })
    .from(conversation)
    .where(and(eq(conversation.userId, userId), eq(conversation.archived, false)))
    .orderBy(desc(conversation.updatedAt))
    .limit(limit);
}

export async function getConversation(userId: string, id: string) {
  const rows = await db().select().from(conversation).where(and(eq(conversation.id, id), eq(conversation.userId, userId))).limit(1);
  return rows[0];
}

/** Caller must have checked ownership of the conversation. */
export async function loadMessages(conversationId: string): Promise<UIMessage[]> {
  const rows = await db().select().from(message).where(eq(message.conversationId, conversationId)).orderBy(asc(message.createdAt));
  return rows.map((r) => ({ id: r.id, role: r.role, parts: r.parts as UIMessage["parts"], metadata: r.metadata ?? undefined }));
}

export function titleFrom(msg: UIMessage): string {
  const text = msg.parts.map((p) => (p.type === "text" ? p.text : "")).join(" ").replace(/\s+/g, " ").trim();
  return text.length > 60 ? `${text.slice(0, 57)}…` : text || "New chat";
}

export async function deleteConversation(userId: string, id: string) {
  const rows = await db().delete(conversation).where(and(eq(conversation.id, id), eq(conversation.userId, userId))).returning({ id: conversation.id });
  return rows.length > 0;
}
