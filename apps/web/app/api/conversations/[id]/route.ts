import { deleteConversation, getConversation, loadMessages } from "@/lib/conversations";
import { apiUser } from "@/lib/session";

type Ctx = { params: Promise<{ id: string }> };

export async function GET(_req: Request, ctx: Ctx) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const { id } = await ctx.params;
  const convo = await getConversation(user.id, id);
  if (!convo) return Response.json({ error: "not found" }, { status: 404 });
  return Response.json({ conversation: convo, messages: await loadMessages(id) });
}

export async function DELETE(_req: Request, ctx: Ctx) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const { id } = await ctx.params;
  return (await deleteConversation(user.id, id)) ? new Response(null, { status: 204 }) : Response.json({ error: "not found" }, { status: 404 });
}
