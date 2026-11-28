/**
 * Outbound-URL guard (SSRF protection) for user-supplied endpoints such as a
 * custom OpenAI-compatible base URL or a remote MCP server. The backend must
 * never be usable as a proxy into private networks or cloud metadata services.
 */
import { lookup } from "node:dns/promises";
import { isIP } from "node:net";

export class UnsafeUrlError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "UnsafeUrlError";
  }
}

function ipv4ToInt(ip: string): number {
  return ip.split(".").reduce((acc, oct) => (acc << 8) + Number(oct), 0) >>> 0;
}

const V4_BLOCKS: Array<[string, number]> = [
  ["0.0.0.0", 8], ["10.0.0.0", 8], ["100.64.0.0", 10], ["127.0.0.0", 8],
  ["169.254.0.0", 16], ["172.16.0.0", 12], ["192.0.0.0", 24], ["192.0.2.0", 24],
  ["192.168.0.0", 16], ["198.18.0.0", 15], ["198.51.100.0", 24], ["203.0.113.0", 24],
  ["224.0.0.0", 4], ["240.0.0.0", 4],
];

export function isPrivateAddress(ip: string): boolean {
  const fam = isIP(ip);
  if (fam === 4) {
    const n = ipv4ToInt(ip);
    return V4_BLOCKS.some(([base, bits]) => {
      const mask = bits === 0 ? 0 : (~0 << (32 - bits)) >>> 0;
      return (n & mask) === (ipv4ToInt(base) & mask);
    });
  }
  if (fam === 6) {
    const v = ip.toLowerCase();
    if (v === "::" || v === "::1") return true;
    const mapped = /^::ffff:(\d+\.\d+\.\d+\.\d+)$/.exec(v);
    if (mapped) return isPrivateAddress(mapped[1]!);
    return /^(fc|fd|fe8|fe9|fea|feb|ff)/.test(v);
  }
  return true;
}

/** 169.254.0.0/16 and fe80::/10 — where cloud metadata services live. */
export function isLinkLocal(ip: string): boolean {
  const v = ip.toLowerCase();
  const mapped = /^::ffff:(\d+\.\d+\.\d+\.\d+)$/.exec(v);
  const v4 = mapped ? mapped[1]! : v;
  return /^169\.254\./.test(v4) || /^fe[89ab]/.test(v);
}

export interface UrlPolicy {
  /** Allow http:// and private/loopback hosts (local dev and tests only). */
  allowPrivate?: boolean;
}

/** Validates the URL and every address its hostname resolves to. */
export async function assertSafeOutboundUrl(raw: string, policy: UrlPolicy = {}): Promise<URL> {
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    throw new UnsafeUrlError("invalid URL");
  }
  if (url.username || url.password) throw new UnsafeUrlError("credentials in URL are not allowed");
  if (policy.allowPrivate) {
    if (url.protocol !== "https:" && url.protocol !== "http:") throw new UnsafeUrlError("only http(s) URLs");
    // Even in dev, never reach cloud metadata / link-local endpoints.
    const h = url.hostname.replace(/^\[|\]$/g, "");
    if (/^metadata(\.google)?\.internal$/i.test(h)) throw new UnsafeUrlError("metadata host");
    const resolved = isIP(h) ? [{ address: h }] : await lookup(h, { all: true }).catch(() => []);
    for (const a of resolved) if (isLinkLocal(a.address)) throw new UnsafeUrlError("link-local address");
    return url;
  }
  if (url.protocol !== "https:") throw new UnsafeUrlError("only https URLs are allowed");
  const host = url.hostname.replace(/^\[|\]$/g, "");
  if (host === "localhost" || host.endsWith(".localhost") || host.endsWith(".internal")) {
    throw new UnsafeUrlError("private host");
  }
  const addrs = isIP(host) ? [{ address: host }] : await lookup(host, { all: true }).catch(() => []);
  if (addrs.length === 0) throw new UnsafeUrlError("host does not resolve");
  for (const a of addrs) if (isPrivateAddress(a.address)) throw new UnsafeUrlError("private address");
  return url;
}
