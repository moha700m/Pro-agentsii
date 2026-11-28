import { apiUser } from "@/lib/session";

/** Who am I — lets the iOS app verify a token. */
export async function GET() {
  const user = await apiUser();
  if (user instanceof Response) return user;
  return Response.json({ user: { id: user.id, email: user.email } });
}
