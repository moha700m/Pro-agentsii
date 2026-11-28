"use client";
import { useChat } from "@ai-sdk/react";
import { WorkflowChatTransport } from "@ai-sdk/workflow/client";
import type { UIMessage } from "ai";
import { ArrowUp, Bot, Brain, KeyRound, MessageSquare, Square, Users } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useMemo, useRef, useState } from "react";
import { Streamdown } from "streamdown";
import type { Dict } from "@/lib/i18n";
import { ApprovalCard, TeamCard, ToolPart } from "./message-parts";
import { ModelPicker } from "./model-picker";

const STORE = "agentsii:model";

function errorText(e: Error | undefined, t: Dict) {
  if (!e) return null;
  // Errors arrive as {"error":code} (stream) or "Failed to fetch chat: 400 {…}" (HTTP).
  const m = /\{[\s\S]*\}/.exec(e.message);
  try {
    const j = JSON.parse(m ? m[0] : e.message) as { error?: string; message?: string };
    return (j.error && t.errors[j.error]) || t.error;
  } catch {
    return t.error;
  }
}

type Mode = "chat" | "team";
interface AgentOption { id: string; name: string }

export function Chat({ id: idProp, isNew, initialMessages, providers, initialProvider, initialModel, agents = [], initialAgentId, activeRun, t }: {
  id: string; isNew?: boolean; initialMessages: UIMessage[]; providers: string[]; initialProvider?: string; initialModel?: string;
  agents?: AgentOption[]; initialAgentId?: string | null; activeRun?: boolean; t: Dict;
}) {
  const router = useRouter();
  // The new-chat page mints an id on every server render; pin the first one so refreshes don't reset the chat.
  const [id] = useState(idProp);
  const [input, setInput] = useState("");
  const [provider, setProvider] = useState(initialProvider && providers.includes(initialProvider) ? initialProvider : providers[0] ?? "");
  const [model, setModel] = useState(initialModel ?? "");
  const [mode, setMode] = useState<Mode>("chat");
  const [agentId, setAgentId] = useState<string>(initialAgentId ?? "");
  const startedNew = useRef(false);
  const bottom = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (initialProvider) return;
    try {
      const saved = JSON.parse(localStorage.getItem(STORE) ?? "null") as { provider: string; model: string } | null;
      if (saved && providers.includes(saved.provider)) { setProvider(saved.provider); setModel(saved.model); }
    } catch {}
  }, [initialProvider, providers]);

  // Durable runs: if the connection drops (or the function times out) the transport resumes from the last chunk.
  const transport = useMemo(() => new WorkflowChatTransport({
    api: "/api/chat",
    maxConsecutiveErrors: 5,
    prepareSendMessagesRequest: ({ id, messages, body }) => ({ body: { id, message: messages[messages.length - 1], ...body } }),
  }), []);

  const { messages, sendMessage, status, stop, error } = useChat({
    id,
    messages: initialMessages,
    transport,
    resume: Boolean(activeRun),
    onFinish: ({ isError, isAbort, isDisconnect }) => {
      // On failure stay on this screen so the error stays visible; the next send reuses the same id.
      if (isError || isDisconnect) { router.refresh(); return; }
      if (isNew && startedNew.current && !isAbort) {
        startedNew.current = false;
        router.replace(`/chat/${id}`, { scroll: false });
      }
      router.refresh();
    },
  });

  useEffect(() => { bottom.current?.scrollIntoView({ behavior: "smooth", block: "end" }); }, [messages]);

  const busy = status === "submitted" || status === "streaming";
  function submit(e?: React.FormEvent) {
    e?.preventDefault();
    const text = input.trim();
    if (!text || busy || !provider || !model) return;
    localStorage.setItem(STORE, JSON.stringify({ provider, model }));
    if (isNew && messages.length === 0) startedNew.current = true;
    sendMessage({ text }, { body: { provider, model, mode, agentId: mode === "chat" && agentId ? agentId : null } });
    setInput("");
  }

  if (providers.length === 0) {
    return (
      <div className="grid flex-1 place-items-center px-6">
        <div className="max-w-sm text-center">
          <KeyRound className="mx-auto size-8 text-gold-400" aria-hidden />
          <p className="mt-4 text-ink-300">{t.noKeys}</p>
          <Link href="/settings/keys" className="mt-6 inline-block rounded-xl bg-gold-500 px-5 py-2.5 font-medium text-ink-950 hover:bg-gold-400">{t.addKey}</Link>
        </div>
      </div>
    );
  }

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="flex flex-wrap items-center justify-center gap-2 border-b border-ink-800 px-14 py-2.5 md:justify-start md:px-6">
        <ModelPicker providers={providers} provider={provider} model={model} onChange={(p, m) => { setProvider(p); setModel(m); }} t={t} />
        <div className="flex rounded-lg border border-ink-700 bg-ink-900 p-0.5 text-sm" role="radiogroup" aria-label="mode">
          {(["chat", "team"] as const).map((m) => (
            <button key={m} type="button" role="radio" aria-checked={mode === m} onClick={() => setMode(m)} title={m === "team" ? t.modeTeamHint : undefined}
              data-testid={`mode-${m}`}
              className={`flex items-center gap-1.5 rounded-md px-2.5 py-1 transition-colors ${mode === m ? "bg-gold-500 text-ink-950" : "text-ink-300 hover:text-ink-100"}`}>
              {m === "chat" ? <MessageSquare className="size-3.5" /> : <Users className="size-3.5" />}
              {m === "chat" ? t.modeChat : t.modeTeam}
            </button>
          ))}
        </div>
        {mode === "chat" && agents.length > 0 && (
          <label className="relative flex items-center">
            <Bot className="pointer-events-none absolute start-2 size-4 text-gold-400" aria-hidden />
            <select aria-label={t.agent} value={agentId} onChange={(e) => setAgentId(e.target.value)} className="appearance-none rounded-lg border border-ink-700 bg-ink-900 py-1.5 ps-8 pe-3 text-sm outline-none focus:border-gold-500">
              <option value="">{t.defaultAgent}</option>
              {agents.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
            </select>
          </label>
        )}
      </div>
      <div className="min-h-0 flex-1 overflow-y-auto">
        <div className="mx-auto max-w-3xl px-4 py-6 sm:px-6">
          {messages.length === 0 && (
            <div className="pt-[18vh] text-center">
              <h2 className="text-3xl font-semibold"><span className="gold-text">{t.emptyTitle}</span></h2>
              <p className="mt-3 text-ink-400">{t.emptySub}</p>
            </div>
          )}
          <div className="space-y-6">
            {messages.map((m) => (
              <div key={m.id} className={`fade-in flex ${m.role === "user" ? "justify-end" : "justify-start"}`} data-role={m.role}>
                <div className={m.role === "user" ? "max-w-[85%] rounded-2xl rounded-se-md bg-ink-800 px-4 py-2.5" : "w-full"}>
                  {m.parts.map((p, i) => {
                    if (p.type === "text") {
                      return m.role === "user"
                        ? <p key={i} className="whitespace-pre-wrap leading-relaxed">{p.text}</p>
                        : <div key={i} dir="auto" className="prose-chat"><Streamdown isAnimating={busy && m.id === messages.at(-1)?.id}>{p.text}</Streamdown></div>;
                    }
                    if (p.type === "reasoning" && p.text) {
                      return (
                        <details key={i} className="mb-2 rounded-xl border border-ink-800 bg-ink-900 px-3 py-2 text-sm text-ink-400">
                          <summary className="flex cursor-pointer items-center gap-2"><Brain className="size-4" aria-hidden /> reasoning</summary>
                          <p className="mt-2 whitespace-pre-wrap">{p.text}</p>
                        </details>
                      );
                    }
                    if (p.type.startsWith("tool-")) return <ToolPart key={i} part={p as never} t={t} />;
                    if (p.type === "data-approval") return <ApprovalCard key={i} data={(p as unknown as { data: never }).data} t={t} />;
                    if (p.type === "data-team") return <TeamCard key={i} team={(p as unknown as { data: never }).data} t={t} />;
                    if (p.type === "data-run-error") {
                      const code = (p as unknown as { data: { error: string } }).data.error;
                      return <p key={i} role="alert" data-testid="chat-error" className="mt-2 rounded-xl border border-red-900/60 bg-red-950/40 px-4 py-3 text-sm text-red-300">{t.errors[code] ?? t.error}</p>;
                    }
                    return null;
                  })}
                </div>
              </div>
            ))}
            {status === "submitted" && <div className="flex gap-1 px-1" aria-label="loading">{[0, 1, 2].map((i) => <span key={i} className="size-2 animate-pulse rounded-full bg-gold-500" style={{ animationDelay: `${i * 150}ms` }} />)}</div>}
            {error && <p role="alert" data-testid="chat-error" className="rounded-xl border border-red-900/60 bg-red-950/40 px-4 py-3 text-sm text-red-300">{errorText(error, t)}</p>}
          </div>
          <div ref={bottom} />
        </div>
      </div>
      <form onSubmit={submit} className="mx-auto w-full max-w-3xl px-4 pb-[max(1rem,env(safe-area-inset-bottom))] sm:px-6">
        <div className="flex items-end gap-2 rounded-2xl border border-ink-700 bg-ink-900 p-2 transition-colors focus-within:border-gold-600">
          <textarea
            value={input}
            onChange={(e) => setInput(e.target.value)}
            onKeyDown={(e) => { if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing) submit(e); }}
            placeholder={t.placeholder}
            rows={1}
            dir="auto"
            className="max-h-48 min-h-11 flex-1 resize-none bg-transparent px-3 py-2.5 text-base outline-none placeholder:text-ink-400 [field-sizing:content]"
          />
          {busy ? (
            <button type="button" onClick={() => stop()} aria-label={t.stop} className="grid size-10 place-items-center rounded-xl bg-ink-700 hover:bg-ink-600"><Square className="size-4" /></button>
          ) : (
            <button type="submit" aria-label={t.send} disabled={!input.trim() || !model} className="grid size-10 place-items-center rounded-xl bg-gold-500 text-ink-950 transition-transform hover:bg-gold-400 active:scale-95 disabled:opacity-40"><ArrowUp className="size-5" /></button>
          )}
        </div>
      </form>
    </div>
  );
}
