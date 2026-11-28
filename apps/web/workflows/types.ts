import type { ModelMessage } from "ai";
import type { McpToolDef } from "@/lib/mcp";
import type { ModelSpec } from "@/lib/model-factory";

export interface RunInput {
  runId: string;
  userId: string;
  conversationId: string;
  messageId: string;
  mode: "chat" | "team";
  agentId: string | null;
  provider: string;
  model: string;
  messages: ModelMessage[];
  /** Latest user text (used by the team planner). */
  goal: string;
}

export interface RunContext {
  spec: ModelSpec;
  instructions: string;
  toolIds: string[];
  approval: "ask" | "auto";
  mcp: Array<{ serverId: string; serverName: string; tools: McpToolDef[] }>;
}
