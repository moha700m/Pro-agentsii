import { and, eq, mcpServer } from "@agentsii/db";
import { db } from "@/lib/db";
import { connectServer, getServer } from "@/lib/mcp";
import { sessionUser } from "@/lib/session";

type Ctx = { params: Promise<{ id: string }> };

/** Reconnect / refresh tools (or restart OAuth). */
export async function POST(_: Request, { params }: Ctx) {
  const user = await sessionUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  const row = await getServer(user.id, id);
  if (!row) return Response.json({ error: "not_found" }, { status: 404 });
  try {
    const r = await connectServer(row);
    return Response.json(r.redirect ? { redirect: r.redirect } : { status: "connected", tools: r.tools?.map((t) => t.name) });
  } catch (e) {
    return Response.json({ status: "error", error: "connect_failed", message: String((e as Error).message).slice(0, 200) }, { status: 502 });
  }
}

export async function PATCH(req: Request, { params }: Ctx) {
  const user = await sessionUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  const body = (await req.json().catch(() => ({}))) as { enabled?: unknown };
  if (typeof body.enabled !== "boolean") return Response.json({ error: "invalid_body" }, { status: 400 });
  const rows = await db().update(mcpServer).set({ enabled: body.enabled }).where(and(eq(mcpServer.id, id), eq(mcpServer.userId, user.id))).returning({ id: mcpServer.id });
  return rows.length ? Response.json({ ok: true }) : Response.json({ error: "not_found" }, { status: 404 });
}

export async function DELETE(_: Request, { params }: Ctx) {
  const user = await sessionUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  const rows = await db().delete(mcpServer).where(and(eq(mcpServer.id, id), eq(mcpServer.userId, user.id))).returning({ id: mcpServer.id });
  return rows.length ? Response.json({ ok: true }) : Response.json({ error: "not_found" }, { status: 404 });
}
