import { and, eq, skill } from "@agentsii/db";
import { db } from "@/lib/db";
import { apiUser } from "@/lib/session";
import { SkillBody } from "../schema";

type Ctx = { params: Promise<{ id: string }> };

export async function PUT(req: Request, { params }: Ctx) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  const parsed = SkillBody.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return Response.json({ error: "invalid_body" }, { status: 400 });
  const [row] = await db().update(skill).set(parsed.data).where(and(eq(skill.id, id), eq(skill.userId, user.id))).returning();
  return row ? Response.json({ skill: row }) : Response.json({ error: "not_found" }, { status: 404 });
}

export async function DELETE(_: Request, { params }: Ctx) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  const rows = await db().delete(skill).where(and(eq(skill.id, id), eq(skill.userId, user.id))).returning({ id: skill.id });
  return rows.length ? Response.json({ ok: true }) : Response.json({ error: "not_found" }, { status: 404 });
}
