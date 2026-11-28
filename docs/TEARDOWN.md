# Teardown: how the leading open AI-chat / agent platforms are built

*Researched 2026-11-28 from the public repos (default branches at that date) and public docs. **Read for architecture only.** No code from these projects is copied into agentsii. See "Licensing" at the end before you reuse anything.*

| Project | License (checked in `LICENSE`) | What we can do with it |
|---|---|---|
| **LibreChat** (`danny-avila/LibreChat`, ~47.6k★) | MIT | Read, learn from, and reuse snippets if we keep the MIT notice. |
| **AnythingLLM** (`Mintplex-Labs/anything-llm`, ~68.7k★) | MIT | Same as above. |
| **Open WebUI** (`open-webui/open-webui`, ~159.7k★) | "Open WebUI License": BSD-3 **plus a branding clause** | Read only. Clause 4 forbids removing or replacing the "Open WebUI" branding once a deployment has more than 50 users in a rolling 30 days (unless you have permission or an enterprise license). We take ideas only, never code. |
| **LobeChat / LobeHub** (`lobehub/lobe-chat`, ~86.2k★) | "LobeHub Community License": Apache-2.0 **plus conditions** | Read only. Distributing a *derivative work* commercially needs a commercial license from LobeHub. We take ideas only, never code. |

---

## 1. LibreChat (MIT)

**Stack:** Node/Express API (`api/`) with a React + Vite SPA (`client/`), split into workspace packages under `packages/`:
- `packages/api`: TypeScript core
- `packages/data-schemas`: Mongoose models, crypto, and a newer `postgres/` folder
- `packages/data-provider`: shared types
- `packages/client`: shared UI

Storage:
- MongoDB is the primary DB (`MONGO_URI` in `.env.example`).
- Meilisearch powers search (`MEILI_HOST`).
- Redis/ioredis handles cache, rate limits and cross-instance streams.
- Files go to S3, Azure Blob, CloudFront or the local disk (`@aws-sdk/client-s3`, `@azure/storage-blob` in `api/package.json`).

**API and auth:**
- Express routers live in `api/server/routes/*.js`: `auth.js`, `convos.js`, `messages.js`, `keys.js`, `mcp.js`, `agents/chat.js`, `agents/tools.js`, `skills.js`, `schedules.js`, `memories.js`, `files/`.
- Auth uses Passport strategies (`api/strategies`): local, JWT, Google, GitHub, Discord, Apple, OpenID, SAML and LDAP, with 2FA and WebAuthn (`@simplewebauthn/server`).

**User-provided keys ("BYOK"):**
- `api/server/routes/keys.js` handles `PUT/DELETE/GET` for user keys with an expiry.
- Encryption is in `packages/data-schemas/src/crypto/index.ts`: AES-CBC with `CREDS_KEY`/`CREDS_IV`. The legacy path uses a **static IV** from env, and the newer path prepends a random IV.
- *Lesson:* use an AEAD (GCM) cipher with a per-record IV and bind the ciphertext to its owner (AAD). agentsii does this.

**Streaming and long runs:**
- `packages/api/src/stream/GenerationJobManager.ts` treats every generation as a **job**, with pluggable stores in `stream/implementations/`: `InMemoryJobStore`, `RedisJobStore`, `InMemoryEventTransport` and `RedisEventTransport`.
- A client can disconnect and re-attach to a running generation (resume). The same file handles "steering" (injecting a user message into a running agent), approvals and abort.
- Background completion lives in `packages/api/src/agents/background*.ts`, and checkpoints (LangGraph checkpointer) in `agents/checkpoints/`.
- *Lesson:* decouple "the run" from "the HTTP request". We adopt this with a durable workflow plus a resumable stream store.

**Agents, tools and MCP:**
- The agent graph comes from the published `@librechat/agents` package (LangGraph-based); routes are `api/server/routes/agents/*`.
- MCP is a full subsystem in `packages/api/src/mcp/`:
  - `MCPManager.ts`, `UserConnectionManager.ts` (per-user connections) and `ConnectionsRepository.ts`
  - OAuth in `oauth/`
  - `approval.ts` (human approval of tool calls), `domainValidation.ts` and `sandbox.ts`
  - `toolsChanged.ts` (live tool-list refresh) and `audit.ts`
- *Lessons:* MCP needs per-user connections, OAuth, tool approval, domain allow-listing and audit. We copy the **shape**, not the code.

**Code execution:** delegated to an external "Code API" service (`LIBRECHAT_CODE_BASEURL`, `api/server/services/Files/Code/*`), which is a paid hosted sandbox or a self-hosted one.

**RAG:** a separate Python service, `rag_api`, backed by pgvector (`docker-compose.yml` → `RAG_API_URL=http://rag_api:8000`, `vectordb`).

**Other:** schedules (`routes/schedules.js`, `croner`), memories, prompts, shared links, OpenTelemetry and Langfuse.

**Adopt:**
- the job-based generation manager (resumable)
- a per-user MCP connection manager with approvals and audit
- BYOK with expiry
- clean route grouping

**Avoid:**
- MongoDB + Meilisearch + a separate Python RAG service: that's three extra services. We use one Postgres with pgvector and full-text search.
- a static IV
- a giant Express monolith that is hard to run serverless

---

## 2. AnythingLLM (MIT)

**Stack:** three Node apps:
- `server/`: Express + Prisma (`server/prisma/schema.prisma`, SQLite by default with a Postgres option)
- `collector/`: a document-ingestion service with `processSingleFile`, `processLink`, OCR, Whisper and a puppeteer scraper
- `frontend/`: React + Vite

There is also an `embed/` widget and a `browser-extension/`.

**API and auth:**
- Express endpoints live in `server/endpoints/` (`api/`, `embed/`, `mobile/`, `extensions/`).
- Auth is single-user password or multi-user with roles (`users`, `recovery_codes`, `password_reset_tokens`, `api_keys` in the Prisma schema).

**Secrets:** `server/utils/EncryptionManager` uses AES-256-CBC with a random IV per value (no AEAD).

**Agents ("aibitat"):** `server/utils/agents/aibitat/`.
- A home-grown multi-agent loop with a provider adapter per vendor (`providers/*.js`, 40+ vendors).
- Plugins (`plugins/`) cover web-browsing, web-scraping, sql-agent, filesystem, create-files, generate-image, gmail, google-calendar, outlook, memory, `create-scheduled-job` and `request-user-input` (human-in-the-loop).
- Agent sessions stream over **WebSocket** (`plugins/websocket.js`, `http-socket.js`).
- "Agent flows" are a no-code builder in `server/utils/agentFlows`.

**MCP:** `server/utils/MCP/hypervisor/index.js` manages MCP server processes (stdio) for the instance.

**RAG:**
- Pluggable vector DBs in `server/utils/vectorDbProviders/`: lance (default, embedded), pgvector, chroma, qdrant, pinecone, milvus, weaviate, astra and zilliz.
- Embedders are in `EmbeddingEngines/` and rerankers in `EmbeddingRerankers/`.
- Workspaces own documents (`workspace_documents`, `document_vectors`).

**Background jobs:** `server/utils/BackgroundWorkers/index.js` runs Bree worker threads plus `p-queue` for scheduled jobs (`scheduled_jobs`, `scheduled_job_runs` tables), document sync and memory extraction.

**Adopt:**
- the "workspace = knowledge + agent config" mental model
- human-in-the-loop `request-user-input` as a first-class tool
- a scheduled-jobs table with a runs table
- reranking after vector search

**Avoid:**
- in-process worker threads, which don't survive serverless or redeploys; we use a durable workflow engine
- stdio MCP processes on a shared server, a security and multi-tenant problem; we use remote MCP (Streamable HTTP) by default and stdio only inside a sandbox
- CBC without authentication

---

## 3. Open WebUI (read-only, branding clause)

**Stack:**
- Backend: Python FastAPI (`backend/open_webui/`), SQLAlchemy models with Alembic migrations (`migrations/`, `alembic.ini`).
- Frontend: SvelteKit (`src/routes`, `src/lib`).
- Realtime: socket.io (`backend/open_webui/socket/main.py`, `redis_room_channels.py`).
- Optional Redis.

**API:**
- Routers live in `backend/open_webui/routers/`: `auths.py`, `chats.py`, `openai.py`, `ollama.py`, `retrieval.py`, `knowledge.py`, `tools.py`, `functions.py`, `memories.py`, `automations.py`, `skills.py`, `images.py`, `audio/`, `mfa.py` and `scim.py`.
- `openai.py` and `ollama.py` are proxies to model backends.

**Tools and functions:**
- Users and admins write Python "tools/functions".
- `backend/open_webui/utils/plugin.py` loads them with `exec(content, module.__dict__)` **inside the server process**.
- *Lesson:* never run user code in the API process. We always use an isolated sandbox.
- Also useful: `utils/tool_approval.py`, `tool_permissions.py`, `tool_search.py`, `subagents.py`, `context_compaction.py`, `utils/mcp/` and `ask_user.py`.

**Code interpreter:** Pyodide in the browser (`src/lib/pyodide`, `static/pyodide`), or a Jupyter backend (`utils/code_interpreter.py`).

**RAG:** `backend/open_webui/retrieval/`: loaders, vector backends (`retrieval/vector`), web search (`retrieval/web`) and an external reranker.

**Adopt (ideas only):**
- context compaction for long chats
- tool search, so huge MCP tool lists don't flood the prompt
- tool permissions and approval
- realtime presence through a pub/sub channel

**Avoid:**
- in-process `exec`
- Python + Node split stacks
- branding-locked code: we copy nothing

---

## 4. LobeChat / LobeHub (read-only, commercial-derivative restriction)

**Stack (closest to ours):**
- Next.js App Router with a backend under `src/app/(backend)/`.
- Routes include `webapi/chat/[provider]/route.ts` (provider-routed streaming chat), `trpc/{lambda,async,mobile,tools}`, `api/agent/[[...route]]`, `api/workflows/[[...route]]` and `oidc/*`.
- Database: **Drizzle ORM + Postgres** in `packages/database/src/schemas/*.ts`, including `betterAuth.ts`, `agent.ts`, `agentCronJob.ts`, `asyncTask.ts`, `rag.ts` (pgvector `vector('embeddings', { dimensions: 1024 })`), `message.ts`, `topic.ts`, `apiKey.ts`, `device.ts` and `rbac.ts`.
- Root `package.json` dependencies include `better-auth`, `drizzle-orm`, `@trpc/*`, `@upstash/workflow`, `@upstash/qstash`, `@neondatabase/serverless`, `stripe`, `@modelcontextprotocol/client` and `zustand`.

**Architecture:** a large monorepo of small packages (`packages/`):
- `model-runtime` (provider adapters), `agent-runtime`, `context-engine` and `conversation-flow`
- one package per built-in tool (`builtin-tool-web-browsing`, `builtin-tool-cloud-sandbox`, `builtin-tool-knowledge-base`, `builtin-tool-memory`, `builtin-tool-image-generation`, `builtin-tool-task`, …)
- `ssrf-safe-fetch`, `web-crawler`, `file-loaders` and `python-interpreter`
- `device-*` packages (desktop bridge and device sync)

**Long runs:** async tasks (`asyncTask.ts`) driven by **Upstash Workflow/QStash**, a durable HTTP-step engine that fits serverless.

**Adopt (ideas only):**
- Next.js + Drizzle + Postgres/pgvector + Better Auth: the same choice we made independently, which confirms it scales
- one package per tool
- an SSRF-safe fetch layer
- a durable workflow engine for agent runs and cron
- a provider-routed chat endpoint

**Avoid:**
- copying any code: the license blocks commercial derivatives
- tRPC everywhere: we use plain route handlers and an OpenAPI contract so the iOS app can call the same API

---

## What agentsii takes from all four

| Concern | Decision | Inspired by |
|---|---|---|
| Stack | Next.js (App Router) on Vercel, TypeScript end to end | LobeChat |
| DB | One Postgres (Neon) with **pgvector** for RAG and FTS for search | LobeChat, LibreChat's rag_api (collapsed into one DB) |
| ORM/migrations | Drizzle + drizzle-kit SQL migrations | LobeChat |
| Auth | Better Auth (email/password now; passkeys, OAuth, 2FA later) | LobeChat, LibreChat |
| BYOK | AES-256-GCM, per-record IV, AAD = user + provider + row, KEK rotation | improves on LibreChat/AnythingLLM (CBC) |
| Streaming | AI SDK UI-message stream over **SSE**, persisted on the server, consumed even after a client disconnect; resumable streams in phase 2 | LibreChat GenerationJobManager |
| Long runs and schedules | Durable workflows (Vercel Workflow), runs table, cron | LobeChat (Upstash Workflow), AnythingLLM (scheduled_jobs) |
| Agents | Provider-neutral AI SDK tool-loop agents; supervisor and sub-agents | LibreChat agents, AnythingLLM aibitat |
| MCP | Remote (Streamable HTTP) per user, OAuth, approvals, domain allow-list, audit | LibreChat `packages/api/src/mcp` |
| Code execution | Isolated microVM sandbox, never in-process | Open WebUI's `exec` is the anti-pattern |
| Big tool lists | Tool search and deferred tool loading | Open WebUI `tool_search.py`, LibreChat `mcp/defer.ts` |
| Long chats | Context compaction | Open WebUI `context_compaction.py` |

## Licensing rules for this repo
1. agentsii source is **proprietary, all rights reserved** (`LICENSE`).
2. No code from Open WebUI or LobeChat/LobeHub. Ideas and architecture only.
3. Code taken from MIT/Apache projects must be listed in `THIRD_PARTY_NOTICES.md` with its license text, and must keep its copyright header. As of phase 1 **nothing was copied**; every file was written for agentsii.
4. npm dependencies keep their own licenses. Run a license scan before each release (planned in CI).
