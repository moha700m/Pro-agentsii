import { assertSafeOutboundUrl, getProvider } from "@agentsii/core";
import { agent, and, eq, inArray, mcpServer, skill } from "@agentsii/db";
import { FatalError } from "workflow";
import { db } from "@/lib/db";
import { env } from "@/lib/env";
import { resolveKey } from "@/lib/keys";
import { listServerTools } from "@/lib/mcp";
import { BASE_INSTRUCTIONS } from "@/lib/prompts";
import { BUILTIN_TOOL_IDS } from "@/lib/tool-catalog";
import type { RunContext, RunInput } from "../types";

/** Loads everything a run needs: decrypted credentials, agent profile, skills and MCP tool definitions. */
export async function loadRunContext(input: RunInput): Promise<RunContext> {
  "use step";
  const creds = await resolveKey(input.userId, input.provider);
  if (!creds) throw new FatalError("no_key");
  const info = getProvider(input.provider);
  if (info?.needsBaseURL && creds.baseUrl) await assertSafeOutboundUrl(creds.baseUrl, { allowPrivate: env.allowPrivateEndpoints });

  let instructions = BASE_INSTRUCTIONS;
  let toolIds = [...BUILTIN_TOOL_IDS];
  let approval: "ask" | "auto" = "ask";
  let serverIds: string[] | null = null;

  if (input.agentId) {
    const [a] = await db().select().from(agent).where(and(eq(agent.id, input.agentId), eq(agent.userId, input.userId))).limit(1);
    if (!a) throw new FatalError("agent_not_found");
    instructions = `${BASE_INSTRUCTIONS}\n\n## Your role: ${a.name}\n${a.instructions}`.trim();
    toolIds = a.tools.map((t) => t.id).filter((id) => BUILTIN_TOOL_IDS.includes(id));
    approval = a.approval === "auto" ? "auto" : "ask";
    serverIds = a.mcpServers;
    if (a.skills.length) {
      const skills = await db().select().from(skill).where(and(eq(skill.userId, input.userId), inArray(skill.id, a.skills), eq(skill.enabled, true)));
      for (const s of skills) instructions += `\n\n## Skill: ${s.name}\n${s.instructions}`;
    }
  }

  const mcp: RunContext["mcp"] = [];
  const servers = await db().select().from(mcpServer).where(and(eq(mcpServer.userId, input.userId), eq(mcpServer.enabled, true), eq(mcpServer.status, "connected")));
  for (const s of servers) {
    if (serverIds && !serverIds.includes(s.id)) continue;
    try {
      mcp.push({ serverId: s.id, serverName: s.name, tools: (await listServerTools(s)).slice(0, 40) });
    } catch (e) {
      console.warn("[run] MCP server unavailable", { server: s.id, error: String((e as Error).message).slice(0, 200) });
    }
  }

  return {
    spec: { provider: input.provider, modelId: input.model, apiKey: creds.apiKey, baseURL: creds.baseUrl },
    instructions,
    toolIds,
    approval,
    mcp,
  };
}
