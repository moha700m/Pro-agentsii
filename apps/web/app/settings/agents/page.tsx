import { agent, asc, eq, mcpServer, skill } from "@agentsii/db";
import { AgentsManager } from "@/components/agents-manager";
import { SettingsPage } from "@/components/settings-page";
import { db } from "@/lib/db";
import { getDict } from "@/lib/locale";
import { requireUser } from "@/lib/session";

export default async function AgentsPage() {
  const user = await requireUser();
  const [{ t }, agents, skills, servers] = await Promise.all([
    getDict(),
    db().select().from(agent).where(eq(agent.userId, user.id)).orderBy(asc(agent.createdAt)),
    db().select({ id: skill.id, name: skill.name }).from(skill).where(eq(skill.userId, user.id)),
    db().select({ id: mcpServer.id, name: mcpServer.name }).from(mcpServer).where(eq(mcpServer.userId, user.id)),
  ]);
  return <SettingsPage title={t.agents} intro={t.agentsIntro}><AgentsManager agents={agents} skills={skills} servers={servers} t={t} /></SettingsPage>;
}
