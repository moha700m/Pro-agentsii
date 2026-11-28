"use client";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { authClient } from "@/lib/auth-client";
import type { Dict } from "@/lib/i18n";

export function AuthForm({ mode, t }: { mode: "sign-in" | "sign-up"; t: Dict }) {
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function onSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    const fd = new FormData(e.currentTarget);
    const email = String(fd.get("email"));
    const password = String(fd.get("password"));
    const res = mode === "sign-up"
      ? await authClient.signUp.email({ email, password, name: String(fd.get("name") || email.split("@")[0]) })
      : await authClient.signIn.email({ email, password });
    setBusy(false);
    if (res.error) return setError(res.error.message ?? t.error);
    router.push("/chat");
    router.refresh();
  }

  const input = "w-full rounded-xl border border-ink-700 bg-ink-900 px-4 py-3 outline-none transition-colors placeholder:text-ink-400 focus:border-gold-500";
  return (
    <form onSubmit={onSubmit} className="space-y-3">
      {mode === "sign-up" && <input name="name" placeholder={t.name} autoComplete="name" className={input} />}
      <input name="email" type="email" required placeholder={t.email} autoComplete="email" dir="ltr" className={input} />
      <input name="password" type="password" required minLength={10} placeholder={t.password} autoComplete={mode === "sign-up" ? "new-password" : "current-password"} dir="ltr" className={input} />
      {error && <p role="alert" className="text-sm text-red-400">{error}</p>}
      <button disabled={busy} className="w-full rounded-xl bg-gold-500 py-3 font-medium text-ink-950 transition-transform hover:bg-gold-400 active:scale-[0.98] disabled:opacity-60">
        {mode === "sign-up" ? t.signUp : t.signIn}
      </button>
      <p className="pt-2 text-center text-sm text-ink-400">
        {mode === "sign-up" ? t.haveAccount : t.noAccount}{" "}
        <Link href={mode === "sign-up" ? "/sign-in" : "/sign-up"} className="text-gold-400 hover:underline">
          {mode === "sign-up" ? t.signIn : t.signUp}
        </Link>
      </p>
    </form>
  );
}
