import { KeyRound, Sparkles, Workflow, ShieldCheck } from "lucide-react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { LangToggle } from "@/components/lang-toggle";
import { Logo } from "@/components/logo";
import { getDict } from "@/lib/locale";
import { getSession } from "@/lib/session";

export default async function Home() {
  if (await getSession()) redirect("/chat");
  const { t, locale } = await getDict();
  const features = locale === "ar"
    ? [
        { icon: KeyRound, title: "مفاتيحك أنت", body: "OpenAI وAnthropic وGemini وOpenRouter وأي مزوّد متوافق. تنحفظ مشفّرة." },
        { icon: Sparkles, title: "بث مباشر", body: "ردود تتكتب قدامك من السيرفر، وتنحفظ حتى لو قفلت الصفحة." },
        { icon: Workflow, title: "وكلاء وأدوات", body: "الأساس جاهز للوكلاء والأدوات والمهارات وMCP في المراحل الجاية." },
        { icon: ShieldCheck, title: "خاص وآمن", body: "حسابات، جلسات، سجل تدقيق، وحماية من SSRF للروابط المخصصة." },
      ]
    : [
        { icon: KeyRound, title: "Your own keys", body: "OpenAI, Anthropic, Gemini, OpenRouter and any compatible vendor — encrypted at rest." },
        { icon: Sparkles, title: "Live streaming", body: "Server-streamed replies that are saved even if you close the tab." },
        { icon: Workflow, title: "Agents & tools", body: "Built to grow into agents, tools, skills and MCP in the next phases." },
        { icon: ShieldCheck, title: "Private & secure", body: "Accounts, sessions, an audit log and SSRF protection for custom endpoints." },
      ];
  return (
    <main className="relative min-h-dvh overflow-hidden">
      <div className="pointer-events-none absolute inset-x-0 top-[-20%] mx-auto h-[520px] max-w-3xl rounded-full bg-gold-500/10 blur-3xl" />
      <header className="relative mx-auto flex max-w-6xl items-center justify-between px-6 py-5">
        <Logo className="text-lg" />
        <div className="flex items-center gap-2">
          <LangToggle locale={locale} label={t.language} />
          <Link href="/sign-in" className="rounded-lg px-4 py-2 text-sm text-ink-300 hover:text-white">{t.signIn}</Link>
        </div>
      </header>
      <section className="relative mx-auto max-w-3xl px-6 pb-16 pt-20 text-center sm:pt-28">
        <h1 className="text-balance text-4xl font-semibold leading-tight sm:text-6xl">
          <span className="gold-text">{t.tagline}</span>
        </h1>
        <p className="mx-auto mt-6 max-w-xl text-pretty text-lg text-ink-300">{t.heroSub}</p>
        <div className="mt-10 flex justify-center gap-3">
          <Link href="/sign-up" className="rounded-xl bg-gold-500 px-6 py-3 font-medium text-ink-950 transition-transform hover:bg-gold-400 active:scale-[0.97]">{t.signUp}</Link>
          <Link href="/sign-in" className="rounded-xl border border-ink-700 px-6 py-3 font-medium text-white transition-colors hover:bg-ink-800">{t.signIn}</Link>
        </div>
      </section>
      <section className="relative mx-auto grid max-w-5xl gap-4 px-6 pb-24 sm:grid-cols-2 lg:grid-cols-4">
        {features.map((f) => (
          <div key={f.title} className="rounded-2xl border border-ink-800 bg-ink-900/70 p-5">
            <f.icon className="size-5 text-gold-400" aria-hidden />
            <h3 className="mt-3 font-medium">{f.title}</h3>
            <p className="mt-1 text-sm leading-relaxed text-ink-400">{f.body}</p>
          </div>
        ))}
      </section>
    </main>
  );
}
