/**
 * Durable agent run (Vercel Workflow). Two modes:
 *  - chat: one agent (default assistant or a saved agent) with tools, skills and MCP.
 *  - team: auto-team ported from iOS — orchestrator plans the smallest team, members run in
 *          dependency waves (parallel), then the orchestrator streams one merged answer.
 * Risky tools pause on a hook until the owner approves or denies (survives restarts).
 * Everything is streamed to a durable stream the client can resume after a network drop.
 */
import { WorkflowAgent } from "@ai-sdk/workflow";
import { planWaves, type TeamPlan } from "@agentsii/core/team";
import { jsonSchema, stepCountIs, tool, type ModelMessage, type ToolSet } from "ai";
import { getWorkflowMetadata, getWritable } from "workflow";
import { z } from "zod";
import { ByokModel } from "@/lib/byok-model";
import { BASE_INSTRUCTIONS } from "@/lib/prompts";
import { safeErrorCode } from "@/lib/safe-error";
import { BUILTIN_TOOLS, toolRisk } from "@/lib/tool-catalog";
import { modelMessagesToUIParts } from "@/lib/ui-parts";
import type { RunStreamPart } from "@/lib/ui-stream";
import { approvalHook, approvalToken } from "./hooks";
import { loadRunContext } from "./steps/context";
import { finishRun } from "./steps/persist";
import { makePlan } from "./steps/plan";
import { closeApproval, closeStream, openApproval, writeParts } from "./steps/stream";
import { calculatorStep, currentTimeStep, mcpCallStep, webFetchStep } from "./steps/tools";
import type { RunContext, RunInput } from "./types";

const desc = (id: string) => BUILTIN_TOOLS.find((t) => t.id === id)?.description ?? id;
const mcpToolName = (server: string, name: string) => `mcp_${server}_${name}`.replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 64);

function buildTools(input: RunInput, ctx: RunContext, workflowRunId: string, allowed: string[], withMcp: boolean): ToolSet {
  const gate = <I,>(toolName: string, needsApproval: boolean, run: (args: I) => Promise<unknown>) =>
    async (args: I, opts: { toolCallId: string }) => {
      if (needsApproval) {
        await openApproval({ userId: input.userId, runId: input.runId, workflowRunId, toolCallId: opts.toolCallId, toolName, input: args });
        const hook = approvalHook.create({ token: approvalToken(workflowRunId, opts.toolCallId), metadata: { userId: input.userId } });
        const { approved } = await hook;
        await closeApproval({ workflowRunId, toolCallId: opts.toolCallId, toolName, approved });
        if (!approved) return { denied: true, message: "The user denied this tool call. Do not retry it; continue without it and say so briefly." };
      }
      return run(args);
    };
  const ask = (id: string) => ctx.approval === "ask" && toolRisk(id) === "external";

  const tools: ToolSet = {};
  if (allowed.includes("calculator")) {
    tools.calculator = tool({ description: desc("calculator"), inputSchema: z.object({ expression: z.string().max(500) }), execute: gate("calculator", ask("calculator"), calculatorStep) });
  }
  if (allowed.includes("current_time")) {
    tools.current_time = tool({ description: desc("current_time"), inputSchema: z.object({ timezone: z.string().max(60).optional() }), execute: gate("current_time", ask("current_time"), currentTimeStep) });
  }
  if (allowed.includes("web_fetch")) {
    tools.web_fetch = tool({ description: desc("web_fetch"), inputSchema: z.object({ url: z.string().url().max(2000) }), execute: gate("web_fetch", ask("web_fetch"), webFetchStep) });
  }
  if (withMcp) {
    for (const server of ctx.mcp) {
      for (const def of server.tools) {
        const name = mcpToolName(server.serverName, def.name);
        tools[name] = tool({
          description: `[MCP: ${server.serverName}] ${def.description ?? def.name}`.slice(0, 1000),
          inputSchema: jsonSchema(def.inputSchema as Parameters<typeof jsonSchema>[0]),
          execute: gate(name, ctx.approval === "ask", (args: Record<string, unknown>) => mcpCallStep(input.userId, server.serverId, def.name, args)),
        });
      }
    }
  }
  return tools;
}

function textOf(m: ModelMessage): string {
  if (typeof m.content === "string") return m.content;
  return m.content.map((c) => (c.type === "text" ? c.text : "")).join(" ").trim();
}

function newMessages(all: ModelMessage[], input: ModelMessage[]): ModelMessage[] {
  return all.length > input.length ? all.slice(input.length) : all.filter((m) => m.role !== "user");
}

type TeamState = TeamPlan & { fallback?: boolean; status: "planning" | "running" | "merging" | "done"; results: Record<string, { status: "pending" | "running" | "done" | "failed"; output?: string }> };

export async function chatRun(input: RunInput) {
  "use workflow";
  const { workflowRunId } = getWorkflowMetadata();
  const usage = { inputTokens: 0, outputTokens: 0 };
  const add = (u?: { inputTokens?: number; outputTokens?: number }) => { usage.inputTokens += u?.inputTokens ?? 0; usage.outputTokens += u?.outputTokens ?? 0; };
  let parts: unknown[] = [];
  let failure: string | undefined;

  try {
    const ctx = await loadRunContext(input);
    const model = new ByokModel(ctx.spec);

    if (input.mode === "chat") {
      const agent = new WorkflowAgent({ model, instructions: ctx.instructions, tools: buildTools(input, ctx, workflowRunId, ctx.toolIds, true), stopWhen: stepCountIs(8) });
      const result = await agent.stream({ messages: input.messages, writable: getWritable<RunStreamPart>() as never, sendFinish: false, preventClose: true });
      add(result.totalUsage);
      if ("error" in result && result.error !== undefined) failure = safeErrorCode(result.error);
      parts = modelMessagesToUIParts(newMessages(result.messages, input.messages));
    } else {
      // 1) Plan
      const recent = input.messages.slice(-7, -1).map((m) => `${m.role}: ${textOf(m).slice(0, 600)}`).join("\n");
      const mcpForPlanner = ctx.mcp.flatMap((s) => s.tools.slice(0, 10).map((t) => ({ id: mcpToolName(s.serverName, t.name), description: `[MCP ${s.serverName}] ${t.description ?? ""}`.slice(0, 200) })));
      const team: TeamState = { summary: "", agents: [], steps: [], status: "planning", results: {} };
      await writeParts([{ type: "data-team", id: "team", data: team }]);
      const plan = await makePlan(ctx.spec, input.goal, recent, mcpForPlanner);
      Object.assign(team, plan, { status: "running" as const });
      for (const s of plan.steps) team.results[s.id] = { status: "pending" };
      await writeParts([{ type: "data-team", id: "team", data: team }]);

      // 2) Members, wave by wave (parallel inside a wave)
      for (const wave of planWaves(plan.steps)) {
        for (const s of wave) team.results[s.id] = { status: "running" };
        await writeParts([{ type: "data-team", id: "team", data: team }]);
        await Promise.all(wave.map(async (step) => {
          const member = plan.agents.find((a) => a.name === step.agent)!;
          const deps = step.after.map((d) => `### ${plan.steps.find((x) => x.id === d)?.agent ?? d}\n${(team.results[d]?.output ?? "").slice(0, 6000)}`).join("\n\n");
          const prompt = `Overall task:\n${input.goal}\n\nYour step (${step.id}):\n${step.task}${deps ? `\n\nResults from earlier steps:\n${deps}` : ""}`;
          try {
            const memberAgent = new WorkflowAgent({
              model,
              instructions: `${BASE_INSTRUCTIONS}\n\nYou are "${member.name}" (${member.role}) on an agentsii team.\n${member.systemPrompt}`,
              tools: buildTools(input, ctx, workflowRunId, member.tools, member.tools.some((t) => t.startsWith("mcp_"))),
              stopWhen: stepCountIs(6),
            });
            const r = await memberAgent.generate({ messages: [{ role: "user", content: prompt }] });
            add(r.totalUsage);
            team.results[step.id] = { status: "done", output: r.text.slice(0, 12_000) };
          } catch (e) {
            team.results[step.id] = { status: "failed", output: safeErrorCode(e) };
          }
        }));
        await writeParts([{ type: "data-team", id: "team", data: team }]);
      }

      // 3) Merge
      const done = plan.steps.filter((s) => team.results[s.id]?.status === "done");
      team.status = done.length > 1 ? "merging" : "done";
      await writeParts([{ type: "data-team", id: "team", data: team }]);
      let finalParts: unknown[] = [];
      if (done.length > 1) {
        const synth = new WorkflowAgent({
          model,
          instructions: `${BASE_INSTRUCTIONS}\n\nYou are the orchestrator. Merge the team's work into ONE polished, complete final answer for the user's task, in the user's language. Use the members' results; resolve conflicts; keep tables/numbers exact. Do not mention internal step ids.`,
        });
        const teamResults = done.map((s) => `### ${s.agent}\n${(team.results[s.id]?.output ?? "").slice(0, 8000)}`).join("\n\n");
        const r = await synth.stream({ messages: [{ role: "user", content: `Task:\n${input.goal}\n\nTeam results:\n${teamResults}` }], writable: getWritable<RunStreamPart>() as never, sendFinish: false, preventClose: true });
        add(r.totalUsage);
        if ("error" in r && r.error !== undefined) failure = safeErrorCode(r.error);
        finalParts = modelMessagesToUIParts(newMessages(r.messages, [{ role: "user", content: "" }]));
      } else if (done.length === 1) {
        const text = team.results[done[0]!.id]!.output ?? "";
        await writeParts([{ type: "text-start", id: "final" }, { type: "text-delta", id: "final", text }, { type: "text-end", id: "final" }] as RunStreamPart[]);
        finalParts = [{ type: "text", text, state: "done" }];
      } else {
        failure = Object.values(team.results)[0]?.output ?? "provider_error";
      }
      team.status = "done";
      await writeParts([{ type: "data-team", id: "team", data: team }]);
      parts = [{ type: "data-team", id: "team", data: team }, ...finalParts];
    }
  } catch (e) {
    failure = safeErrorCode(e);
  }

  const metadata = { provider: input.provider, model: input.model, mode: input.mode, usage, ...(failure ? { error: failure } : {}) };
  if (failure) {
    const errPart = { type: "data-run-error" as const, id: "run-error", data: { error: failure } };
    parts.push(errPart);
    await writeParts([errPart]);
  }
  await writeParts([{ type: "message-metadata", messageMetadata: metadata }]);
  await finishRun({
    runId: input.runId, conversationId: input.conversationId, messageId: input.messageId, parts, metadata,
    status: failure ? "failed" : "succeeded", error: failure, inputTokens: usage.inputTokens, outputTokens: usage.outputTokens,
  });
  await closeStream();
  return { status: failure ? "failed" : "succeeded" };
}
