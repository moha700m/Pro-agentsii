"use client";
import { PROVIDERS } from "@agentsii/core/providers";
import { ChevronDown } from "lucide-react";
import { useEffect, useState } from "react";
import type { Dict } from "@/lib/i18n";

export function ModelPicker({ providers, provider, model, onChange, t }: {
  providers: string[]; provider: string; model: string; onChange: (p: string, m: string) => void; t: Dict;
}) {
  const [models, setModels] = useState<string[]>([]);
  useEffect(() => {
    if (!provider) return;
    let cancelled = false;
    fetch(`/api/models?provider=${encodeURIComponent(provider)}`)
      .then((r) => r.json())
      .then((j: { models?: string[] }) => { if (!cancelled) setModels(j.models ?? []); })
      .catch(() => {});
    return () => { cancelled = true; };
  }, [provider]);

  const select = "appearance-none rounded-lg border border-ink-700 bg-ink-900 py-1.5 ps-3 pe-8 text-sm outline-none focus:border-gold-500";
  return (
    <div className="flex flex-wrap items-center gap-2" dir="ltr">
      <label className="relative">
        <span className="sr-only">{t.provider}</span>
        <select aria-label={t.provider} value={provider} onChange={(e) => onChange(e.target.value, "")} className={select}>
          {providers.map((p) => <option key={p} value={p}>{PROVIDERS.find((x) => x.id === p)?.name ?? p}</option>)}
        </select>
        <ChevronDown className="pointer-events-none absolute end-2 top-2 size-4 text-ink-400" aria-hidden />
      </label>
      <input
        aria-label={t.model}
        list="agentsii-models"
        value={model}
        onChange={(e) => onChange(provider, e.target.value.trim())}
        placeholder={t.model}
        className="w-56 rounded-lg border border-ink-700 bg-ink-900 px-3 py-1.5 text-sm outline-none focus:border-gold-500"
      />
      <datalist id="agentsii-models">{models.slice(0, 300).map((m) => <option key={m} value={m} />)}</datalist>
    </div>
  );
}
