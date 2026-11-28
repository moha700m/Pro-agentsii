import { extractJson, fallbackPlan, normalizePlan, plannerInstructions, type TeamPlan } from "@agentsii/core/team";
import { generateText, type ModelMessage } from "ai";
import { buildModel, type ModelSpec } from "@/lib/model-factory";
import { BUILTIN_TOOLS } from "@/lib/tool-catalog";

/** Orchestrator: designs the smallest team for the task (one retry asking for strict JSON). */
export async function makePlan(spec: ModelSpec, goal: string, recent: string, extraTools: Array<{ id: string; description: string }>): Promise<TeamPlan & { fallback?: boolean }> {
  "use step";
  const tools = [...BUILTIN_TOOLS.map((t) => ({ id: t.id, description: t.description })), ...extraTools];
  const instructions = plannerInstructions(tools);
  const userMsg = `${recent ? `Earlier conversation:\n${recent}\n\n` : ""}Task:\n${goal}`;
  const model = buildModel(spec);
  const messages: ModelMessage[] = [{ role: "user", content: userMsg }];
  for (let attempt = 0; attempt < 2; attempt++) {
    const { text } = await generateText({ model, instructions, messages, maxOutputTokens: 2000 });
    const plan = normalizePlan(extractJson(text), tools.map((t) => t.id));
    if (plan) return plan;
    messages.push({ role: "assistant", content: text.slice(0, 3000) }, { role: "user", content: "That was not valid JSON. Reply again with ONLY the JSON object described, nothing else." });
  }
  return { ...fallbackPlan(goal), fallback: true };
}
