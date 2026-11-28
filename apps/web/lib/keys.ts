import {
  assertSafeOutboundUrl, decryptSecret, encryptSecret, getProvider, keyringFromEnv, secretAad, type Keyring,
} from "@agentsii/core";
import { and, asc, eq, providerKey } from "@agentsii/db";
import { db } from "./db";
import { env } from "./env";

let ring: Keyring | undefined;
function keyring() {
  ring ??= keyringFromEnv();
  return ring;
}

/** AAD binds each ciphertext to its owner, provider and row id. */
const aadFor = (userId: string, provider: string, id: string) => secretAad(userId, `provider:${provider}|key:${id}`);

export interface KeySummary {
  id: string;
  provider: string;
  label: string;
  baseUrl: string | null;
  last4: string;
  lastUsedAt: Date | null;
  createdAt: Date;
}

export async function listKeys(userId: string): Promise<KeySummary[]> {
  return db()
    .select({
      id: providerKey.id, provider: providerKey.provider, label: providerKey.label, baseUrl: providerKey.baseUrl,
      last4: providerKey.last4, lastUsedAt: providerKey.lastUsedAt, createdAt: providerKey.createdAt,
    })
    .from(providerKey)
    .where(eq(providerKey.userId, userId))
    .orderBy(asc(providerKey.createdAt));
}

export class KeyInputError extends Error {}

export async function saveKey(input: { userId: string; provider: string; apiKey: string; label?: string; baseUrl?: string }) {
  const info = getProvider(input.provider);
  if (!info) throw new KeyInputError("unknown provider");
  const apiKey = input.apiKey.trim();
  if (apiKey.length < 8 || apiKey.length > 500 || /\s/.test(apiKey)) throw new KeyInputError("invalid key");
  let baseUrl: string | null = null;
  if (info.needsBaseURL) {
    if (!input.baseUrl) throw new KeyInputError("base URL required");
    try {
      baseUrl = (await assertSafeOutboundUrl(input.baseUrl, { allowPrivate: env.allowPrivateEndpoints })).toString().replace(/\/$/, "");
    } catch (e) {
      throw new KeyInputError(`unsafe base URL: ${(e as Error).message}`);
    }
  }
  const label = (input.label?.trim() || "default").slice(0, 40);
  const id = crypto.randomUUID();
  const ciphertext = encryptSecret(apiKey, aadFor(input.userId, info.id, id), keyring());
  const last4 = apiKey.slice(-4);
  // Upsert by (user, provider, label): replace the old row so the AAD matches the new id.
  await db().transaction(async (tx) => {
    await tx.delete(providerKey).where(and(eq(providerKey.userId, input.userId), eq(providerKey.provider, info.id), eq(providerKey.label, label)));
    await tx.insert(providerKey).values({ id, userId: input.userId, provider: info.id, label, baseUrl, ciphertext, last4 });
  });
  return { id, provider: info.id, label, baseUrl, last4 };
}

export async function deleteKey(userId: string, id: string) {
  const rows = await db().delete(providerKey).where(and(eq(providerKey.userId, userId), eq(providerKey.id, id))).returning({ id: providerKey.id, provider: providerKey.provider });
  return rows[0];
}

/** Decrypts a user's key for one request. Never log or return the result to the client. */
export async function resolveKey(userId: string, provider: string): Promise<{ apiKey: string; baseUrl: string | null } | null> {
  const rows = await db().select().from(providerKey)
    .where(and(eq(providerKey.userId, userId), eq(providerKey.provider, provider)))
    .orderBy(asc(providerKey.createdAt)).limit(1);
  const row = rows[0];
  if (!row) return null;
  const apiKey = decryptSecret(row.ciphertext, aadFor(userId, row.provider, row.id), keyring());
  void db().update(providerKey).set({ lastUsedAt: new Date() }).where(eq(providerKey.id, row.id)).catch(() => {});
  return { apiKey, baseUrl: row.baseUrl };
}

/** Encrypts any JSON blob for one user + purpose (MCP tokens, OAuth state…). */
export function sealJson(userId: string, purpose: string, value: unknown): string {
  return encryptSecret(JSON.stringify(value), secretAad(userId, purpose), keyring());
}

export function openJson<T>(userId: string, purpose: string, sealed: string | null | undefined): T | null {
  if (!sealed) return null;
  try {
    return JSON.parse(decryptSecret(sealed, secretAad(userId, purpose), keyring())) as T;
  } catch {
    return null;
  }
}
