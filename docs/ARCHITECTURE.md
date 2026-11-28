# agentsii platform architecture

agentsii is a private, general-purpose AI-agents platform with web and iOS clients and one real backend. Users bring their own provider keys (BYOK). Agents use tools, skills and MCP servers, run long jobs durably, and can be scheduled. A scoped cybersecurity module works only on targets the user owns or is authorized to test.

Status legend: ✅ built in phase 1 · 🟡 planned (phase N)

---

## 1. Hosting: Vercel (chosen) vs Cloudflare Workers

| Need | Vercel | Cloudflare Workers |
|---|---|---|
| Next.js App Router (web UI + API in one app) | Native, zero adapters | Works through OpenNext, with some Node API gaps |
| Long streaming responses (agent runs of minutes) | Fluid compute with `maxDuration` up to 300–800 s, plus Workflow for anything longer | Fine for streaming. CPU-time limits; Durable Objects needed for state |
| Durable multi-step runs, retries, sleeps, cron | **Vercel Workflow** (`workflow` package: `"use workflow"`/`"use step"`), plus Vercel Cron | Workflows plus Durable Objects (good), but a different programming model from our Next app |
| Isolated code execution and security tools | **Vercel Sandbox** (`@vercel/sandbox`, Firecracker microVMs, egress controls) | Sandbox SDK / Containers (newer) |
| Postgres + pgvector | Neon through the Marketplace (serverless driver, branching per preview) | Neon through Hyperdrive (fine) |
| Object storage | Vercel Blob | R2 (cheaper egress) |
| AI SDK | First-party | Works |
| What the owner already uses | Already deploys `jb-ai` on Vercel | — |

**Decision: Vercel.** Everything lives in one TypeScript app on one platform: UI, API, durable workflows, sandboxes, cron, blob and Postgres. That's the least moving parts for a one-person product, and it's what the owner already runs. Cloudflare stays an option for two narrow jobs later: Durable Objects for realtime presence or live streams, and R2 if file egress gets expensive. The code avoids lock-in: the DB is plain Postgres, the AI layer is provider-neutral, and storage sits behind an interface.

---

## 2. System overview

```
 iOS app (SwiftUI) ─┐                         ┌─ Provider APIs (user keys): OpenAI · Anthropic · Gemini · OpenRouter · xAI · Venice · Groq · DeepSeek · custom
 Web (Next.js UI) ──┼─ HTTPS / SSE ─► Next.js route handlers (apps/web/app/api/*)
                    │                   │  auth (Better Auth) · rate limit · zod validation · audit
                    │                   ├─► Agent runtime (AI SDK, provider-neutral)  ──► Tools / MCP / Sandbox
                    │                   ├─► Durable runs (Vercel Workflow) ── long agent runs, schedules, ingestion
                    │                   ├─► Postgres (Neon) + pgvector  ── users, keys(enc), chats, runs, agents, RAG chunks, audit
                    │                   ├─► Blob storage ── uploads, artifacts, generated media
                    │                   └─► Redis (Upstash) ── rate limits, resumable-stream buffers, pub/sub (phase 2)
 Admin (web) ───────┘
```

### Monorepo layout (pnpm + Turborepo) ✅
```
apps/web            Next.js 16 app: UI + API (the backend)
packages/core       crypto (AES-256-GCM envelopes), SSRF guard, provider registry (no framework deps)
packages/db         Drizzle schema, SQL migrations, pooled client
Agentsii/, AgentsiiTests/, project.yml   existing native iOS app (built by .github/workflows/build.yml)
docs/               TEARDOWN.md, ARCHITECTURE.md
```
Planned packages: `packages/agent` (runtime and orchestration), `packages/tools-*` (one per tool family), `packages/mcp`, `packages/security` (scope engine), `packages/sdk` (typed client shared by web and iOS).

---

## 3. Data (Postgres + pgvector, Drizzle) ✅ schema · 🟡 later tables

Phase 1 tables (`packages/db/src/schema.ts`, migration `0000_init.sql`):

| Table | Purpose |
|---|---|
| `user`, `session`, `account`, `verification` | Better Auth core |
| `provider_key` | BYOK. `ciphertext` is an AES-256-GCM envelope; also `last4` and an optional SSRF-checked `base_url`. Unique on (user, provider, label) |
| `conversation`, `message` | Chats. `message.parts` stores AI SDK UIMessage parts as jsonb, so reasoning, tool calls and files fit without schema changes |
| `run` | Every generation, agent run or scheduled job: status, provider, model, tokens, error and timing. Used for usage meters and quotas |
| `agent` | Agent definitions (instructions, model, tool list) |
| `document`, `chunk` | Knowledge base. `chunk.embedding vector(1536)` with an **HNSW cosine index** |
| `audit_event` | Security-relevant actions (key saved or deleted; later: tool approvals and security-module actions) |

Every user-owned row cascades on user delete.

Later tables:
- `api_token` (iOS and personal tokens, phase 2)
- `mcp_server` plus encrypted OAuth tokens (2)
- `tool_approval` (2)
- `schedule` and `schedule_run` (5)
- `subscription`, `invoice` and `usage_ledger` (6)
- `device` (5)
- `security_target`, `security_authorization`, `security_job` and `finding` (7)

---

## 4. Auth ✅
- **Better Auth** with the Drizzle adapter. Email and password (min 10 characters), 30-day sessions with daily rolling, a cookie cache, the built-in rate limit, and secure cookies on https.
- **Private mode:** `AGENTSII_SIGNUPS=closed` turns off public sign-up, so it's owner-only plus invited users.
- 🟡 Phase 2:
  - bearer API tokens for the iOS app (Better Auth `bearer`/`apiKey` plugins)
  - passkeys and TOTP 2FA
  - Google/Apple OAuth
  - an admin role (`admin` plugin)
  - email verification and reset via SMTP (Resend)

## 5. BYOK key storage ✅
- `packages/core/src/crypto.ts` uses an **envelope** with the format `v1:<kekId>:<iv>:<ct+tag>`.
- The cipher is AES-256-GCM with a fresh 96-bit IV per record. AAD is `agentsii|user:<id>|provider:<p>|key:<rowId>`, so a ciphertext copied to another user, provider or row fails to decrypt.
- The KEK comes only from env (`AGENTSII_KEK`, 32 random bytes). `AGENTSII_KEK_ID` labels it, and older KEKs stay readable as `AGENTSII_KEK_<id>`; `rewrapSecret` supports rotation.
- 🟡 Phase 6+: per-user DEKs wrapped by a cloud KMS.
- Keys are decrypted only inside the request that uses them and are never returned or logged. The UI shows `••••last4`. Saving and deleting a key writes an `audit_event`.
- **Custom endpoints** (`custom` provider) go through `assertSafeOutboundUrl`:
  - https only, no credentials in the URL
  - DNS is resolved and every A/AAAA record is checked against private, loopback, link-local, CGNAT and metadata ranges
  - it is re-checked on every use

## 6. Chat + streaming ✅
`POST /api/chat` (`apps/web/app/api/chat/route.ts`) runs these steps:
1. Session check, then a per-user rate limit (30/min; Redis in phase 2).
2. zod validation of `{ id, message, provider, model }`. The client sends **only the new message**; history is loaded from the DB, so the client can't rewrite it.
3. Ownership check. A conversation id that belongs to someone else returns 404.
4. Resolve and decrypt the user's key, then build the model with the provider-neutral factory (`lib/models.ts`): `@ai-sdk/openai`, `anthropic`, `google`, and `openai-compatible` for every other vendor.
5. Persist the user message, then create a `run` row with status `running`.
6. `streamText(...)` → `toUIMessageStream` → **SSE** (`text/event-stream`). `consumeStream()` keeps generating and saving even if the client disconnects. `onEnd` saves the assistant message and updates the run (tokens, status).
7. Provider errors map to safe codes (`provider_auth`, `provider_balance`, …) that the UI localizes. Raw vendor errors never reach the client.

Also built:
- `GET /api/models` lists the vendor's live models with the user's key.
- `/api/conversations` handles list, get and delete.
- `/api/keys` handles list, save and delete.
- `/api/health` checks the DB.

🟡 Phase 2: **resumable streams.** Each run writes its SSE chunks to Redis, and `GET /api/chat/[id]/stream` re-attaches after a reload or a mobile network switch (the LibreChat job-store idea, built on AI SDK resume-stream support).

## 7. Agent runtime 🟡 (phase 2)
- **Provider-neutral:** AI SDK tool-loop agents (`ToolLoopAgent` / `streamText` with tools and stop conditions). The same agent runs on any provider the user has a key for.
- **Composition:** the agent prompt is built from base instructions, agent instructions, enabled **skills**, memory snippets and RAG context. Tools are chosen per agent; a large MCP catalog goes through **tool search** and deferred loading so the prompt stays small.
- **Teams (Auto mode, ported from the iOS app):**
  1. A planner builds a task-specific team (roles, tools, model per role).
  2. A supervisor runs the members as sub-agents (parallel steps).
  3. It re-plans on failure and produces a synthesis.
  4. Every member step is a durable workflow step.
- **Human-in-the-loop:** tools flagged `needsApproval` pause the run. The approval card shows on web and iOS (push), and the run resumes durably.
- **Long chats:** context compaction (summarize older turns) plus token budgeting per model.
- **Durability:** a run longer than the function limit becomes a **Vercel Workflow**. Steps are retried and idempotent, can `sleep`, and survive deploys. Run status and partial output stream to the client through the resumable stream.

## 8. Tool modules (all behind one `Tool` interface: zod schema, permission scope, rate limit, audit)

| Module | Phase | Design |
|---|---|---|
| **MCP client** | 2 | Remote Streamable-HTTP/SSE servers per user (`@ai-sdk/mcp` / `@modelcontextprotocol/sdk`), OAuth 2.1 with tokens encrypted like keys, a domain allow-list plus the SSRF guard, a per-tool approval policy and a live tool-list refresh. stdio servers run **only inside a sandbox** |
| **Skills** | 2 | Versioned instruction packs (markdown plus optional scripts) attached to agents, with a skill store |
| **Web search and browsing** | 3 | Search API (BYOK: Brave/Tavily/Exa) plus a fetch-and-readability step through the SSRF-safe fetch. Real browsing runs headless Chromium **inside the sandbox** (Playwright), returning text, screenshots and citations |
| **Knowledge base / RAG** | 3 | Upload to Blob, then an ingestion workflow (parse PDF/DOCX/HTML, chunk, embed with the user's embedding key), then `chunk` rows. Hybrid retrieval: pgvector HNSW plus Postgres FTS, merged and optionally reranked. Citations in answers |
| **Code execution** | 4 | **Vercel Sandbox** microVM per run (Python/Node), no network by default, CPU/time/memory caps, files in/out via Blob, artifacts (charts, files, HTML previews) shown in chat |
| **Image generation** | 4 | AI SDK `generateImage` with the user's key (OpenAI, Gemini, xAI, Venice, Fal…); results to Blob |
| **Voice** | 4 | `transcribe` (speech-to-text) and `generateSpeech` (text-to-speech) through the AI SDK with the user's key; push-to-talk on iOS |
| **Scheduled agents** | 5 | `schedule` rows (cron, timezone) run by Vercel Cron, which starts a workflow per due schedule. Results go to the inbox, push and email. Quotas apply |
| **Memory** | 3 | Facts extracted after chats; the user can approve or edit them (same UX as iOS); embeddings for recall |
| **Device sync** | 5 | iOS signs in with a bearer token; conversations, agents, skills and settings sync from the server (last-writer-wins plus `updated_at` cursors), push via APNs |
| **Subscriptions** | 6 | Plans in DB with limits (runs/day, sandbox minutes, storage, scheduled agents). **Stripe** (cards, Apple Pay) plus a **Saudi gateway** (Moyasar or Tap: mada, STC Pay, Apple Pay; SAR, VAT 15%). Webhooks go to the `subscription` table, and an entitlement check runs in every tool. BYOK means users pay providers directly, so we charge for the platform |
| **Admin** | 6 | Users, plans, usage, audit log viewer, kill switches per tool |
| **Cybersecurity** | 7 | See §9: scoped, authorization-gated |

## 9. Cybersecurity module: authorization-scoped by design 🟡 (phase 7)

**Purpose:** let the owner run security testing (red-team exercises, vulnerability scanning, reverse engineering) **against assets they own or are explicitly authorized to test**. It is never a tool for attacking third parties. The scope check sits in the tool layer, not in the prompt, so no prompt can widen it.

### 9.1 Target registry and ownership verification
A security tool can only act on a **verified target**. Tools take `target_id`, never a raw host or URL.

| Target type | How ownership or authorization is proven |
|---|---|
| Domain / subdomain | DNS TXT record `agentsii-verify=<token>` on the apex, or `https://<host>/.well-known/agentsii-verify.txt` containing the token |
| IP / CIDR | Reverse DNS to a verified domain, **or** a cloud-account attestation (an AWS/GCP/Azure read-only role showing the IP belongs to the user's account), **or** an uploaded authorization letter (below) |
| Web app URL | Must sit under a verified domain |
| Code repo | GitHub App installation on that repo (proves access) |
| Binary / APK / IPA (reverse engineering) | Uploaded by the user, who attests they own it or have the right to analyze it (their own app, licensed for analysis, malware sample for defense). Analysis runs offline in a sandbox |
| Third-party engagement | **Authorization record** (`security_authorization`): client name, signed scope document (PDF upload), in-scope assets, out-of-scope assets, allowed techniques, test window (start/end), emergency contact. It expires automatically |

Verification is re-checked before each job: DNS and well-known checks run again, expired authorizations block the job, and if the target's IPs changed outside the verified scope, the job stops.

### 9.2 Enforcement layers
1. **Policy engine** (`packages/security`). Each tool declares the technique class it uses: `recon-passive`, `scan-safe`, `scan-intrusive`, `exploit-verify`, `re-static` or `re-dynamic`. A job runs only if the target is verified, the window is open, and the technique is in the authorization's allowed list.
2. **Network egress lock.** Scanners run in a Vercel Sandbox whose egress allow-list is set to **exactly the resolved IPs and ports of the verified target**. Packets to anything else are dropped. This blocks "scan the whole internet" requests and prompt-injected target swaps.
3. **Rate and impact limits.** Requests-per-second caps and no destructive payloads. DoS and stress testing, credential stuffing, and brute force against third-party login services aren't offered.
4. **Human confirmation** for intrusive classes: the user approves each intrusive job (target, technique and window shown), like tool approvals.
5. **Immutable audit:**
   - every job, target check, command and result hash goes to `audit_event`
   - findings are stored per target
   - exports are supported (report PDF/Markdown)
6. **Model-side guardrails** (defense in depth, not the primary control): the security agent's instructions refuse requests outside verified scope and refuse malware/ransomware development, phishing kits, and evasion aimed at third parties.
7. **Kill switch:** admins can disable the module globally or per user; anomalous patterns (many targets, failed verifications) auto-suspend it.

### 9.3 What the module includes (all scoped)
- **Recon (passive):** DNS records, certificate transparency, exposed-service inventory of *your* hosts, tech fingerprinting.
- **Vulnerability scanning:** templated checks (e.g. nuclei-style templates, TLS and headers config, known-CVE version checks), dependency and SBOM scanning for linked repos, secret scanning, SAST on your code.
- **Red-team exercises:** an agent-planned attack path *within the authorization*, with every step approval-gated, plus proof-of-concept verification that's non-destructive by default and an evidence log.
- **Reverse engineering:** static analysis of user-supplied binaries (strings, imports, disassembly/decompilation with Ghidra/radare2-class tools in the sandbox), mobile app analysis (your own IPA/APK: entitlements, ATS, hard-coded secrets), and dynamic analysis in a no-network sandbox.
- **Reporting:** severity, evidence, reproduction steps and fix guidance, plus re-test.

## 10. Security baseline (platform) ✅ / 🟡

Built ✅:
- security headers (HSTS, nosniff, frame-deny, referrer, permissions)
- zod validation on every route
- per-user data isolation on every query, with an e2e test (`e2e/api-smoke.mjs` checks that user B gets 404 on user A's chat)
- the SSRF guard
- encrypted BYOK
- an audit log
- no secrets in the repo; CI generates throwaway secrets per run

🟡 Phase 2:
- CSP with nonces
- Redis rate limits
- CSRF review for non-auth POSTs (same-site cookies plus origin check)
- a dependency and license scan in CI
- 🟡 phase 8: pen-test of agentsii itself

## 11. Environments and deploy
- **Local:** Postgres 17 + pgvector, `pnpm db:migrate`, `pnpm dev` (see README).
- **CI** (`.github/workflows/web.yml`):
  1. `pgvector/pgvector:pg17` service
  2. typecheck and unit tests
  3. migrations and build
  4. API smoke against a local mock provider (no real keys)
  5. Playwright desktop and mobile (RTL), with screenshots uploaded
- **iOS CI** (`build.yml`) now runs only when iOS files change.
- **Deploy (when approved):** a Vercel project with `apps/web` as root, Neon Postgres through the Marketplace (pgvector enabled), env vars `DATABASE_URL`, `BETTER_AUTH_SECRET`, `BETTER_AUTH_URL`, `AGENTSII_KEK`, `AGENTSII_KEK_ID` and `AGENTSII_SIGNUPS=closed`, and migrations in the build step. A Neon branch per preview.
