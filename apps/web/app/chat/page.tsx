import { Chat } from "@/components/chat";
import { listKeys } from "@/lib/keys";
import { getDict } from "@/lib/locale";
import { requireUser } from "@/lib/session";

export default async function NewChatPage() {
  const user = await requireUser();
  const [{ t }, keys] = await Promise.all([getDict(), listKeys(user.id)]);
  return <Chat key="new" id={crypto.randomUUID()} isNew initialMessages={[]} providers={[...new Set(keys.map((k) => k.provider))]} t={t} />;
}
