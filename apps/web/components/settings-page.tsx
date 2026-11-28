export function SettingsPage({ title, intro, children }: { title: string; intro: string; children: React.ReactNode }) {
  return (
    <div className="min-h-0 flex-1 overflow-y-auto">
      <div className="mx-auto max-w-2xl px-6 py-10">
        <h1 className="text-2xl font-semibold">{title}</h1>
        <p className="mt-2 text-sm leading-relaxed text-ink-400">{intro}</p>
        <div className="mt-8">{children}</div>
      </div>
    </div>
  );
}
export const inputCls = "w-full rounded-xl border border-ink-700 bg-ink-950 px-4 py-2.5 outline-none focus:border-gold-500";
export const btnCls = "rounded-xl bg-gold-500 px-5 py-2.5 font-medium text-ink-950 hover:bg-gold-400 disabled:opacity-60";
export const cardCls = "rounded-2xl border border-ink-800 bg-ink-900";
