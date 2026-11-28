import { z } from "zod";
import { createToken, listTokens } from "@/lib/api-tokens";
import { audit } from "@/lib/audit";
import { sessionUser } from "@/lib/session";

const Body = z.object({ name: z.string().trim().min(1).max(60), days: z.number().int().min(1).max(365).nullish() });

export async function GET() {
  const user = await sessionUser();
  if (user instanceof Response) return user;
  return Response.json({ tokens: await listTokens(user.id) });
}

/** Creates a token. The plain token is returned ONCE; only its hash is stored. */
export async function POST(req: Request) {
  const user = await sessionUser();
  if (user instanceof Response) return user;
  const parsed = Body.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return Response.json({ error: "invalid_body" }, { status: 400 });
  const t = await createToken(user.id, parsed.data.name, parsed.data.days ?? null);
  await audit(user.id, "api_token.created", t.prefix, { name: t.name });
  return Response.json({ token: t }, { status: 201, headers: { "cache-control": "no-store" } });
}
