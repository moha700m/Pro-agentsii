"use client";
import { Sparkles, Trash2 } from "lucide-react";
import { useRouter } from "next/navigation";
import { useState } from "react";
import type { Dict } from "@/lib/i18n";
import { btnCls, cardCls, inputCls } from "./settings-page";

export function SkillsManager({ skills, t }: { skills: Array<{ id: string; name: string; summary: string }>; t: Dict }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget; const fd = new FormData(form);
    setBusy(true);
    await fetch("/api/skills", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ name: fd.get("name"), summary: fd.get("summary") ?? "", instructions: fd.get("instructions") }) });
    setBusy(false); form.reset(); router.refresh();
  }
  async function remove(id: string) { await fetch(`/api/skills/${id}`, { method: "DELETE" }); router.refresh(); }
  return (
    <div className="space-y-8">
      <ul className={`divide-y divide-ink-800 overflow-hidden ${cardCls}`}>
        {skills.length === 0 && <li className="px-5 py-4 text-sm text-ink-400">{t.noItems}</li>}
        {skills.map((s) => (
          <li key={s.id} className="flex items-center gap-3 px-5 py-3.5">
            <Sparkles className="size-4 shrink-0 text-gold-400" aria-hidden />
            <div className="min-w-0 flex-1"><p className="font-medium">{s.name}</p><p className="truncate text-xs text-ink-400">{s.summary}</p></div>
            <button onClick={() => remove(s.id)} aria-label={t.delete} className="rounded-lg p-2 text-ink-400 hover:bg-ink-800 hover:text-red-400"><Trash2 className="size-4" /></button>
          </li>
        ))}
      </ul>
      <form onSubmit={submit} className={`space-y-3 p-5 ${cardCls}`}>
        <h2 className="font-medium">{t.newSkill}</h2>
        <input name="name" required placeholder={t.name} className={inputCls} />
        <input name="summary" placeholder={t.summary} className={inputCls} />
        <textarea name="instructions" required rows={6} placeholder={t.instructions} dir="auto" className={inputCls} />
        <div className="flex justify-end"><button disabled={busy} className={btnCls}>{t.save}</button></div>
      </form>
    </div>
  );
}
