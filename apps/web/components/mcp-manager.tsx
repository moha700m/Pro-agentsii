"use client";
import { Plug, RefreshCw, Trash2 } from "lucide-react";
import { useRouter } from "next/navigation";
import { useState } from "react";
import type { Dict } from "@/lib/i18n";
import { btnCls, cardCls, inputCls } from "./settings-page";

interface Server { id: string; name: string; url: string; authType: string; status: string; tools: Array<{ name: string }>; lastError: string | null }

export function McpManager({ servers, notice, t }: { servers: Server[]; notice?: string; t: Dict }) {
  const router = useRouter();
  const [authType, setAuthType] = useState("none");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<string | null>(notice ?? null);

  async function handle(res: Response) {
    const j = (await res.json().catch(() => ({}))) as { redirect?: string; error?: string; message?: string };
    if (j.redirect) { window.location.href = j.redirect; return; }
    setMsg(j.error ? `${t.error}: ${j.message ?? j.error}` : null);
    router.refresh();
  }
  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget; const fd = new FormData(form);
    setBusy(true);
    await handle(await fetch("/api/mcp", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ name: fd.get("name"), url: fd.get("url"), authType, bearer: fd.get("bearer") || undefined }) }));
    setBusy(false); form.reset();
  }
  const reconnect = async (id: string) => handle(await fetch(`/api/mcp/${id}`, { method: "POST" }));
  const remove = async (id: string) => { await fetch(`/api/mcp/${id}`, { method: "DELETE" }); router.refresh(); };

  return (
    <div className="space-y-8">
      {msg && <p role="status" className="rounded-xl border border-ink-700 bg-ink-900 px-4 py-2 text-sm text-ink-300">{msg}</p>}
      <ul className={`divide-y divide-ink-800 overflow-hidden ${cardCls}`}>
        {servers.length === 0 && <li className="px-5 py-4 text-sm text-ink-400">{t.noItems}</li>}
        {servers.map((s) => (
          <li key={s.id} className="flex items-center gap-3 px-5 py-3.5" data-testid="mcp-row">
            <Plug className={`size-4 shrink-0 ${s.status === "connected" ? "text-emerald-400" : "text-ink-500"}`} aria-hidden />
            <div className="min-w-0 flex-1">
              <p className="font-medium">{s.name} <span className="text-xs text-ink-400">· {s.status === "connected" ? t.connected : s.status} · {s.authType}</span></p>
              <p className="truncate text-xs text-ink-400" dir="ltr">{s.url}</p>
              {s.tools.length > 0 && <p className="truncate text-xs text-gold-300/80" dir="ltr">{s.tools.map((x) => x.name).join(", ")}</p>}
              {s.lastError && s.status !== "connected" && <p className="truncate text-xs text-red-400" dir="ltr">{s.lastError}</p>}
            </div>
            <button onClick={() => reconnect(s.id)} aria-label={t.reconnect} className="rounded-lg p-2 text-ink-400 hover:bg-ink-800 hover:text-gold-300"><RefreshCw className="size-4" /></button>
            <button onClick={() => remove(s.id)} aria-label={t.delete} className="rounded-lg p-2 text-ink-400 hover:bg-ink-800 hover:text-red-400"><Trash2 className="size-4" /></button>
          </li>
        ))}
      </ul>
      <form onSubmit={submit} className={`space-y-3 p-5 ${cardCls}`}>
        <h2 className="font-medium">{t.addServer}</h2>
        <div className="grid gap-3 sm:grid-cols-2">
          <input name="name" required placeholder={t.name} className={inputCls} />
          <select aria-label={t.auth} value={authType} onChange={(e) => setAuthType(e.target.value)} className={inputCls}>
            <option value="none">{t.authNone}</option><option value="bearer">{t.authBearer}</option><option value="oauth">{t.authOauth}</option>
          </select>
        </div>
        <input name="url" type="url" required placeholder="https://example.com/mcp" dir="ltr" className={inputCls} />
        {authType === "bearer" && <input name="bearer" type="password" required autoComplete="off" placeholder={t.authBearer} dir="ltr" className={inputCls} />}
        <div className="flex justify-end"><button disabled={busy} className={btnCls}>{t.connect}</button></div>
      </form>
    </div>
  );
}
