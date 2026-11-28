"use client";
import Link from "next/link";
import { usePathname } from "next/navigation";
import type { Dict } from "@/lib/i18n";

export function SettingsTabs({ t }: { t: Dict }) {
  const pathname = usePathname();
  const tabs = [
    ["/settings/keys", t.keys], ["/settings/agents", t.agents], ["/settings/skills", t.skills], ["/settings/mcp", t.mcp], ["/settings/tokens", t.tokens],
  ] as const;
  return (
    <nav className="flex gap-1 overflow-x-auto border-b border-ink-800 px-14 py-2 md:px-6" aria-label={t.settings}>
      {tabs.map(([href, label]) => (
        <Link key={href} href={href} className={`shrink-0 rounded-lg px-3 py-1.5 text-sm transition-colors ${pathname.startsWith(href) ? "bg-gold-500 font-medium text-ink-950" : "text-ink-300 hover:bg-ink-800"}`}>{label}</Link>
      ))}
    </nav>
  );
}
