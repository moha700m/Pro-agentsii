import { and, desc, eq, or, run } from "@agentsii/db";
import { createUIMessageStreamResponse } from "ai";
import { getRun } from "workflow/api";
import { db } from "@/lib/db";
import { apiUser } from "@/lib/session";
import { runToUIStream } from "@/lib/ui-stream";

export const maxDuration = 300;

/**
 * Resume a run's stream. `id` is a workflow run id (after a dropped connection) or a conversation id
 * (after a page reload: resumes that chat's active run, 204 when none).
 */
export async function GET(req: Request, { params }: { params: Promise<{ id: string }> }) {
  const user = await apiUser();
  if (user instanceof Response) return user;
  const { id } = await params;
  const startIndex = Number(new URL(req.url).searchParams.get("startIndex") ?? "0");
  if (!Number.isSafeInteger(startIndex) || startIndex < 0) return Response.json({ error: "invalid_start_index" }, { status: 400 });

  const rows = await db().select().from(run)
    .where(and(eq(run.userId, user.id), or(eq(run.workflowRunId, id), and(eq(run.conversationId, id), eq(run.status, "running")))))
    .orderBy(desc(run.createdAt)).limit(1);
  const row = rows[0];
  if (!row?.workflowRunId || !row.messageId) return new Response(null, { status: 204 });

  const wf = getRun(row.workflowRunId);
  return createUIMessageStreamResponse({
    stream: wf.getReadable({ startIndex: 0 }).pipeThrough(runToUIStream({ messageId: row.messageId, startIndex })),
    headers: { "x-workflow-run-id": row.workflowRunId },
  });
}
