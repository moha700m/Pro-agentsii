import { z } from "zod";
import { audit } from "@/lib/audit";
import { KeyInputError, listKeys, saveKey } from "@/lib/keys";
import { apiUser } from "@/lib/session";

export async function GET() {
  const user = await apiUser();
  if (user instanceof Response) return user;
  return Response.json({ keys: await listKeys(user.id) });
}

const Body = z.object({
  provider: z.string().min(1).max(40),
  apiKey: z.string().min(1).max(500),
  label: z.string().max(40).optional(),
  baseUrl: z.string().max(300).optional(),
});

export async function POST(req: Request) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const parsed = Body.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return Response.json({ error: "invalid body" }, { status: 400 });
  try {
    const saved = await saveKey({ userId: user.id, ...parsed.data });
    await audit(user.id, "provider_key.saved", saved.provider, { label: saved.label, last4: saved.last4 });
    return Response.json({ key: saved }, { status: 201 });
  } catch (e) {
    if (e instanceof KeyInputError) return Response.json({ error: e.message }, { status: 400 });
    throw e;
  }
}
