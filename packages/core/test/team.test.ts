import { describe, expect, it } from "vitest";
import { extractJson, normalizePlan, planWaves } from "../src/team";

describe("auto-team plan", () => {
  it("extracts JSON from fenced/prose output", () => {
    expect(extractJson('Sure!\n```json\n{"a":{"b":"}"}}\n```')).toEqual({ a: { b: "}" } });
    expect(extractJson("no json")).toBeNull();
  });
  it("normalizes: drops unknown tools/agents, forward deps and extras", () => {
    const plan = normalizePlan({
      summary: "ok",
      agents: [{ name: "Researcher", role: "r", systemPrompt: "p", tools: ["web_fetch", "rm_rf"] }, { name: "Writer", role: "w", prompt: "q", tools: [] }, { name: "Idle", role: "x" }],
      steps: [
        { id: "s1", agent: "Researcher", task: "find", after: ["s2"] },
        { id: "s2", agent: "researcher", task: "more", after: [] },
        { id: "s3", agent: "Writer", task: "write", after: ["s1", "s2"] },
        { id: "s4", agent: "Ghost", task: "boo" },
      ],
    }, ["web_fetch", "calculator"]);
    expect(plan).not.toBeNull();
    expect(plan!.agents.map((a) => a.name)).toEqual(["Researcher", "Writer"]);
    expect(plan!.agents[0]!.tools).toEqual(["web_fetch"]);
    expect(plan!.steps.map((s) => [s.id, s.after])).toEqual([["s1", []], ["s2", []], ["s3", ["s1", "s2"]]]);
    expect(planWaves(plan!.steps).map((w) => w.map((s) => s.id))).toEqual([["s1", "s2"], ["s3"]]);
  });
  it("returns null for garbage", () => {
    expect(normalizePlan({ agents: [], steps: [] }, [])).toBeNull();
    expect(normalizePlan("x", [])).toBeNull();
  });
});
