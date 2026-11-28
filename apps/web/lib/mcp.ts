/**
 * Per-user remote MCP servers (Streamable HTTP / SSE) with optional bearer token or OAuth 2.1
 * (dynamic client registration + PKCE). All secrets are envelope-encrypted per user and row.
 * Every outbound request goes through the SSRF guard.
 */
import { createHash, randomBytes } from "node:crypto";
import { auth as mcpAuth, createMCPClient, type MCPClient, type OAuthClientInformation, type OAuthClientProvider, type OAuthTokens } from "@ai-sdk/mcp";
import { assertSafeOutboundUrl } from "@agentsii/core";
import { and, eq, mcpServer } from "@agentsii/db";
import { db } from "./db";
import { env } from "./env";
import { openJson, sealJson } from "./keys";

export type McpRow = typeof mcpServer.$inferSelect;
interface Secret {
  bearer?: string;
  oauth?: {
    client?: OAuthClientInformation;
    tokens?: OAuthTokens;
    verifier?: string;
    state?: string;
    as?: { issuer?: string; authorizationServerUrl: string; tokenEndpoint: string };
  };
}
export interface McpToolDef { name: string; description?: string; inputSchema: Record<string, unknown> }

const purpose = (id: string) => `mcp:${id}`;
const sha256 = (s: string) => createHash("sha256").update(s).digest("hex");

/** fetch that refuses private/internal targets (re-checked on every request, incl. OAuth discovery). */
export const safeFetch: typeof fetch = async (input, init) => {
  const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
  await assertSafeOutboundUrl(url, { allowPrivate: env.allowPrivateEndpoints });
  return fetch(input, { ...init, redirect: "error", signal: init?.signal ?? AbortSignal.timeout(20_000) });
};

export async function getServer(userId: string, id: string) {
  const rows = await db().select().from(mcpServer).where(and(eq(mcpServer.userId, userId), eq(mcpServer.id, id))).limit(1);
  return rows[0];
}

class DbOAuthProvider implements OAuthClientProvider {
  redirectedTo?: URL;
  constructor(private row: McpRow, private secret: Secret) {
    this.secret.oauth ??= {};
  }
  private get o() { return this.secret.oauth!; }
  private async persist(extra: Partial<typeof mcpServer.$inferInsert> = {}) {
    await db().update(mcpServer).set({ secret: sealJson(this.row.userId, purpose(this.row.id), this.secret), ...extra }).where(eq(mcpServer.id, this.row.id));
  }
  get redirectUrl() { return `${env.authUrl.replace(/\/$/, "")}/api/mcp/oauth/callback`; }
  get clientMetadata() {
    return {
      client_name: "agentsii",
      redirect_uris: [this.redirectUrl],
      grant_types: ["authorization_code", "refresh_token"],
      response_types: ["code"],
      token_endpoint_auth_method: "none",
    } as OAuthClientProvider["clientMetadata"];
  }
  tokens() { return this.o.tokens; }
  async saveTokens(tokens: OAuthTokens) { this.o.tokens = tokens; delete this.o.verifier; delete this.o.state; await this.persist({ oauthStateHash: null, status: "connected", lastError: null }); }
  redirectToAuthorization(url: URL) { this.redirectedTo = url; }
  async saveCodeVerifier(v: string) { this.o.verifier = v; await this.persist(); }
  codeVerifier() { if (!this.o.verifier) throw new Error("no code verifier"); return this.o.verifier; }
  clientInformation() { return this.o.client; }
  isClientInformationDynamicallyRegistered() { return true; }
  async saveClientInformation(c: OAuthClientInformation) { this.o.client = c; await this.persist(); }
  authorizationServerInformation() { return this.o.as; }
  async saveAuthorizationServerInformation(as: NonNullable<Secret["oauth"]>["as"] & object) { this.o.as = as; await this.persist(); }
  state() { return randomBytes(24).toString("base64url"); }
  async saveState(s: string) { this.o.state = s; await this.persist({ oauthStateHash: sha256(s), status: "authorizing" }); }
  storedState() { return this.o.state; }
  async invalidateCredentials(scope: "all" | "client" | "tokens" | "verifier") {
    if (scope === "all" || scope === "client") delete this.o.client;
    if (scope === "all" || scope === "tokens") delete this.o.tokens;
    if (scope === "all" || scope === "verifier") delete this.o.verifier;
    await this.persist();
  }
}

function secretOf(row: McpRow): Secret {
  return openJson<Secret>(row.userId, purpose(row.id), row.secret) ?? {};
}

export function sealServerSecret(userId: string, id: string, secret: Secret) {
  return sealJson(userId, purpose(id), secret);
}

export async function openClient(row: McpRow): Promise<MCPClient> {
  await assertSafeOutboundUrl(row.url, { allowPrivate: env.allowPrivateEndpoints });
  const secret = secretOf(row);
  return createMCPClient({
    clientName: "agentsii",
    transport: {
      type: "http",
      url: row.url,
      fetch: safeFetch,
      headers: row.authType === "bearer" && secret.bearer ? { Authorization: `Bearer ${secret.bearer}` } : undefined,
      authProvider: row.authType === "oauth" ? new DbOAuthProvider(row, secret) : undefined,
    },
  });
}

/** Connects (or starts OAuth). Returns a URL to send the user to when authorization is needed. */
export async function connectServer(row: McpRow): Promise<{ redirect?: string; tools?: McpToolDef[] }> {
  if (row.authType === "oauth") {
    const provider = new DbOAuthProvider(row, secretOf(row));
    const result = await mcpAuth(provider, { serverUrl: row.url, fetchFn: safeFetch });
    if (result === "REDIRECT" && provider.redirectedTo) return { redirect: provider.redirectedTo.toString() };
    // Re-read the row: tokens were just saved.
    row = (await getServer(row.userId, row.id)) ?? row;
  }
  return { tools: await refreshTools(row) };
}

export async function finishOAuth(state: string, code: string, issuer?: string): Promise<McpRow | null> {
  const rows = await db().select().from(mcpServer).where(eq(mcpServer.oauthStateHash, sha256(state))).limit(1);
  const row = rows[0];
  if (!row || row.authType !== "oauth") return null;
  const provider = new DbOAuthProvider(row, secretOf(row));
  const result = await mcpAuth(provider, { serverUrl: row.url, authorizationCode: code, callbackState: state, callbackIssuer: issuer, fetchFn: safeFetch });
  if (result !== "AUTHORIZED") throw new Error("authorization not completed");
  const fresh = (await getServer(row.userId, row.id))!;
  await refreshTools(fresh);
  return fresh;
}

export async function listServerTools(row: McpRow): Promise<McpToolDef[]> {
  const client = await openClient(row);
  try {
    const out: McpToolDef[] = [];
    let cursor: string | undefined;
    do {
      const page = await client.listTools(cursor ? { params: { cursor } } : undefined);
      for (const t of page.tools) out.push({ name: t.name, description: t.description, inputSchema: (t.inputSchema ?? { type: "object" }) as Record<string, unknown> });
      cursor = page.nextCursor;
    } while (cursor && out.length < 200);
    return out;
  } finally {
    await client.close().catch(() => {});
  }
}

export async function refreshTools(row: McpRow): Promise<McpToolDef[]> {
  try {
    const tools = await listServerTools(row);
    await db().update(mcpServer).set({ tools: tools.map((t) => ({ name: t.name, description: t.description?.slice(0, 300) })), status: "connected", lastError: null }).where(eq(mcpServer.id, row.id));
    return tools;
  } catch (e) {
    await db().update(mcpServer).set({ status: "error", lastError: String((e as Error).message).slice(0, 300) }).where(eq(mcpServer.id, row.id));
    throw e;
  }
}

export async function callServerTool(row: McpRow, name: string, args: Record<string, unknown>) {
  const client = await openClient(row);
  try {
    const res = await client.callTool({ name, arguments: args });
    const content = (res.content ?? []) as Array<{ type: string; text?: string }>;
    const text = content.map((c) => (c.type === "text" ? c.text : `[${c.type}]`)).join("\n").slice(0, 20_000);
    return { isError: Boolean(res.isError), text, structured: (res as { structuredContent?: unknown }).structuredContent ?? null };
  } finally {
    await client.close().catch(() => {});
  }
}
