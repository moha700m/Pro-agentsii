/**
 * Pure provider factory (no Node APIs) so it can run inside durable workflow code.
 * Credentials arrive from a step; on Vercel the workflow event log is end-to-end encrypted per run.
 */
import { createAnthropic } from "@ai-sdk/anthropic";
import { createGoogleGenerativeAI } from "@ai-sdk/google";
import { createOpenAI } from "@ai-sdk/openai";
import { createOpenAICompatible } from "@ai-sdk/openai-compatible";
import { getProvider } from "@agentsii/core/providers";

export interface ModelSpec { provider: string; modelId: string; apiKey: string; baseURL: string | null }

export function buildModel(spec: ModelSpec) {
  const info = getProvider(spec.provider);
  if (!info) throw new Error("unknown provider");
  switch (info.kind) {
    case "openai": return createOpenAI({ apiKey: spec.apiKey })(spec.modelId);
    case "anthropic": return createAnthropic({ apiKey: spec.apiKey })(spec.modelId);
    case "google": return createGoogleGenerativeAI({ apiKey: spec.apiKey })(spec.modelId);
    case "openai-compatible": {
      const baseURL = info.baseURL ?? spec.baseURL;
      if (!baseURL) throw new Error("missing base URL");
      return createOpenAICompatible({ name: info.id, apiKey: spec.apiKey, baseURL, includeUsage: true })(spec.modelId);
    }
  }
}
