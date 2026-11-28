import { audit } from "@/lib/audit";
import { deleteKey } from "@/lib/keys";
import { apiUser } from "@/lib/session";

export async function DELETE(_req: Request, ctx: { params: Promise<{ id: string }> }) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const { id } = await ctx.params;
  const deleted = await deleteKey(user.id, id);
  if (!deleted) return Response.json({ error: "not found" }, { status: 404 });
  await audit(user.id, "provider_key.deleted", deleted.provider);
  return new Response(null, { status: 204 });
}
