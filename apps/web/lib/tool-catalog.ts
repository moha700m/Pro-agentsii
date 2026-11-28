/** Built-in tools. `risk: "external"` tools pause for approval when the agent's policy is "ask". */
export const BUILTIN_TOOLS = [
  { id: "calculator", risk: "safe", description: "Evaluate a math expression exactly (+ - * / ^ %, sqrt, sin, log, pi…)." },
  { id: "current_time", risk: "safe", description: "Get the current date and time in a given IANA timezone (default Asia/Riyadh)." },
  { id: "web_fetch", risk: "external", description: "Fetch a public web page or JSON URL and return its readable text." },
] as const;

export type BuiltinToolId = (typeof BUILTIN_TOOLS)[number]["id"];
export const BUILTIN_TOOL_IDS = BUILTIN_TOOLS.map((t) => t.id) as string[];
export const isBuiltinTool = (id: string): id is BuiltinToolId => BUILTIN_TOOL_IDS.includes(id);
export const toolRisk = (id: string) => BUILTIN_TOOLS.find((t) => t.id === id)?.risk ?? "external";
