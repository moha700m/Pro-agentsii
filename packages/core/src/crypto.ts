/**
 * Envelope encryption for user secrets (BYOK provider keys, MCP tokens, …).
 *
 * Format (all base64url, ":"-separated):  v1:<kekId>:<iv>:<ciphertext+tag>
 *  - AES-256-GCM with a fresh 96-bit IV per record (never a static IV).
 *  - Additional authenticated data (AAD) binds the ciphertext to its owner and
 *    purpose (e.g. `user:<id>|provider:openai`), so a row copied to another
 *    user or another provider fails to decrypt.
 *  - `kekId` names the key-encryption key, so keys can be rotated: new writes
 *    use the current KEK, old rows still decrypt with their KEK until re-wrapped.
 *
 * KEKs come from env only: AGENTSII_KEK (64 hex chars = 32 bytes) and
 * AGENTSII_KEK_ID (short label). Older KEKs: AGENTSII_KEK_<ID>.
 */
import { createCipheriv, createDecipheriv, randomBytes, timingSafeEqual } from "node:crypto";

const VERSION = "v1";
const ALG = "aes-256-gcm";
const IV_BYTES = 12;
const TAG_BYTES = 16;

export interface Keyring {
  currentId: string;
  keys: Record<string, Buffer>;
}

function parseKek(hex: string, label: string): Buffer {
  if (!/^[0-9a-fA-F]{64}$/.test(hex)) {
    throw new Error(`${label} must be 64 hex characters (32 bytes)`);
  }
  return Buffer.from(hex, "hex");
}

export function keyringFromEnv(env: Record<string, string | undefined> = process.env): Keyring {
  const hex = env.AGENTSII_KEK;
  if (!hex) throw new Error("AGENTSII_KEK is not set");
  const currentId = (env.AGENTSII_KEK_ID || "k1").trim();
  if (!/^[a-zA-Z0-9_-]{1,32}$/.test(currentId)) throw new Error("AGENTSII_KEK_ID has invalid characters");
  const keys: Record<string, Buffer> = { [currentId]: parseKek(hex, "AGENTSII_KEK") };
  for (const [name, value] of Object.entries(env)) {
    const m = /^AGENTSII_KEK_([A-Za-z0-9_-]+)$/.exec(name);
    if (m && value && m[1] !== "ID") keys[m[1]!] = parseKek(value, name);
  }
  return { currentId, keys };
}

export function encryptSecret(plaintext: string, aad: string, ring: Keyring): string {
  const key = ring.keys[ring.currentId];
  if (!key) throw new Error("current KEK missing from keyring");
  const iv = randomBytes(IV_BYTES);
  const cipher = createCipheriv(ALG, key, iv, { authTagLength: TAG_BYTES });
  cipher.setAAD(Buffer.from(aad, "utf8"));
  const ct = Buffer.concat([cipher.update(plaintext, "utf8"), cipher.final(), cipher.getAuthTag()]);
  return [VERSION, ring.currentId, iv.toString("base64url"), ct.toString("base64url")].join(":");
}

export function decryptSecret(envelope: string, aad: string, ring: Keyring): string {
  const parts = envelope.split(":");
  if (parts.length !== 4 || parts[0] !== VERSION) throw new Error("unsupported secret envelope");
  const [, kekId, ivB64, ctB64] = parts as [string, string, string, string];
  const key = ring.keys[kekId];
  if (!key) throw new Error(`unknown KEK id: ${kekId}`);
  const iv = Buffer.from(ivB64, "base64url");
  const buf = Buffer.from(ctB64, "base64url");
  if (iv.length !== IV_BYTES || buf.length < TAG_BYTES) throw new Error("malformed secret envelope");
  const decipher = createDecipheriv(ALG, key, iv, { authTagLength: TAG_BYTES });
  decipher.setAAD(Buffer.from(aad, "utf8"));
  decipher.setAuthTag(buf.subarray(buf.length - TAG_BYTES));
  return Buffer.concat([decipher.update(buf.subarray(0, buf.length - TAG_BYTES)), decipher.final()]).toString("utf8");
}

/** Which KEK wrapped this envelope (for rotation jobs). */
export function envelopeKekId(envelope: string): string | undefined {
  return envelope.split(":")[1];
}

/** Re-wrap an envelope under the current KEK (rotation). */
export function rewrapSecret(envelope: string, aad: string, ring: Keyring): string {
  return encryptSecret(decryptSecret(envelope, aad, ring), aad, ring);
}

export function secretAad(userId: string, purpose: string): string {
  return `agentsii|user:${userId}|${purpose}`;
}

/** Show only the tail of a secret, never the secret itself. */
export function maskSecret(secret: string): string {
  const s = secret.trim();
  return s.length <= 4 ? "••••" : `••••${s.slice(-4)}`;
}

export function constantTimeEqual(a: string, b: string): boolean {
  const ab = Buffer.from(a);
  const bb = Buffer.from(b);
  return ab.length === bb.length && timingSafeEqual(ab, bb);
}
