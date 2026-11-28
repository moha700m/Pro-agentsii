import { SettingsPage } from "@/components/settings-page";
import { TokensManager } from "@/components/tokens-manager";
import { listTokens } from "@/lib/api-tokens";
import { getDict } from "@/lib/locale";
import { requireUser } from "@/lib/session";

export default async function TokensPage() {
  const user = await requireUser();
  const [{ t }, tokens] = await Promise.all([getDict(), listTokens(user.id)]);
  return (
    <SettingsPage title={t.tokens} intro={t.tokensIntro}>
      <TokensManager tokens={tokens.map((k) => ({ ...k, lastUsedAt: k.lastUsedAt?.toISOString() ?? null, expiresAt: k.expiresAt?.toISOString() ?? null }))} t={t} />
    </SettingsPage>
  );
}
