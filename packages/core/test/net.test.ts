import { describe, expect, it } from "vitest";
import { assertSafeOutboundUrl, isPrivateAddress } from "../src/net";
import { isValidModelId } from "../src/providers";

describe("SSRF guard", () => {
  it("classifies private addresses", () => {
    for (const ip of ["127.0.0.1", "10.1.2.3", "172.16.0.1", "192.168.1.1", "169.254.169.254", "::1", "fd00::1", "::ffff:10.0.0.1", "100.64.0.1"]) {
      expect(isPrivateAddress(ip), ip).toBe(true);
    }
    for (const ip of ["8.8.8.8", "1.1.1.1", "2606:4700:4700::1111"]) expect(isPrivateAddress(ip), ip).toBe(false);
  });

  it("blocks http, credentials, localhost and metadata IPs", async () => {
    await expect(assertSafeOutboundUrl("http://example.com")).rejects.toThrow();
    await expect(assertSafeOutboundUrl("https://user:pw@example.com")).rejects.toThrow();
    await expect(assertSafeOutboundUrl("https://localhost:3000")).rejects.toThrow();
    await expect(assertSafeOutboundUrl("https://169.254.169.254/latest")).rejects.toThrow();
    await expect(assertSafeOutboundUrl("https://[::1]/")).rejects.toThrow();
  });

  it("allows public https IPs, and private only with explicit dev policy", async () => {
    await expect(assertSafeOutboundUrl("https://1.1.1.1/v1")).resolves.toBeInstanceOf(URL);
    await expect(assertSafeOutboundUrl("http://127.0.0.1:4010/v1", { allowPrivate: true })).resolves.toBeInstanceOf(URL);
  });
});

describe("model ids", () => {
  it("accepts vendor ids and rejects junk", () => {
    expect(isValidModelId("anthropic/claude-sonnet-4.5")).toBe(true);
    expect(isValidModelId("gpt-5.1")).toBe(true);
    expect(isValidModelId("a b")).toBe(false);
    expect(isValidModelId("")).toBe(false);
  });
});

describe("dev mode still blocks metadata", () => {
  it("rejects link-local even with allowPrivate", async () => {
    const { assertSafeOutboundUrl } = await import("../src/net");
    await expect(assertSafeOutboundUrl("http://169.254.169.254/latest", { allowPrivate: true })).rejects.toThrow();
    await expect(assertSafeOutboundUrl("http://metadata.google.internal/", { allowPrivate: true })).rejects.toThrow();
    await expect(assertSafeOutboundUrl("http://127.0.0.1:4010/v1", { allowPrivate: true })).resolves.toBeTruthy();
  });
});
