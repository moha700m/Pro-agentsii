
function required(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is not set`);
  return v;
}

export const env = {
  get databaseUrl() { return required("DATABASE_URL"); },
  get authSecret() { return required("BETTER_AUTH_SECRET"); },
  /** Origins allowed to call the auth API: the canonical URL plus this deployment's own Vercel hostnames. */
  get trustedOrigins() {
    const hosts = [process.env.VERCEL_PROJECT_PRODUCTION_URL, process.env.VERCEL_BRANCH_URL, process.env.VERCEL_URL]
      .filter(Boolean).map((h) => `https://${h}`);
    const extra = (process.env.AGENTSII_TRUSTED_ORIGINS ?? "").split(",").map((s) => s.trim()).filter(Boolean);
    return [...new Set([this.authUrl.replace(/\/$/, ""), ...hosts, ...extra])];
  },
  get authUrl() {
    if (process.env.BETTER_AUTH_URL) return process.env.BETTER_AUTH_URL;
    if (process.env.VERCEL_PROJECT_PRODUCTION_URL) return `https://${process.env.VERCEL_PROJECT_PRODUCTION_URL}`;
    return "http://localhost:3000";
  },
  /** Dev/test only: lets a custom OpenAI-compatible endpoint live on localhost. */
  get allowPrivateEndpoints() { return process.env.AGENTSII_ALLOW_PRIVATE_ENDPOINTS === "1" && process.env.VERCEL_ENV !== "production"; },
  /** Local/CI e2e only: relaxes auth rate limits. Ignored on Vercel. */
  get testMode() { return process.env.AGENTSII_TEST_MODE === "1" && !process.env.VERCEL_ENV; },
  /** When sign-ups are closed, only these emails may still register (comma-separated). */
  get ownerEmails() { return (process.env.AGENTSII_OWNER_EMAILS ?? "").split(",").map((e) => e.trim().toLowerCase()).filter(Boolean); },
  get signupsOpen() { return process.env.AGENTSII_SIGNUPS !== "closed"; },
};
