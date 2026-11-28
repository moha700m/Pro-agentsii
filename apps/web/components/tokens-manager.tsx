"use client";
import { Copy, Smartphone, Trash2 } from "lucide-react";
import { useRouter } from "next/navigation";
import { useState } from "react";
import type { Dict } from "@/lib/i18n";
import { btnCls, cardCls, inputCls } from "./settings-page";

interface Tok { id: string; name: string; prefix: string; lastUsedAt: string | null; expiresAt: string | null }

export function TokensManager({ tokens, t }: { tokens: Tok[]; t: Dict }) {
  const router = useRouter();
  const [fresh, setFresh] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);
  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget; const fd = new FormData(form);
    const days = Number(fd.get("days")) || null;
    const res = await fetch("/api/tokens", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ name: fd.get("name"), days }) });
    if (res.ok) { setFresh(((await res.json()) as { token: { token: string } }).token.token); setCopied(false); form.reset(); router.refresh(); }
  }
  async function revoke(id: string) { await fetch(`/api/tokens/${id}`, { method: "DELETE" }); router.refresh(); }
  return (
    <div className="space-y-8">
      {fresh && (
        <div className="rounded-2xl border border-gold-700/60 bg-gold-500/5 p-4" data-testid="fresh-token">
          <p className="text-sm text-gold-200">{t.tokenShown}</p>
          <div className="mt-2 flex items-center gap-2">
            <code className="min-w-0 flex-1 truncate rounded-lg bg-ink-950 px-3 py-2 text-xs" dir="ltr">{fresh}</code>
            <button onClick={() => { navigator.clipboard.writeText(fresh); setCopied(true); }} className="flex items-center gap-1 rounded-lg border border-ink-600 px-3 py-2 text-xs"><Copy className="size-3.5" />{copied ? t.copied : t.copy}</button>
          </div>
        </div>
      )}
      <ul className={`divide-y divide-ink-800 overflow-hidden ${cardCls}`}>
        {tokens.length === 0 && <li className="px-5 py-4 text-sm text-ink-400">{t.noItems}</li>}
        {tokens.map((k) => (
          <li key={k.id} className="flex items-center gap-3 px-5 py-3.5">
            <Smartphone className="size-4 shrink-0 text-gold-400" aria-hidden />
            <div className="min-w-0 flex-1">
              <p className="font-medium">{k.name}</p>
              <p className="truncate text-xs text-ink-400" dir="ltr">{k.prefix}… · {t.lastUsed}: {k.lastUsedAt ? new Date(k.lastUsedAt).toLocaleString() : t.never}{k.expiresAt ? ` · ${t.expires}: ${new Date(k.expiresAt).toLocaleDateString()}` : ""}</p>
            </div>
            <button onClick={() => revoke(k.id)} aria-label={t.revoke} className="rounded-lg p-2 text-ink-400 hover:bg-ink-800 hover:text-red-400"><Trash2 className="size-4" /></button>
          </li>
        ))}
      </ul>
      <form onSubmit={submit} className={`space-y-3 p-5 ${cardCls}`}>
        <h2 className="font-medium">{t.newToken}</h2>
        <div className="grid gap-3 sm:grid-cols-[1fr_8rem]">
          <input name="name" required placeholder="iPhone" className={inputCls} />
          <select name="days" defaultValue="90" aria-label={t.expires} className={inputCls}>
            <option value="30">30d</option><option value="90">90d</option><option value="365">365d</option><option value="">∞</option>
          </select>
        </div>
        <div className="flex justify-end"><button className={btnCls}>{t.save}</button></div>
      </form>
    </div>
  );
}
