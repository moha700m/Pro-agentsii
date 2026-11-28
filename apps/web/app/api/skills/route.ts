import { asc, eq, skill } from "@agentsii/db";
import { db } from "@/lib/db";
import { apiUser } from "@/lib/session";
import { SkillBody, slugify } from "./schema";

export async function GET() {
  const user = await apiUser();
  if (user instanceof Response) return user;
  return Response.json({ skills: await db().select().from(skill).where(eq(skill.userId, user.id)).orderBy(asc(skill.createdAt)) });
}

export async function POST(req: Request) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const parsed = SkillBody.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return Response.json({ error: "invalid_body" }, { status: 400 });
  const slug = `${slugify(parsed.data.name)}-${crypto.randomUUID().slice(0, 4)}`;
  const [row] = await db().insert(skill).values({ ...parsed.data, slug, userId: user.id }).returning();
  return Response.json({ skill: row }, { status: 201 });
}
