import { Chat } from "@/components/chat";
import { listAgentOptions } from "@/lib/agents";
import { listKeys } from "@/lib/keys";
import { getDict } from "@/lib/locale";
import { requireUser } from "@/lib/session";

export default async function NewChatPage() {
  const user = await requireUser();
  const [{ t }, keys, agents] = await Promise.all([getDict(), listKeys(user.id), listAgentOptions(user.id)]);
  return <Chat key="new" id={crypto.randomUUID()} isNew initialMessages={[]} providers={[...new Set(keys.map((k) => k.provider))]} agents={agents} t={t} />;
}
