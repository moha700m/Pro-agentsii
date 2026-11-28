# agentsii

منصة وكلاء ذكاء اصطناعي خاصة: باك-إند حقيقي (Next.js على Vercel + Postgres/pgvector) + واجهة ويب عربية/إنقليزية + تطبيق iOS أصلي. كل مستخدم يحط مفاتيح مزوّديه (BYOK) وتنحفظ مشفّرة.

Private AI-agents platform: a real backend (Next.js on Vercel + Postgres/pgvector), an Arabic/English web app and a native iOS app. Bring your own provider keys, encrypted server-side.

- Architecture: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) · Teardown of LibreChat / AnythingLLM / Open WebUI / LobeChat: [`docs/TEARDOWN.md`](docs/TEARDOWN.md)
- License: proprietary, all rights reserved (`LICENSE`).

## Web platform (apps/web) — phase 1
Monorepo: pnpm + Turborepo — `apps/web` (Next.js 16 UI + API), `packages/core` (AES-256-GCM key envelopes, SSRF guard, provider registry), `packages/db` (Drizzle schema + migrations, pgvector).

Built: email/password auth (Better Auth), encrypted BYOK keys (OpenAI, Anthropic, Gemini, OpenRouter, xAI, Venice, Groq, DeepSeek, any OpenAI-compatible URL), live model lists, streaming chat over SSE persisted server-side, conversation history, audit log, RTL/LTR.

### Run locally
```bash
pnpm install
# Postgres 17 + pgvector running; then:
cp apps/web/.env.example apps/web/.env.local   # fill DATABASE_URL, BETTER_AUTH_SECRET (openssl rand -base64 32), AGENTSII_KEK (openssl rand -hex 32)
DATABASE_URL=... pnpm db:migrate
pnpm dev            # http://localhost:3000
```
Tests: `pnpm test` (unit) · `node apps/web/e2e/mock-provider.mjs & node apps/web/e2e/api-smoke.mjs` · `pnpm --filter @agentsii/web e2e` (Playwright). CI: `.github/workflows/web.yml`.

---

## iOS app
تطبيق iOS أصلي (SwiftUI) لوكلاء الذكاء الاصطناعي: محادثة ببث مباشر، وكلاء وفرق بمشرف، أدوات ومهارات، و MCP عن بعد، وكل مستخدم يحط مفاتيحه (BYOK) وتنحفظ في Keychain.

A native SwiftUI AI-agents workspace: streaming chat, agents and supervised teams, tools, skills and remote MCP — bring your own provider keys (stored in the iOS Keychain).

## Build
GitHub Actions (`.github/workflows/build.yml`) on `macos-26`:
1. `xcodegen generate`
2. Unit tests (Swift Testing)
3. Simulator screenshots + a live end-to-end check (streaming + tool calls + MCP)
4. Unsigned IPA (`CODE_SIGNING_ALLOWED=NO`) → artifact + GitHub Release

Sign on device with ESign (or any sideloading tool). No secrets live in this repo.

## Providers
OpenAI · Anthropic · Google Gemini · OpenRouter · Venice · any OpenAI-compatible URL (Groq, DeepSeek, Ollama, LM Studio…).

Fonts: IBM Plex Sans Arabic (SIL OFL, see `Agentsii/Resources/Fonts/OFL.txt`).
