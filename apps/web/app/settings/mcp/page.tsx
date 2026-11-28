import { asc, eq, mcpServer } from "@agentsii/db";
import { McpManager } from "@/components/mcp-manager";
import { SettingsPage } from "@/components/settings-page";
import { db } from "@/lib/db";
import { getDict } from "@/lib/locale";
import { requireUser } from "@/lib/session";

export default async function McpPage({ searchParams }: { searchParams: Promise<{ oauth?: string }> }) {
  const user = await requireUser();
  const [{ t }, servers, sp] = await Promise.all([
    getDict(),
    db().select({ id: mcpServer.id, name: mcpServer.name, url: mcpServer.url, authType: mcpServer.authType, status: mcpServer.status, tools: mcpServer.tools, lastError: mcpServer.lastError })
      .from(mcpServer).where(eq(mcpServer.userId, user.id)).orderBy(asc(mcpServer.createdAt)),
    searchParams,
  ]);
  const notice = sp.oauth === "ok" ? `OAuth ✓ ${t.connected}` : sp.oauth ? `OAuth: ${sp.oauth}` : undefined;
  return <SettingsPage title={t.mcp} intro={t.mcpIntro}><McpManager servers={servers} notice={notice} t={t} /></SettingsPage>;
}
