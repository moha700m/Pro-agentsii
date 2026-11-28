import { createHash, randomBytes } from "node:crypto";
import { and, apiToken, desc, eq, user } from "@agentsii/db";
import { db } from "./db";

const hash = (t: string) => createHash("sha256").update(t).digest("hex");
export const TOKEN_PREFIX = "agsk_";

export async function createToken(userId: string, name: string, days: number | null) {
  const token = `${TOKEN_PREFIX}${randomBytes(32).toString("base64url")}`;
  const expiresAt = days ? new Date(Date.now() + days * 86_400_000) : null;
  const [row] = await db().insert(apiToken).values({ userId, name: name.slice(0, 60) || "token", prefix: token.slice(0, 12), tokenHash: hash(token), expiresAt })
    .returning({ id: apiToken.id, name: apiToken.name, prefix: apiToken.prefix, expiresAt: apiToken.expiresAt, createdAt: apiToken.createdAt });
  return { ...row!, token };
}

export async function listTokens(userId: string) {
  return db().select({ id: apiToken.id, name: apiToken.name, prefix: apiToken.prefix, lastUsedAt: apiToken.lastUsedAt, expiresAt: apiToken.expiresAt, createdAt: apiToken.createdAt })
    .from(apiToken).where(eq(apiToken.userId, userId)).orderBy(desc(apiToken.createdAt));
}

export async function revokeToken(userId: string, id: string) {
  const rows = await db().delete(apiToken).where(and(eq(apiToken.userId, userId), eq(apiToken.id, id))).returning({ id: apiToken.id });
  return rows.length > 0;
}

/** Resolves `Authorization: Bearer agsk_…` to a user. Constant-time by design (lookup by hash). */
export async function userFromToken(token: string): Promise<{ id: string; email: string } | null> {
  if (!token.startsWith(TOKEN_PREFIX) || token.length > 200) return null;
  const rows = await db().select({ id: user.id, email: user.email, tokenId: apiToken.id, expiresAt: apiToken.expiresAt })
    .from(apiToken).innerJoin(user, eq(user.id, apiToken.userId)).where(eq(apiToken.tokenHash, hash(token))).limit(1);
  const r = rows[0];
  if (!r || (r.expiresAt && r.expiresAt < new Date())) return null;
  void db().update(apiToken).set({ lastUsedAt: new Date() }).where(eq(apiToken.id, r.tokenId)).catch(() => {});
  return { id: r.id, email: r.email };
}
