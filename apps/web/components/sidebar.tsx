"use client";
import { KeyRound, LogOut, Menu, MessageSquare, Plus, Trash2, X } from "lucide-react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useState } from "react";
import { authClient } from "@/lib/auth-client";
import type { Dict, Locale } from "@/lib/i18n";
import { LangToggle } from "./lang-toggle";
import { Logo } from "./logo";

export interface ConvoItem { id: string; title: string }

export function Sidebar({ conversations, t, locale, email }: { conversations: ConvoItem[]; t: Dict; locale: Locale; email: string }) {
  const pathname = usePathname();
  const router = useRouter();
  const [open, setOpen] = useState(false);

  async function remove(id: string) {
    await fetch(`/api/conversations/${id}`, { method: "DELETE" });
    if (pathname === `/chat/${id}`) router.push("/chat");
    router.refresh();
  }

  const nav = (
    <div className="flex h-full flex-col">
      <div className="flex items-center justify-between px-4 py-4">
        <Link href="/chat" onClick={() => setOpen(false)}><Logo /></Link>
        <button className="rounded-lg p-2 text-ink-400 hover:bg-ink-800 md:hidden" onClick={() => setOpen(false)} aria-label="close"><X className="size-5" /></button>
      </div>
      <div className="px-3">
        <Link href="/chat" onClick={() => setOpen(false)} className="flex items-center gap-2 rounded-xl border border-ink-700 px-3 py-2.5 text-sm transition-colors hover:border-gold-600 hover:bg-ink-800">
          <Plus className="size-4 text-gold-400" aria-hidden /> {t.newChat}
        </Link>
      </div>
      <p className="px-5 pb-2 pt-5 text-xs font-medium text-ink-400">{t.chats}</p>
      <nav className="min-h-0 flex-1 space-y-0.5 overflow-y-auto px-2" aria-label={t.chats}>
        {conversations.map((c) => {
          const active = pathname === `/chat/${c.id}`;
          return (
            <div key={c.id} className={`group flex items-center rounded-lg ${active ? "bg-ink-800" : "hover:bg-ink-850"}`}>
              <Link href={`/chat/${c.id}`} onClick={() => setOpen(false)} className="flex min-w-0 flex-1 items-center gap-2 px-3 py-2 text-sm">
                <MessageSquare className="size-4 shrink-0 text-ink-400" aria-hidden />
                <span className="truncate">{c.title || "…"}</span>
              </Link>
              <button onClick={() => remove(c.id)} aria-label={t.deleteChat} className="me-1 rounded-md p-1.5 text-ink-400 opacity-0 transition-opacity hover:text-red-400 group-hover:opacity-100 focus:opacity-100">
                <Trash2 className="size-3.5" />
              </button>
            </div>
          );
        })}
      </nav>
      <div className="space-y-1 border-t border-ink-800 p-3">
        <Link href="/settings/keys" onClick={() => setOpen(false)} className={`flex items-center gap-2 rounded-lg px-3 py-2 text-sm hover:bg-ink-800 ${pathname.startsWith("/settings") ? "bg-ink-800" : ""}`}>
          <KeyRound className="size-4 text-gold-400" aria-hidden /> {t.keys}
        </Link>
        <LangToggle locale={locale} label={t.language} />
        <button
          onClick={async () => { await authClient.signOut(); router.push("/"); router.refresh(); }}
          className="flex w-full items-center gap-2 rounded-lg px-3 py-2 text-sm text-ink-300 hover:bg-ink-800 hover:text-white"
        >
          <LogOut className="size-4" aria-hidden /> {t.signOut}
        </button>
        <p className="truncate px-3 pt-1 text-xs text-ink-400" dir="ltr">{email}</p>
      </div>
    </div>
  );

  return (
    <>
      <button onClick={() => setOpen(true)} className="fixed start-3 top-3 z-30 rounded-lg border border-ink-700 bg-ink-900/80 p-2 backdrop-blur md:hidden" aria-label="menu">
        <Menu className="size-5" />
      </button>
      <aside className="hidden w-72 shrink-0 border-e border-ink-800 bg-ink-900 md:block">{nav}</aside>
      {open && (
        <div className="fixed inset-0 z-40 md:hidden">
          <div className="absolute inset-0 bg-black/60" onClick={() => setOpen(false)} />
          <aside className="fade-in absolute inset-y-0 start-0 w-[82%] max-w-xs border-e border-ink-800 bg-ink-900">{nav}</aside>
        </div>
      )}
    </>
  );
}
