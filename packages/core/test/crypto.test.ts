import { describe, expect, it } from "vitest";
import { decryptSecret, encryptSecret, envelopeKekId, keyringFromEnv, maskSecret, rewrapSecret, secretAad } from "../src/crypto";

const K1 = "a".repeat(64);
const K2 = "b".repeat(64);

describe("envelope encryption", () => {
  const ring = keyringFromEnv({ AGENTSII_KEK: K1, AGENTSII_KEK_ID: "k1" });
  const aad = secretAad("user_1", "provider:openai");

  it("round-trips and never stores plaintext", () => {
    const env = encryptSecret("sk-test-123456", aad, ring);
    expect(env.startsWith("v1:k1:")).toBe(true);
    expect(env).not.toContain("sk-test");
    expect(decryptSecret(env, aad, ring)).toBe("sk-test-123456");
  });

  it("uses a fresh IV every time", () => {
    expect(encryptSecret("x", aad, ring)).not.toBe(encryptSecret("x", aad, ring));
  });

  it("rejects a ciphertext moved to another user or purpose (AAD binding)", () => {
    const env = encryptSecret("sk-live", aad, ring);
    expect(() => decryptSecret(env, secretAad("user_2", "provider:openai"), ring)).toThrow();
    expect(() => decryptSecret(env, secretAad("user_1", "provider:anthropic"), ring)).toThrow();
  });

  it("detects tampering", () => {
    const env = encryptSecret("sk-live", aad, ring);
    const parts = env.split(":");
    const ct = Buffer.from(parts[3]!, "base64url");
    ct[0] = ct[0]! ^ 1;
    parts[3] = ct.toString("base64url");
    expect(() => decryptSecret(parts.join(":"), aad, ring)).toThrow();
  });

  it("supports KEK rotation", () => {
    const old = encryptSecret("sk-old", aad, ring);
    const rotated = keyringFromEnv({ AGENTSII_KEK: K2, AGENTSII_KEK_ID: "k2", AGENTSII_KEK_k1: K1 });
    expect(decryptSecret(old, aad, rotated)).toBe("sk-old");
    const re = rewrapSecret(old, aad, rotated);
    expect(envelopeKekId(re)).toBe("k2");
    expect(decryptSecret(re, aad, rotated)).toBe("sk-old");
  });

  it("validates KEK format", () => {
    expect(() => keyringFromEnv({ AGENTSII_KEK: "short" })).toThrow();
    expect(() => keyringFromEnv({})).toThrow();
  });

  it("masks secrets", () => {
    expect(maskSecret("sk-abcdef1234")).toBe("••••1234");
  });
});
