/**
 * Auto-team planning (ported from the iOS AutoEngine): the orchestrator designs the
 * smallest team for a task, then steps run in dependency waves (parallel where possible).
 * Pure functions only — safe to use inside durable workflow code.
 */
export interface TeamAgent { name: string; role: string; systemPrompt: string; tools: string[] }
export interface TeamStep { id: string; agent: string; task: string; after: string[] }
export interface TeamPlan { summary: string; agents: TeamAgent[]; steps: TeamStep[] }

export const TEAM_LIMITS = { maxAgents: 5, maxSteps: 6 } as const;

export function plannerInstructions(tools: Array<{ id: string; description: string }>, limits = TEAM_LIMITS): string {
  const toolList = tools.map((t) => `- ${t.id}: ${t.description}`).join("\n") || "none";
  return `You are the orchestrator of agentsii, a general-purpose AI team platform. Analyze the user's task and design the SMALLEST effective team of AI agents to complete it, then the steps.
Tools you may give agents:
${toolList}

Rules:
- 1 to ${limits.maxAgents} agents, 1 to ${limits.maxSteps} steps. Simple tasks need 1-2 agents. Never more than needed.
- Each step is done by exactly one agent (exact agent name). "after" lists ids of EARLIER steps it needs; steps that don't depend on each other run in parallel.
- Write agent names, roles, system prompts, tasks and the summary in the user's language (natural Saudi dialect if the user writes Arabic). Names are short (1-2 words).
- System prompts: 3-8 lines, specific to the job, with output format.
- Only give tools an agent really needs (e.g. calculator for math, web_fetch to read a given URL).
Return ONLY this JSON, no prose, no code fences:
{"summary":"one short sentence to the user","agents":[{"name":"","role":"","systemPrompt":"","tools":[]}],"steps":[{"id":"s1","agent":"","task":"","after":[]}]}`;
}

/** Extracts the first JSON object from model text (tolerates fences/prose). */
export function extractJson(text: string): unknown {
  const cleaned = text.replace(/```(?:json)?/gi, "");
  const start = cleaned.indexOf("{");
  if (start < 0) return null;
  let depth = 0, inStr = false, esc = false;
  for (let i = start; i < cleaned.length; i++) {
    const c = cleaned[i];
    if (inStr) { if (esc) esc = false; else if (c === "\\") esc = true; else if (c === '"') inStr = false; continue; }
    if (c === '"') inStr = true;
    else if (c === "{") depth++;
    else if (c === "}" && --depth === 0) {
      try { return JSON.parse(cleaned.slice(start, i + 1)); } catch { return null; }
    }
  }
  return null;
}

const str = (v: unknown, max: number) => (typeof v === "string" ? v.trim().slice(0, max) : "");

/** Validates and normalizes a raw plan. Returns null when nothing usable is left. */
export function normalizePlan(raw: unknown, allowedTools: string[], limits = TEAM_LIMITS): TeamPlan | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Record<string, unknown>;
  const agents: TeamAgent[] = [];
  for (const a of Array.isArray(r.agents) ? r.agents : []) {
    if (!a || typeof a !== "object") continue;
    const o = a as Record<string, unknown>;
    const name = str(o.name, 40);
    if (!name || agents.some((x) => x.name === name)) continue;
    agents.push({
      name,
      role: str(o.role, 120),
      systemPrompt: str(o.systemPrompt ?? o.system_prompt ?? o.prompt, 2000) || str(o.role, 120),
      tools: (Array.isArray(o.tools) ? o.tools : []).filter((t): t is string => typeof t === "string" && allowedTools.includes(t)),
    });
    if (agents.length >= limits.maxAgents) break;
  }
  if (!agents.length) return null;
  const steps: TeamStep[] = [];
  for (const s of Array.isArray(r.steps) ? r.steps : []) {
    if (!s || typeof s !== "object") continue;
    const o = s as Record<string, unknown>;
    const id = str(o.id, 20) || `s${steps.length + 1}`;
    const task = str(o.task, 2000);
    const agentName = str(o.agent, 40);
    const agent = agents.find((a) => a.name === agentName) ?? agents.find((a) => a.name.toLowerCase() === agentName.toLowerCase());
    if (!task || !agent || steps.some((x) => x.id === id)) continue;
    // Only allow dependencies on earlier steps → no cycles.
    const after = (Array.isArray(o.after) ? o.after : []).filter((d): d is string => typeof d === "string" && steps.some((x) => x.id === d));
    steps.push({ id, agent: agent.name, task, after });
    if (steps.length >= limits.maxSteps) break;
  }
  if (!steps.length) return null;
  const used = new Set(steps.map((s) => s.agent));
  return { summary: str(r.summary, 300), agents: agents.filter((a) => used.has(a.name)), steps };
}

/** Groups steps into waves: every step's dependencies are in earlier waves. */
export function planWaves(steps: TeamStep[]): TeamStep[][] {
  const done = new Set<string>();
  const left = [...steps];
  const waves: TeamStep[][] = [];
  while (left.length) {
    const wave = left.filter((s) => s.after.every((d) => done.has(d)));
    if (!wave.length) { waves.push(left.splice(0)); break; }
    for (const s of wave) { done.add(s.id); left.splice(left.indexOf(s), 1); }
    waves.push(wave);
  }
  return waves;
}

/** Fallback when the planner fails: one generalist agent doing the whole task. */
export function fallbackPlan(goal: string): TeamPlan {
  return {
    summary: "",
    agents: [{ name: "agentsii", role: "Generalist", systemPrompt: "You are a capable generalist. Complete the task fully and accurately.", tools: ["calculator", "current_time"] }],
    steps: [{ id: "s1", agent: "agentsii", task: goal, after: [] }],
  };
}
