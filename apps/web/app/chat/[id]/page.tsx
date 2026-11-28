import { notFound } from "next/navigation";
import { Chat } from "@/components/chat";
import { getConversation, loadMessages } from "@/lib/conversations";
import { listKeys } from "@/lib/keys";
import { getDict } from "@/lib/locale";
import { requireUser } from "@/lib/session";

export default async function ChatPage({ params }: { params: Promise<{ id: string }> }) {
  const user = await requireUser();
  const { id } = await params;
  const convo = await getConversation(user.id, id);
  if (!convo) notFound();
  const [{ t }, keys, messages] = await Promise.all([getDict(), listKeys(user.id), loadMessages(id)]);
  return (
    <Chat key={id} id={id} initialMessages={messages} providers={[...new Set(keys.map((k) => k.provider))]} t={t}
      initialProvider={convo.provider ?? undefined} initialModel={convo.model ?? undefined} />
  );
}
