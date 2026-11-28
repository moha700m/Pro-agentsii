import { getProvider } from "@agentsii/core";
import { resolveKey } from "@/lib/keys";
import { listModels } from "@/lib/models";
import { apiUser } from "@/lib/session";

export async function GET(req: Request) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const provider = new URL(req.url).searchParams.get("provider") ?? "";
  const info = getProvider(provider);
  if (!info) return Response.json({ error: "unknown provider" }, { status: 400 });
  const creds = await resolveKey(user.id, provider);
  if (!creds) return Response.json({ models: info.suggestedModels, live: false });
  try {
    const models = await listModels(provider, creds);
    return Response.json({ models: models.length ? models : info.suggestedModels, live: models.length > 0 });
  } catch {
    return Response.json({ models: info.suggestedModels, live: false });
  }
}
