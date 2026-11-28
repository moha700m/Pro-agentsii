import { agent, asc, eq } from "@agentsii/db";
import { db } from "@/lib/db";
import { apiUser } from "@/lib/session";
import { AgentBody, sanitizeAgent } from "./schema";

export async function GET() {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const agents = await db().select().from(agent).where(eq(agent.userId, user.id)).orderBy(asc(agent.createdAt));
  return Response.json({ agents });
}

export async function POST(req: Request) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const parsed = AgentBody.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return Response.json({ error: "invalid_body", issues: parsed.error.issues.slice(0, 3) }, { status: 400 });
  const values = await sanitizeAgent(user.id, parsed.data);
  const [row] = await db().insert(agent).values({ ...values, userId: user.id }).returning();
  return Response.json({ agent: row }, { status: 201 });
}
