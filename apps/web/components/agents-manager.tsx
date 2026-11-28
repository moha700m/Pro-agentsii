"use client";
import { Bot, Pencil, Trash2 } from "lucide-react";
import { useRouter } from "next/navigation";
import { useState } from "react";
import type { Dict } from "@/lib/i18n";
import { BUILTIN_TOOLS } from "@/lib/tool-catalog";
import { btnCls, cardCls, inputCls } from "./settings-page";

export interface AgentRow { id: string; name: string; description: string | null; instructions: string; tools: Array<{ id: string }>; skills: string[]; mcpServers: string[]; approval: string }
interface Opt { id: string; name: string }

const empty = { name: "", description: "", instructions: "", tools: ["calculator", "current_time"], skills: [] as string[], mcpServers: [] as string[], approval: "ask" };

export function AgentsManager({ agents, skills, servers, t }: { agents: AgentRow[]; skills: Opt[]; servers: Opt[]; t: Dict }) {
  const router = useRouter();
  const [editing, setEditing] = useState<string | null>(null);
  const [form, setForm] = useState(empty);
  const [busy, setBusy] = useState(false);
  const toggle = (k: "tools" | "skills" | "mcpServers", v: string) => setForm((f) => ({ ...f, [k]: f[k].includes(v) ? f[k].filter((x) => x !== v) : [...f[k], v] }));

  function edit(a: AgentRow) {
    setEditing(a.id);
    setForm({ name: a.name, description: a.description ?? "", instructions: a.instructions, tools: a.tools.map((x) => x.id), skills: a.skills, mcpServers: a.mcpServers, approval: a.approval });
  }
  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    await fetch(editing ? `/api/agents/${editing}` : "/api/agents", { method: editing ? "PUT" : "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(form) });
    setBusy(false); setEditing(null); setForm(empty); router.refresh();
  }
  async function remove(id: string) { await fetch(`/api/agents/${id}`, { method: "DELETE" }); router.refresh(); }

  const chip = (on: boolean) => `rounded-full border px-3 py-1 text-xs transition-colors ${on ? "border-gold-500 bg-gold-500/15 text-gold-200" : "border-ink-700 text-ink-400 hover:border-ink-500"}`;
  return (
    <div className="space-y-8">
      <ul className={`divide-y divide-ink-800 overflow-hidden ${cardCls}`}>
        {agents.length === 0 && <li className="px-5 py-4 text-sm text-ink-400">{t.noItems}</li>}
        {agents.map((a) => (
          <li key={a.id} className="flex items-center gap-3 px-5 py-3.5" data-testid="agent-row">
            <Bot className="size-4 shrink-0 text-gold-400" aria-hidden />
            <div className="min-w-0 flex-1">
              <p className="font-medium">{a.name}</p>
              <p className="truncate text-xs text-ink-400" dir="auto">{a.tools.map((x) => x.id).join(" · ") || "—"}{a.skills.length ? ` · ${a.skills.length} ${t.skills}` : ""}</p>
            </div>
            <button onClick={() => edit(a)} aria-label="edit" className="rounded-lg p-2 text-ink-400 hover:bg-ink-800 hover:text-gold-300"><Pencil className="size-4" /></button>
            <button onClick={() => remove(a.id)} aria-label={t.delete} className="rounded-lg p-2 text-ink-400 hover:bg-ink-800 hover:text-red-400"><Trash2 className="size-4" /></button>
          </li>
        ))}
      </ul>
      <form onSubmit={submit} className={`space-y-3 p-5 ${cardCls}`}>
        <h2 className="font-medium">{editing ? form.name : t.newAgent}</h2>
        <input required value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} placeholder={t.name} className={inputCls} />
        <input value={form.description} onChange={(e) => setForm({ ...form, description: e.target.value })} placeholder={t.description} className={inputCls} />
        <textarea value={form.instructions} onChange={(e) => setForm({ ...form, instructions: e.target.value })} placeholder={t.instructions} rows={5} dir="auto" className={inputCls} />
        <fieldset><legend className="mb-2 text-sm text-ink-400">{t.tools}</legend>
          <div className="flex flex-wrap gap-2">{BUILTIN_TOOLS.map((x) => <button type="button" key={x.id} onClick={() => toggle("tools", x.id)} className={chip(form.tools.includes(x.id))} title={x.description} dir="ltr">{x.id}</button>)}</div>
        </fieldset>
        {skills.length > 0 && <fieldset><legend className="mb-2 text-sm text-ink-400">{t.skills}</legend>
          <div className="flex flex-wrap gap-2">{skills.map((x) => <button type="button" key={x.id} onClick={() => toggle("skills", x.id)} className={chip(form.skills.includes(x.id))}>{x.name}</button>)}</div>
        </fieldset>}
        {servers.length > 0 && <fieldset><legend className="mb-2 text-sm text-ink-400">{t.mcp}</legend>
          <div className="flex flex-wrap gap-2">{servers.map((x) => <button type="button" key={x.id} onClick={() => toggle("mcpServers", x.id)} className={chip(form.mcpServers.includes(x.id))}>{x.name}</button>)}</div>
        </fieldset>}
        <label className="block text-sm text-ink-400">{t.approvalPolicy}
          <select value={form.approval} onChange={(e) => setForm({ ...form, approval: e.target.value })} className={`mt-1 ${inputCls}`}>
            <option value="ask">{t.approvalAsk}</option><option value="auto">{t.approvalAuto}</option>
          </select>
        </label>
        <div className="flex justify-end gap-2">
          {editing && <button type="button" onClick={() => { setEditing(null); setForm(empty); }} className="rounded-xl border border-ink-700 px-4 py-2.5 text-sm">✕</button>}
          <button disabled={busy} className={btnCls}>{t.save}</button>
        </div>
      </form>
    </div>
  );
}
