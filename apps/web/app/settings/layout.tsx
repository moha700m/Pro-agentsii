import { SettingsTabs } from "@/components/settings-tabs";
import { Sidebar } from "@/components/sidebar";
import { listConversations } from "@/lib/conversations";
import { getDict } from "@/lib/locale";
import { requireUser } from "@/lib/session";

export default async function SettingsLayout({ children }: { children: React.ReactNode }) {
  const user = await requireUser();
  const [{ t, locale }, conversations] = await Promise.all([getDict(), listConversations(user.id)]);
  return (
    <div className="flex h-dvh">
      <Sidebar conversations={conversations.map((c) => ({ id: c.id, title: c.title }))} t={t} locale={locale} email={user.email} />
      <main className="flex min-w-0 flex-1 flex-col"><SettingsTabs t={t} />{children}</main>
    </div>
  );
}
