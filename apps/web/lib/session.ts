import "server-only";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { userFromToken } from "./api-tokens";
import { auth } from "./auth";

export async function getSession() {
  return auth.api.getSession({ headers: await headers() });
}

/** For pages: redirect to sign-in when there is no session. */
export async function requireUser() {
  const s = await getSession();
  if (!s) redirect("/sign-in");
  return s.user;
}

/** For API routes: session cookie, or `Authorization: Bearer agsk_…` (iOS app / scripts). */
export async function apiUser(): Promise<{ id: string; email: string } | Response> {
  const authz = (await headers()).get("authorization");
  if (authz?.startsWith("Bearer agsk_")) {
    const u = await userFromToken(authz.slice(7).trim());
    return u ?? Response.json({ error: "unauthorized" }, { status: 401 });
  }
  const s = await getSession();
  if (!s) return Response.json({ error: "unauthorized" }, { status: 401 });
  return s.user;
}

/** Session-cookie only (no API tokens): for managing tokens and other sensitive settings. */
export async function sessionUser(): Promise<{ id: string; email: string } | Response> {
  const s = await getSession();
  if (!s) return Response.json({ error: "unauthorized" }, { status: 401 });
  return s.user;
}
