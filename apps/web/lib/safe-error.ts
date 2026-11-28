/** Maps provider errors to a short code the UI localizes. Never forwards raw provider text. */
export function safeErrorCode(e: unknown): string {
  const err = e as { statusCode?: number; lastError?: { statusCode?: number }; cause?: { statusCode?: number }; data?: unknown } | undefined;
  const status = err?.statusCode ?? err?.lastError?.statusCode ?? err?.cause?.statusCode;
  const msg = `${status ?? ""} ${e instanceof Error ? e.message : typeof e === "string" ? e : JSON.stringify(e ?? "")}`;
  return /401|403|unauthori[sz]ed|forbidden|invalid.*key|incorrect api key|no auth/i.test(msg) ? "provider_auth"
    : /402|payment required|insufficient (funds|balance|credit)/i.test(msg) ? "provider_balance"
    : /429|rate.?limit|quota|too many requests/i.test(msg) ? "provider_rate_limit"
    : /404|not found|does not exist|unknown model|no endpoints/i.test(msg) ? "provider_model"
    : "provider_error";
}
export const safeErrorText = (e: unknown) => JSON.stringify({ error: safeErrorCode(e) });
