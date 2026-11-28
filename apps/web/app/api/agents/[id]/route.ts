import { agent, and, eq } from "@agentsii/db";
import { db } from "@/lib/db";
import { apiUser } from "@/lib/session";
import { AgentBody, sanitizeAgent } from "../schema";

type Ctx = { params: Promise<{ id: string }> };

export async function GET(_: Request, { params }: Ctx) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  const [row] = await db().select().from(agent).where(and(eq(agent.id, id), eq(agent.userId, user.id))).limit(1);
  return row ? Response.json({ agent: row }) : Response.json({ error: "not_found" }, { status: 404 });
}

export async function PUT(req: Request, { params }: Ctx) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  const parsed = AgentBody.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return Response.json({ error: "invalid_body" }, { status: 400 });
  const values = await sanitizeAgent(user.id, parsed.data);
  const [row] = await db().update(agent).set(values).where(and(eq(agent.id, id), eq(agent.userId, user.id))).returning();
  return row ? Response.json({ agent: row }) : Response.json({ error: "not_found" }, { status: 404 });
}

export async function DELETE(_: Request, { params }: Ctx) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  const rows = await db().delete(agent).where(and(eq(agent.id, id), eq(agent.userId, user.id))).returning({ id: agent.id });
  return rows.length ? Response.json({ ok: true }) : Response.json({ error: "not_found" }, { status: 404 });
}
