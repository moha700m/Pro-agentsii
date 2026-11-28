import { assertSafeOutboundUrl } from "@agentsii/core";
import { asc, eq, mcpServer } from "@agentsii/db";
import { z } from "zod";
import { audit } from "@/lib/audit";
import { db } from "@/lib/db";
import { env } from "@/lib/env";
import { connectServer, sealServerSecret } from "@/lib/mcp";
import { sessionUser } from "@/lib/session";

const Body = z.object({
  name: z.string().trim().min(1).max(40).regex(/^[\p{L}\p{N} _-]+$/u),
  url: z.string().url().max(500),
  authType: z.enum(["none", "bearer", "oauth"]).default("none"),
  bearer: z.string().min(8).max(2000).optional(),
});

const publicFields = { id: mcpServer.id, name: mcpServer.name, url: mcpServer.url, authType: mcpServer.authType, status: mcpServer.status, tools: mcpServer.tools, enabled: mcpServer.enabled, lastError: mcpServer.lastError, createdAt: mcpServer.createdAt };

export async function GET() {
  const user = await sessionUser();
  if (user instanceof Response) return user;
  return Response.json({ servers: await db().select(publicFields).from(mcpServer).where(eq(mcpServer.userId, user.id)).orderBy(asc(mcpServer.createdAt)) });
}

/** Adds a server and connects. For OAuth returns `{ redirect }` — send the browser there to authorize. */
export async function POST(req: Request) {
  const user = await sessionUser();
  if (user instanceof Response) return user;
  const parsed = Body.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return Response.json({ error: "invalid_body" }, { status: 400 });
  const { name, url, authType, bearer } = parsed.data;
  if (authType === "bearer" && !bearer) return Response.json({ error: "bearer_required" }, { status: 400 });
  try {
    await assertSafeOutboundUrl(url, { allowPrivate: env.allowPrivateEndpoints });
  } catch (e) {
    return Response.json({ error: "unsafe_url", message: (e as Error).message }, { status: 400 });
  }
  const id = crypto.randomUUID();
  const secret = authType === "bearer" ? sealServerSecret(user.id, id, { bearer }) : null;
  const [row] = await db().insert(mcpServer).values({ id, userId: user.id, name, url, authType, secret }).returning();
  await audit(user.id, "mcp.added", name, { url, authType });
  try {
    const r = await connectServer(row!);
    if (r.redirect) return Response.json({ id, redirect: r.redirect }, { status: 201 });
    return Response.json({ id, status: "connected", tools: r.tools?.map((t) => t.name) }, { status: 201 });
  } catch (e) {
    return Response.json({ id, status: "error", error: "connect_failed", message: String((e as Error).message).slice(0, 200) }, { status: 201 });
  }
}
