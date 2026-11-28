
function required(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is not set`);
  return v;
}

export const env = {
  get databaseUrl() { return required("DATABASE_URL"); },
  get authSecret() { return required("BETTER_AUTH_SECRET"); },
  get authUrl() { return process.env.BETTER_AUTH_URL ?? "http://localhost:3000"; },
  /** Dev/test only: lets a custom OpenAI-compatible endpoint live on localhost. */
  get allowPrivateEndpoints() { return process.env.AGENTSII_ALLOW_PRIVATE_ENDPOINTS === "1" && process.env.VERCEL_ENV !== "production"; },
  /** Local/CI e2e only: relaxes auth rate limits. Ignored on Vercel. */
  get testMode() { return process.env.AGENTSII_TEST_MODE === "1" && !process.env.VERCEL_ENV; },
  get signupsOpen() { return process.env.AGENTSII_SIGNUPS !== "closed"; },
};
