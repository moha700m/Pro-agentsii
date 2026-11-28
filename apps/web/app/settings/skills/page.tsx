import { asc, eq, skill } from "@agentsii/db";
import { SettingsPage } from "@/components/settings-page";
import { SkillsManager } from "@/components/skills-manager";
import { db } from "@/lib/db";
import { getDict } from "@/lib/locale";
import { requireUser } from "@/lib/session";

export default async function SkillsPage() {
  const user = await requireUser();
  const [{ t }, skills] = await Promise.all([getDict(), db().select({ id: skill.id, name: skill.name, summary: skill.summary }).from(skill).where(eq(skill.userId, user.id)).orderBy(asc(skill.createdAt))]);
  return <SettingsPage title={t.skills} intro={t.skillsIntro}><SkillsManager skills={skills} t={t} /></SettingsPage>;
}
