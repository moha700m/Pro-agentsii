import { listConversations } from "@/lib/conversations";
import { apiUser } from "@/lib/session";

export async function GET() {
  const user = await apiUser();
  if (user instanceof Response) return user;
  return Response.json({ conversations: await listConversations(user.id) });
}
