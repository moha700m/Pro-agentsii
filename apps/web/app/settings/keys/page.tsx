import { KeysManager } from "@/components/keys-manager";
import { listKeys } from "@/lib/keys";
import { getDict } from "@/lib/locale";
import { requireUser } from "@/lib/session";

export default async function KeysPage() {
  const user = await requireUser();
  const [{ t }, keys] = await Promise.all([getDict(), listKeys(user.id)]);
  return (
    <div className="min-h-0 flex-1 overflow-y-auto">
      <div className="mx-auto max-w-2xl px-6 py-10">
        <h1 className="text-2xl font-semibold">{t.keys}</h1>
        <p className="mt-2 text-sm leading-relaxed text-ink-400">{t.keysIntro}</p>
        <div className="mt-8">
          <KeysManager t={t} keys={keys.map((k) => ({ ...k, lastUsedAt: k.lastUsedAt?.toISOString() ?? null }))} />
        </div>
      </div>
    </div>
  );
}
