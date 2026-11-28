import { and, eq, toolApproval } from "@agentsii/db";
import { getHookByToken } from "workflow/api";
import { z } from "zod";
import { audit } from "@/lib/audit";
import { db } from "@/lib/db";
import { apiUser } from "@/lib/session";
import { approvalHook, approvalToken } from "@/workflows/hooks";

const Body = z.object({ workflowRunId: z.string().min(1).max(200), toolCallId: z.string().min(1).max(200), approved: z.boolean() });

/** Owner approves/denies a paused tool call. Authorization: the row and the hook metadata must both belong to the caller. */
export async function POST(req: Request) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const parsed = Body.safeParse(await req.json().catch(() => null));
  if (!parsed.success) return Response.json({ error: "invalid_body" }, { status: 400 });
  const { workflowRunId, toolCallId, approved } = parsed.data;

  const [row] = await db().select().from(toolApproval)
    .where(and(eq(toolApproval.workflowRunId, workflowRunId), eq(toolApproval.toolCallId, toolCallId), eq(toolApproval.userId, user.id))).limit(1);
  if (!row) return Response.json({ error: "not_found" }, { status: 404 });
  if (row.status !== "pending") return Response.json({ error: "already_decided", status: row.status }, { status: 409 });

  const token = approvalToken(workflowRunId, toolCallId);
  try {
    const hook = await getHookByToken(token);
    const meta = (await hook.metadata) as { userId?: string } | undefined;
    if (meta?.userId !== user.id) return Response.json({ error: "forbidden" }, { status: 403 });
    await approvalHook.resume(token, { approved });
  } catch {
    return Response.json({ error: "not_waiting" }, { status: 409 });
  }
  await audit(user.id, approved ? "tool.approve" : "tool.deny", row.toolName, { workflowRunId, toolCallId });
  return Response.json({ ok: true });
}
