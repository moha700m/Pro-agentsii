/**
 * agentsii database schema (Postgres + pgvector).
 *
 * Auth tables follow the Better Auth core schema (user/session/account/
 * verification). Everything user-owned carries user_id with ON DELETE CASCADE
 * so account deletion really deletes the user's data.
 */
import { sql } from "drizzle-orm";
import {
  boolean, index, integer, jsonb, pgEnum, pgTable, text, timestamp, uniqueIndex, vector,
} from "drizzle-orm/pg-core";

const id = () => text("id").primaryKey().$defaultFn(() => crypto.randomUUID());
const createdAt = () => timestamp("created_at", { withTimezone: true }).notNull().defaultNow();
const updatedAt = () =>
  timestamp("updated_at", { withTimezone: true }).notNull().defaultNow().$onUpdate(() => new Date());

/* ───────────── Better Auth core ───────────── */

export const user = pgTable("user", {
  id: text("id").primaryKey(),
  name: text("name").notNull(),
  email: text("email").notNull().unique(),
  emailVerified: boolean("email_verified").notNull().default(false),
  image: text("image"),
  locale: text("locale").notNull().default("ar"),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

export const session = pgTable("session", {
  id: text("id").primaryKey(),
  expiresAt: timestamp("expires_at", { withTimezone: true }).notNull(),
  token: text("token").notNull().unique(),
  ipAddress: text("ip_address"),
  userAgent: text("user_agent"),
  userId: text("user_id").notNull().references(() => user.id, { onDelete: "cascade" }),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [index("session_user_idx").on(t.userId)]);

export const account = pgTable("account", {
  id: text("id").primaryKey(),
  accountId: text("account_id").notNull(),
  providerId: text("provider_id").notNull(),
  userId: text("user_id").notNull().references(() => user.id, { onDelete: "cascade" }),
  accessToken: text("access_token"),
  refreshToken: text("refresh_token"),
  idToken: text("id_token"),
  accessTokenExpiresAt: timestamp("access_token_expires_at", { withTimezone: true }),
  refreshTokenExpiresAt: timestamp("refresh_token_expires_at", { withTimezone: true }),
  scope: text("scope"),
  password: text("password"),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [index("account_user_idx").on(t.userId)]);

export const verification = pgTable("verification", {
  id: text("id").primaryKey(),
  identifier: text("identifier").notNull(),
  value: text("value").notNull(),
  expiresAt: timestamp("expires_at", { withTimezone: true }).notNull(),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [index("verification_identifier_idx").on(t.identifier)]);

/* ───────────── BYOK provider keys ───────────── */

export const providerKey = pgTable("provider_key", {
  id: id(),
  userId: text("user_id").notNull().references(() => user.id, { onDelete: "cascade" }),
  provider: text("provider").notNull(),
  label: text("label").notNull().default("default"),
  /** Only for custom OpenAI-compatible endpoints; validated against SSRF rules. */
  baseUrl: text("base_url"),
  /** AES-256-GCM envelope `v1:<kek>:<iv>:<ct>`; AAD = user + provider + key id. */
  ciphertext: text("ciphertext").notNull(),
  last4: text("last4").notNull(),
  lastUsedAt: timestamp("last_used_at", { withTimezone: true }),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [uniqueIndex("provider_key_user_provider_label_uq").on(t.userId, t.provider, t.label)]);

/* ───────────── Agents ───────────── */

export const agent = pgTable("agent", {
  id: id(),
  userId: text("user_id").notNull().references(() => user.id, { onDelete: "cascade" }),
  name: text("name").notNull(),
  description: text("description"),
  instructions: text("instructions").notNull().default(""),
  provider: text("provider"),
  model: text("model"),
  /** Enabled tool ids + per-tool config (phase 2 runtime). */
  tools: jsonb("tools").$type<Array<{ id: string; config?: Record<string, unknown> }>>().notNull().default([]),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [index("agent_user_idx").on(t.userId)]);

/* ───────────── Conversations & messages ───────────── */

export const conversation = pgTable("conversation", {
  id: id(),
  userId: text("user_id").notNull().references(() => user.id, { onDelete: "cascade" }),
  agentId: text("agent_id").references(() => agent.id, { onDelete: "set null" }),
  title: text("title").notNull().default(""),
  provider: text("provider"),
  model: text("model"),
  archived: boolean("archived").notNull().default(false),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [index("conversation_user_updated_idx").on(t.userId, t.updatedAt)]);

export const messageRole = pgEnum("message_role", ["system", "user", "assistant"]);

export const message = pgTable("message", {
  /** Client-generated UIMessage id (AI SDK) so retries are idempotent. */
  id: text("id").primaryKey(),
  conversationId: text("conversation_id").notNull().references(() => conversation.id, { onDelete: "cascade" }),
  role: messageRole("role").notNull(),
  /** AI SDK UIMessage parts (text, reasoning, tool calls, files…). */
  parts: jsonb("parts").$type<unknown[]>().notNull(),
  metadata: jsonb("metadata").$type<Record<string, unknown>>(),
  createdAt: createdAt(),
}, (t) => [index("message_conversation_created_idx").on(t.conversationId, t.createdAt)]);

/* ───────────── Runs (every generation / agent run / scheduled job) ───────────── */

export const runStatus = pgEnum("run_status", ["queued", "running", "succeeded", "failed", "cancelled"]);

export const run = pgTable("run", {
  id: id(),
  userId: text("user_id").notNull().references(() => user.id, { onDelete: "cascade" }),
  conversationId: text("conversation_id").references(() => conversation.id, { onDelete: "cascade" }),
  kind: text("kind").notNull().default("chat"),
  status: runStatus("status").notNull().default("queued"),
  provider: text("provider"),
  model: text("model"),
  inputTokens: integer("input_tokens"),
  outputTokens: integer("output_tokens"),
  error: text("error"),
  startedAt: timestamp("started_at", { withTimezone: true }),
  finishedAt: timestamp("finished_at", { withTimezone: true }),
  createdAt: createdAt(),
}, (t) => [index("run_user_created_idx").on(t.userId, t.createdAt)]);

/* ───────────── Knowledge base (pgvector) — used from phase 3 ───────────── */

export const document = pgTable("document", {
  id: id(),
  userId: text("user_id").notNull().references(() => user.id, { onDelete: "cascade" }),
  name: text("name").notNull(),
  mimeType: text("mime_type"),
  blobKey: text("blob_key"),
  status: text("status").notNull().default("pending"),
  createdAt: createdAt(),
}, (t) => [index("document_user_idx").on(t.userId)]);

export const chunk = pgTable("chunk", {
  id: id(),
  documentId: text("document_id").notNull().references(() => document.id, { onDelete: "cascade" }),
  userId: text("user_id").notNull().references(() => user.id, { onDelete: "cascade" }),
  ordinal: integer("ordinal").notNull(),
  content: text("content").notNull(),
  embedding: vector("embedding", { dimensions: 1536 }),
  createdAt: createdAt(),
}, (t) => [
  index("chunk_document_idx").on(t.documentId),
  index("chunk_embedding_hnsw").using("hnsw", t.embedding.op("vector_cosine_ops")),
]);

/* ───────────── Audit log (security-relevant actions) ───────────── */

export const auditEvent = pgTable("audit_event", {
  id: id(),
  userId: text("user_id").references(() => user.id, { onDelete: "set null" }),
  action: text("action").notNull(),
  target: text("target"),
  ip: text("ip"),
  meta: jsonb("meta").$type<Record<string, unknown>>(),
  createdAt: createdAt(),
}, (t) => [index("audit_user_created_idx").on(t.userId, t.createdAt)]);

export const schema = {
  user, session, account, verification, providerKey, agent, conversation, message, run, document, chunk, auditEvent,
};
export { sql };
