import "server-only";
import { betterAuth } from "better-auth";
import { APIError } from "better-auth/api";
import { drizzleAdapter } from "better-auth/adapters/drizzle";
import { nextCookies } from "better-auth/next-js";
import { account, session, user, verification } from "@agentsii/db";
import { db } from "./db";
import { env } from "./env";

export const auth = betterAuth({
  appName: "agentsii",
  baseURL: env.authUrl,
  trustedOrigins: env.trustedOrigins,
  secret: env.authSecret,
  database: drizzleAdapter(db(), { provider: "pg", schema: { user, session, account, verification } }),
  emailAndPassword: {
    enabled: true,
    minPasswordLength: 10,
    // Closed mode: sign-up stays available only for the owner allowlist (AGENTSII_OWNER_EMAILS).
    disableSignUp: !env.signupsOpen && env.ownerEmails.length === 0,
  },
  session: {
    expiresIn: 60 * 60 * 24 * 30,
    updateAge: 60 * 60 * 24,
    cookieCache: { enabled: true, maxAge: 5 * 60 },
  },
  rateLimit: { enabled: !env.testMode, window: 60, max: 30, customRules: { "/sign-in/email": { window: 60, max: 5 }, "/sign-up/email": { window: 60, max: 3 } } },
  advanced: { useSecureCookies: env.authUrl.startsWith("https://") },
  telemetry: { enabled: false },
  databaseHooks: {
    user: {
      create: {
        before: async (u) => {
          if (!env.signupsOpen && !env.ownerEmails.includes(u.email.toLowerCase())) {
            throw new APIError("FORBIDDEN", { message: "Sign-ups are closed." });
          }
          return { data: u };
        },
      },
    },
  },
  plugins: [nextCookies()],
});

export type Session = typeof auth.$Infer.Session;
