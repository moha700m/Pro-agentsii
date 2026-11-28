/**
 * Provider registry (metadata only — the SDK factory lives in the web app).
 * Every provider is BYOK: the subscriber pastes their own key, we store it
 * encrypted and only decrypt it server-side for the duration of a request.
 */
export type ProviderKind = "openai" | "anthropic" | "google" | "openai-compatible";

export interface ProviderInfo {
  id: string;
  name: string;
  kind: ProviderKind;
  /** Fixed base URL for openai-compatible vendors. */
  baseURL?: string;
  /** User must supply a base URL (custom endpoint). */
  needsBaseURL?: boolean;
  /** Where users create a key. */
  keyUrl?: string;
  /** Sensible starting models; the live list is fetched with the user's key. */
  suggestedModels: string[];
}

export const PROVIDERS: ProviderInfo[] = [
  { id: "openai", name: "OpenAI", kind: "openai", keyUrl: "https://platform.openai.com/api-keys", suggestedModels: ["gpt-5.1", "gpt-5-mini"] },
  { id: "anthropic", name: "Anthropic", kind: "anthropic", keyUrl: "https://console.anthropic.com/settings/keys", suggestedModels: ["claude-sonnet-4-5", "claude-haiku-4-5"] },
  { id: "google", name: "Google Gemini", kind: "google", keyUrl: "https://aistudio.google.com/apikey", suggestedModels: ["gemini-2.5-pro", "gemini-2.5-flash"] },
  { id: "openrouter", name: "OpenRouter", kind: "openai-compatible", baseURL: "https://openrouter.ai/api/v1", keyUrl: "https://openrouter.ai/keys", suggestedModels: ["openrouter/auto"] },
  { id: "xai", name: "xAI", kind: "openai-compatible", baseURL: "https://api.x.ai/v1", keyUrl: "https://console.x.ai", suggestedModels: [] },
  { id: "venice", name: "Venice", kind: "openai-compatible", baseURL: "https://api.venice.ai/api/v1", keyUrl: "https://venice.ai/settings/api", suggestedModels: ["venice-uncensored", "llama-3.3-70b"] },
  { id: "groq", name: "Groq", kind: "openai-compatible", baseURL: "https://api.groq.com/openai/v1", keyUrl: "https://console.groq.com/keys", suggestedModels: [] },
  { id: "deepseek", name: "DeepSeek", kind: "openai-compatible", baseURL: "https://api.deepseek.com/v1", keyUrl: "https://platform.deepseek.com/api_keys", suggestedModels: ["deepseek-chat", "deepseek-reasoner"] },
  { id: "custom", name: "Custom (OpenAI-compatible)", kind: "openai-compatible", needsBaseURL: true, suggestedModels: [] },
];

export function getProvider(id: string): ProviderInfo | undefined {
  return PROVIDERS.find((p) => p.id === id);
}

export function isProviderId(id: unknown): id is string {
  return typeof id === "string" && PROVIDERS.some((p) => p.id === id);
}

/** Model ids are opaque strings from the vendor; keep them sane. */
export function isValidModelId(model: unknown): model is string {
  return typeof model === "string" && model.length > 0 && model.length <= 200 && /^[\w.:\/@+-]+$/.test(model);
}
