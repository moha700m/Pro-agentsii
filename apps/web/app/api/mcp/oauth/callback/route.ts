import { finishOAuth } from "@/lib/mcp";
import { getSession } from "@/lib/session";

/** OAuth redirect target for remote MCP servers. The `state` is single-use and bound to one server row. */
export async function GET(req: Request) {
  const url = new URL(req.url);
  const back = (q: string) => Response.redirect(new URL(`/settings/mcp?${q}`, url.origin), 303);
  const session = await getSession();
  if (!session) return back("oauth=signin");
  const state = url.searchParams.get("state");
  const code = url.searchParams.get("code");
  if (!state || !code) return back("oauth=denied");
  try {
    const row = await finishOAuth(state, code, url.searchParams.get("iss") ?? undefined);
    if (!row || row.userId !== session.user.id) return back("oauth=invalid");
    return back("oauth=ok");
  } catch (e) {
    console.warn("[mcp] oauth callback failed", String((e as Error).message).slice(0, 200));
    return back("oauth=failed");
  }
}
