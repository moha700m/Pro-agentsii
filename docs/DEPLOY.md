# Deploying agentsii (web + API)

Production runs on **Vercel (Hobby, free)** with **Neon Postgres + pgvector (free)**. Region: `fra1` (functions) / `aws-eu-central-1` (DB).

## Environment variables (Vercel → Project → Settings → Environment Variables)

| Name | Notes |
|---|---|
| `DATABASE_URL` | Neon **pooled** connection string. Sensitive. |
| `BETTER_AUTH_SECRET` | `openssl rand -base64 32`. Sensitive. |
| `BETTER_AUTH_URL` | Canonical production URL, e.g. `https://agentsii-moha700ms-projects.vercel.app`. Falls back to `VERCEL_PROJECT_PRODUCTION_URL`. |
| `AGENTSII_KEK` / `AGENTSII_KEK_ID` | Key-encryption key for BYOK secrets (`openssl rand -hex 32`) and its id. **Losing the KEK makes stored provider keys unreadable.** |
| `AGENTSII_SIGNUPS` | `closed` (default for production) — private mode. |
| `AGENTSII_OWNER_EMAILS` | Comma-separated emails that may still sign up while sign-ups are closed. |
| `AGENTSII_TRUSTED_ORIGINS` | Optional extra origins (custom domains). |

Never commit any of these. `.env.local` is git-ignored.

## Database migrations

From a machine that can reach Postgres on 5432: `pnpm --filter @agentsii/db migrate`.
Where 5432 is blocked, use the WebSocket migrator (Neon's 443 proxy):

```bash
DATABASE_URL=… pnpm --filter @agentsii/db exec tsx src/migrate-ws.ts
```

## Private mode admin

Create or remove an account directly (password read from a file, never from argv):

```bash
DATABASE_URL=… node apps/web/scripts/user-admin.mjs create you@example.com ./pw.txt "Name"
DATABASE_URL=… node apps/web/scripts/user-admin.mjs delete you@example.com
```

## Deployment protection

`ssoProtection = prod_deployment_urls_and_all_previews`: the production alias is public (needed by the iOS app), while preview and per-deployment URLs require a Vercel login.

## Live smoke (opt-in, free model)

```bash
LIVE=1 BASE=https://… LIVE_EMAIL=… LIVE_PASSWORD_FILE=… OPENROUTER_API_KEY=… \
LIVE_MODEL='baidu/ernie-5.5-flash-preview:free' SHOTS_DIR=… \
pnpm --filter web exec playwright test e2e/live.spec.ts --project=desktop
```

## Neon "claimable" database

The current database was created as an unclaimed Neon project, which **expires 72h after creation (2026-12-01 ~22:59 Asia/Riyadh)** unless claimed into a Neon account. Claiming rotates the password, so update `DATABASE_URL` in Vercel and redeploy afterwards.
