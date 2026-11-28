"use client";
import { Check, ChevronDown, CircleAlert, Loader2, ShieldQuestion, Users, Wrench, X } from "lucide-react";
import { useState } from "react";
import { Streamdown } from "streamdown";
import type { Dict } from "@/lib/i18n";

type AnyPart = { type: string; [k: string]: unknown };

const short = (v: unknown, n = 400) => {
  const s = typeof v === "string" ? v : JSON.stringify(v, null, 2);
  return s && s.length > n ? `${s.slice(0, n)}…` : s;
};

export function ToolPart({ part, t }: { part: AnyPart; t: Dict }) {
  const name = part.type.replace(/^tool-/, "");
  const state = part.state as string;
  const icon = state === "output-available" ? <Check className="size-3.5 text-emerald-400" />
    : state === "output-error" || state === "output-denied" ? <X className="size-3.5 text-red-400" />
    : <Loader2 className="size-3.5 animate-spin text-gold-400" />;
  return (
    <details className="group my-2 rounded-xl border border-ink-800 bg-ink-900/70 text-sm" data-testid="tool-part" data-tool={name} data-state={state}>
      <summary className="flex cursor-pointer list-none items-center gap-2 px-3 py-2">
        <Wrench className="size-3.5 text-gold-400" aria-hidden />
        <span className="text-ink-300">{t.tool}:</span>
        <code className="font-mono text-xs text-gold-300" dir="ltr">{name}</code>
        <span className="ms-auto">{icon}</span>
        <ChevronDown className="size-3.5 text-ink-500 transition-transform group-open:rotate-180" aria-hidden />
      </summary>
      <div className="space-y-2 border-t border-ink-800 px-3 py-2" dir="ltr">
        {part.input !== undefined && <pre className="overflow-x-auto whitespace-pre-wrap break-all text-xs text-ink-400">{short(part.input)}</pre>}
        {part.output !== undefined && <pre className="overflow-x-auto whitespace-pre-wrap break-all text-xs text-ink-200">{short(part.output, 1200)}</pre>}
        {typeof part.errorText === "string" && <p className="text-xs text-red-400">{part.errorText}</p>}
      </div>
    </details>
  );
}

export function ApprovalCard({ data, t }: { data: { toolCallId: string; toolName: string; input?: unknown; status: string; workflowRunId: string }; t: Dict }) {
  const [busy, setBusy] = useState<null | boolean>(null);
  async function decide(approved: boolean) {
    setBusy(approved);
    await fetch("/api/approvals", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ workflowRunId: data.workflowRunId, toolCallId: data.toolCallId, approved }) }).catch(() => {});
  }
  if (data.status !== "pending") {
    return (
      <p className={`my-2 inline-flex items-center gap-1.5 rounded-lg px-2.5 py-1 text-xs ${data.status === "approved" ? "bg-emerald-950/50 text-emerald-300" : "bg-red-950/40 text-red-300"}`} data-testid="approval-decided">
        {data.status === "approved" ? <Check className="size-3.5" /> : <X className="size-3.5" />}
        {data.status === "approved" ? t.approved : t.denied} · <code dir="ltr">{data.toolName}</code>
      </p>
    );
  }
  return (
    <div className="my-3 rounded-2xl border border-gold-700/60 bg-gold-500/5 p-4" role="alertdialog" data-testid="approval-card">
      <p className="flex items-center gap-2 font-medium text-gold-300"><ShieldQuestion className="size-4" /> {t.approvalTitle}</p>
      <p className="mt-1 text-sm text-ink-300">{t.approvalBody} <code className="text-gold-300" dir="ltr">{data.toolName}</code></p>
      {data.input !== undefined && <pre className="mt-2 max-h-40 overflow-auto rounded-lg bg-ink-950 p-2 text-xs text-ink-300" dir="ltr">{short(data.input, 800)}</pre>}
      <div className="mt-3 flex gap-2">
        <button onClick={() => decide(true)} disabled={busy !== null} className="rounded-xl bg-gold-500 px-4 py-2 text-sm font-medium text-ink-950 hover:bg-gold-400 disabled:opacity-60">{busy === true ? <Loader2 className="size-4 animate-spin" /> : t.approve}</button>
        <button onClick={() => decide(false)} disabled={busy !== null} className="rounded-xl border border-ink-600 px-4 py-2 text-sm hover:bg-ink-800 disabled:opacity-60">{busy === false ? <Loader2 className="size-4 animate-spin" /> : t.deny}</button>
      </div>
    </div>
  );
}

interface Team {
  summary: string; status: string; fallback?: boolean;
  agents: Array<{ name: string; role: string; tools: string[] }>;
  steps: Array<{ id: string; agent: string; task: string; after: string[] }>;
  results: Record<string, { status: string; output?: string }>;
}

export function TeamCard({ team, t }: { team: Team; t: Dict }) {
  const title = team.status === "planning" ? t.teamPlanning : team.status === "merging" ? t.teamMerging : team.status === "done" ? t.teamDone : t.teamRunning;
  const doneCount = Object.values(team.results).filter((r) => r.status === "done").length;
  return (
    <div className="mb-4 overflow-hidden rounded-2xl border border-ink-700 bg-ink-900" data-testid="team-card" data-status={team.status}>
      <div className="flex items-center gap-2 border-b border-ink-800 bg-gradient-to-l from-gold-500/10 to-transparent px-4 py-3">
        <Users className="size-4 text-gold-400" aria-hidden />
        <p className="font-medium">{title}</p>
        {team.status !== "done" && <Loader2 className="size-4 animate-spin text-gold-400" />}
        {team.steps.length > 0 && <span className="ms-auto text-xs text-ink-400">{doneCount}/{team.steps.length}</span>}
      </div>
      {team.summary && <p className="px-4 pt-3 text-sm text-ink-300">{team.summary}</p>}
      {team.agents.length > 0 && (
        <div className="flex flex-wrap gap-2 px-4 pt-3">
          {team.agents.map((a) => (
            <span key={a.name} className="rounded-full border border-gold-700/50 bg-gold-500/10 px-3 py-1 text-xs text-gold-200" title={a.role}>
              {a.name}{a.tools.length ? ` · ${a.tools.join(", ")}` : ""}
            </span>
          ))}
        </div>
      )}
      <ol className="space-y-2 p-4">
        {team.steps.map((s) => {
          const r = team.results[s.id] ?? { status: "pending" };
          return (
            <li key={s.id}>
              <details className="group rounded-xl border border-ink-800 bg-ink-950/60">
                <summary className="flex cursor-pointer list-none items-start gap-2 px-3 py-2 text-sm">
                  <span className="mt-0.5">
                    {r.status === "done" ? <Check className="size-4 text-emerald-400" /> : r.status === "failed" ? <CircleAlert className="size-4 text-red-400" /> : r.status === "running" ? <Loader2 className="size-4 animate-spin text-gold-400" /> : <span className="block size-4 rounded-full border border-ink-600" />}
                  </span>
                  <span className="min-w-0 flex-1"><b className="text-gold-300">{s.agent}</b> <span className="text-ink-300">— {s.task}</span></span>
                  {r.output && <ChevronDown className="mt-0.5 size-4 shrink-0 text-ink-500 transition-transform group-open:rotate-180" />}
                </summary>
                {r.output && r.status === "done" && <div dir="auto" className="prose-chat border-t border-ink-800 px-3 py-2 text-sm"><Streamdown>{r.output}</Streamdown></div>}
                {r.output && r.status === "failed" && <p className="border-t border-ink-800 px-3 py-2 text-xs text-red-400">{t.errors[r.output] ?? t.error}</p>}
              </details>
            </li>
          );
        })}
      </ol>
    </div>
  );
}
