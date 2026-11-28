import "server-only";
import { createAnthropic } from "@ai-sdk/anthropic";
import { createGoogleGenerativeAI } from "@ai-sdk/google";
import { createOpenAI } from "@ai-sdk/openai";
import { createOpenAICompatible } from "@ai-sdk/openai-compatible";
import { assertSafeOutboundUrl, getProvider } from "@agentsii/core";
import type { LanguageModel } from "ai";
import { env } from "./env";

/** Provider-neutral model factory: (provider id, model id, user's key) → AI SDK model. */
export async function createModel(providerId: string, modelId: string, creds: { apiKey: string; baseUrl: string | null }): Promise<LanguageModel> {
  const info = getProvider(providerId);
  if (!info) throw new Error("unknown provider");
  switch (info.kind) {
    case "openai":
      return createOpenAI({ apiKey: creds.apiKey })(modelId);
    case "anthropic":
      return createAnthropic({ apiKey: creds.apiKey })(modelId);
    case "google":
      return createGoogleGenerativeAI({ apiKey: creds.apiKey })(modelId);
    case "openai-compatible": {
      const baseURL = info.baseURL ?? creds.baseUrl;
      if (!baseURL) throw new Error("missing base URL");
      // Re-check at use time too (DNS can change after the key was saved).
      if (info.needsBaseURL) await assertSafeOutboundUrl(baseURL, { allowPrivate: env.allowPrivateEndpoints });
      return createOpenAICompatible({ name: info.id, apiKey: creds.apiKey, baseURL, includeUsage: true })(modelId);
    }
  }
}

/** Lists models live from the vendor using the user's key. */
export async function listModels(providerId: string, creds: { apiKey: string; baseUrl: string | null }): Promise<string[]> {
  const info = getProvider(providerId);
  if (!info) return [];
  const signal = AbortSignal.timeout(8000);
  let url: string;
  let headers: Record<string, string> = {};
  if (info.kind === "anthropic") {
    url = "https://api.anthropic.com/v1/models?limit=100";
    headers = { "x-api-key": creds.apiKey, "anthropic-version": "2023-06-01" };
  } else if (info.kind === "google") {
    url = "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200";
    headers = { "x-goog-api-key": creds.apiKey };
  } else {
    const base = info.kind === "openai" ? "https://api.openai.com/v1" : (info.baseURL ?? creds.baseUrl);
    if (!base) return [];
    if (info.needsBaseURL) await assertSafeOutboundUrl(base, { allowPrivate: env.allowPrivateEndpoints });
    url = `${base.replace(/\/$/, "")}/models`;
    headers = { authorization: `Bearer ${creds.apiKey}` };
  }
  const res = await fetch(url, { headers, signal, redirect: "error" });
  if (!res.ok) throw new Error(`provider returned ${res.status}`);
  const json = (await res.json()) as { data?: Array<{ id: string }>; models?: Array<{ name: string; supportedGenerationMethods?: string[] }> };
  if (json.models) {
    return json.models
      .filter((m) => !m.supportedGenerationMethods || m.supportedGenerationMethods.includes("generateContent"))
      .map((m) => m.name.replace(/^models\//, ""));
  }
  return (json.data ?? []).map((m) => m.id).sort();
}
