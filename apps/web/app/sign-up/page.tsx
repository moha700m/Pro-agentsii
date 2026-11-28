import Link from "next/link";
import { redirect } from "next/navigation";
import { AuthForm } from "@/components/auth-form";
import { Logo } from "@/components/logo";
import { getDict } from "@/lib/locale";
import { getSession } from "@/lib/session";

export default async function Page() {
  if (await getSession()) redirect("/chat");
  const { t } = await getDict();
  return (
    <main className="grid min-h-dvh place-items-center px-6">
      <div className="w-full max-w-sm">
        <Link href="/" className="mb-8 flex justify-center"><Logo className="text-xl" /></Link>
        <h1 className="mb-6 text-center text-2xl font-semibold">{t.signUp}</h1>
        <AuthForm mode="sign-up" t={t} />
      </div>
    </main>
  );
}
