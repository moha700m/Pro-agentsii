import { revokeToken } from "@/lib/api-tokens";
import { audit } from "@/lib/audit";
import { sessionUser } from "@/lib/session";

export async function DELETE(_: Request, { params }: { params: Promise<{ id: string }> }) {
  const user = await sessionUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  if (!(await revokeToken(user.id, id))) return Response.json({ error: "not_found" }, { status: 404 });
  await audit(user.id, "api_token.revoked", id);
  return Response.json({ ok: true });
}
