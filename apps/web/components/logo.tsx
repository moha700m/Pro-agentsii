export function Logo({ className = "" }: { className?: string }) {
  return (
    <span className={`inline-flex items-center gap-2 font-semibold tracking-tight ${className}`} dir="ltr">
      <span className="grid size-7 place-items-center rounded-lg bg-gradient-to-br from-gold-300 to-gold-600 text-[13px] font-bold text-ink-950">a</span>
      <span className="gold-text">agentsii</span>
    </span>
  );
}
