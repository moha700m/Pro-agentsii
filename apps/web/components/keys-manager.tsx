"use client";
import { PROVIDERS } from "@agentsii/core/providers";
import { ExternalLink, KeyRound, Trash2 } from "lucide-react";
import { useRouter } from "next/navigation";
import { useState } from "react";
import type { Dict } from "@/lib/i18n";

interface Key { id: string; provider: string; label: string; baseUrl: string | null; last4: string; lastUsedAt: string | null }

export function KeysManager({ keys, t }: { keys: Key[]; t: Dict }) {
  const router = useRouter();
  const [provider, setProvider] = useState(PROVIDERS[0]!.id);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const info = PROVIDERS.find((p) => p.id === provider)!;

  async function onSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const fd = new FormData(form);
    setBusy(true);
    const res = await fetch("/api/keys", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ provider, apiKey: fd.get("apiKey"), label: fd.get("label") || undefined, baseUrl: fd.get("baseUrl") || undefined }),
    });
    setBusy(false);
    if (res.ok) { form.reset(); setMsg({ ok: true, text: t.saved }); router.refresh(); }
    else setMsg({ ok: false, text: ((await res.json().catch(() => ({}))) as { error?: string }).error ?? t.error });
  }

  async function remove(id: string) {
    await fetch(`/api/keys/${id}`, { method: "DELETE" });
    router.refresh();
  }

  const input = "w-full rounded-xl border border-ink-700 bg-ink-950 px-4 py-2.5 outline-none focus:border-gold-500";
  return (
    <div className="space-y-8">
      <ul className="divide-y divide-ink-800 overflow-hidden rounded-2xl border border-ink-800 bg-ink-900">
        {keys.length === 0 && <li className="px-5 py-4 text-sm text-ink-400">{t.noKeys}</li>}
        {keys.map((k) => (
          <li key={k.id} className="flex items-center gap-3 px-5 py-3.5" data-testid="key-row">
            <KeyRound className="size-4 shrink-0 text-gold-400" aria-hidden />
            <div className="min-w-0 flex-1">
              <p className="font-medium">{PROVIDERS.find((p) => p.id === k.provider)?.name ?? k.provider} <span className="text-ink-400">· {k.label}</span></p>
              <p className="truncate text-xs text-ink-400" dir="ltr">••••{k.last4}{k.baseUrl ? ` · ${k.baseUrl}` : ""}</p>
            </div>
            <span className="hidden text-xs text-ink-400 sm:block">{t.lastUsed}: {k.lastUsedAt ? new Date(k.lastUsedAt).toLocaleString() : t.never}</span>
            <button onClick={() => remove(k.id)} aria-label={t.delete} className="rounded-lg p-2 text-ink-400 hover:bg-ink-800 hover:text-red-400"><Trash2 className="size-4" /></button>
          </li>
        ))}
      </ul>

      <form onSubmit={onSubmit} className="space-y-3 rounded-2xl border border-ink-800 bg-ink-900 p-5">
        <h2 className="font-medium">{t.addKey}</h2>
        <div className="grid gap-3 sm:grid-cols-2">
          <select aria-label={t.provider} value={provider} onChange={(e) => setProvider(e.target.value)} className={input}>
            {PROVIDERS.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
          <input name="label" placeholder={`${t.label} (default)`} className={input} />
        </div>
        {info.needsBaseURL && <input name="baseUrl" required placeholder={`${t.baseUrl} — https://…/v1`} dir="ltr" className={input} />}
        <input name="apiKey" type="password" required autoComplete="off" placeholder={t.apiKey} dir="ltr" className={input} />
        <div className="flex items-center justify-between gap-3">
          {info.keyUrl ? <a href={info.keyUrl} target="_blank" rel="noreferrer" className="inline-flex items-center gap-1 text-sm text-gold-400 hover:underline">{t.getKey} <ExternalLink className="size-3.5" /></a> : <span />}
          <button disabled={busy} className="rounded-xl bg-gold-500 px-5 py-2.5 font-medium text-ink-950 hover:bg-gold-400 disabled:opacity-60">{t.save}</button>
        </div>
        {msg && <p role="status" className={`text-sm ${msg.ok ? "text-emerald-400" : "text-red-400"}`}>{msg.text}</p>}
      </form>
    </div>
  );
}
