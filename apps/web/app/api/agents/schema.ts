import { and, eq, inArray, mcpServer, skill } from "@agentsii/db";
import { isProviderId, isValidModelId } from "@agentsii/core";
import { z } from "zod";
import { db } from "@/lib/db";
import { isBuiltinTool } from "@/lib/tool-catalog";

export const AgentBody = z.object({
  name: z.string().trim().min(1).max(60),
  description: z.string().max(300).nullish(),
  instructions: z.string().max(8000).default(""),
  provider: z.string().max(40).nullish(),
  model: z.string().max(200).nullish(),
  tools: z.array(z.string().max(40)).max(20).default([]),
  skills: z.array(z.string().uuid()).max(20).default([]),
  mcpServers: z.array(z.string().uuid()).max(20).default([]),
  approval: z.enum(["ask", "auto"]).default("ask"),
  icon: z.string().max(40).nullish(),
});

/** Drops anything the user doesn't own or that doesn't exist. */
export async function sanitizeAgent(userId: string, b: z.infer<typeof AgentBody>) {
  const skills = b.skills.length ? (await db().select({ id: skill.id }).from(skill).where(and(eq(skill.userId, userId), inArray(skill.id, b.skills)))).map((r) => r.id) : [];
  const servers = b.mcpServers.length ? (await db().select({ id: mcpServer.id }).from(mcpServer).where(and(eq(mcpServer.userId, userId), inArray(mcpServer.id, b.mcpServers)))).map((r) => r.id) : [];
  const provider = b.provider && isProviderId(b.provider) ? b.provider : null;
  return {
    name: b.name,
    description: b.description ?? null,
    instructions: b.instructions,
    provider,
    model: provider && b.model && isValidModelId(b.model) ? b.model : null,
    tools: [...new Set(b.tools.filter(isBuiltinTool))].map((id) => ({ id })),
    skills,
    mcpServers: servers,
    approval: b.approval,
    icon: b.icon ?? null,
  };
}
