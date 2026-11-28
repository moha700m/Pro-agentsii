import { toolApproval, and, eq } from "@agentsii/db";
import { getWritable } from "workflow";
import { db } from "@/lib/db";
import type { RunStreamPart } from "@/lib/ui-stream";

export async function writeParts(parts: RunStreamPart[]) {
  "use step";
  const writer = getWritable<RunStreamPart>().getWriter();
  try {
    for (const p of parts) await writer.write(p);
  } finally {
    writer.releaseLock();
  }
}

export async function closeStream() {
  "use step";
  await getWritable<RunStreamPart>().close();
}

export async function openApproval(a: { userId: string; runId: string; workflowRunId: string; toolCallId: string; toolName: string; input: unknown }) {
  "use step";
  await db().insert(toolApproval).values({ userId: a.userId, runId: a.runId, workflowRunId: a.workflowRunId, toolCallId: a.toolCallId, toolName: a.toolName, input: a.input as object, status: "pending" }).onConflictDoNothing();
  const writer = getWritable<RunStreamPart>().getWriter();
  try {
    await writer.write({ type: "data-approval", id: a.toolCallId, data: { toolCallId: a.toolCallId, toolName: a.toolName, input: a.input, status: "pending", workflowRunId: a.workflowRunId } });
  } finally {
    writer.releaseLock();
  }
}

export async function closeApproval(a: { workflowRunId: string; toolCallId: string; toolName: string; approved: boolean }) {
  "use step";
  const status = a.approved ? "approved" : "denied";
  await db().update(toolApproval).set({ status, decidedAt: new Date() }).where(and(eq(toolApproval.workflowRunId, a.workflowRunId), eq(toolApproval.toolCallId, a.toolCallId)));
  const writer = getWritable<RunStreamPart>().getWriter();
  try {
    await writer.write({ type: "data-approval", id: a.toolCallId, data: { toolCallId: a.toolCallId, toolName: a.toolName, status, workflowRunId: a.workflowRunId } });
  } finally {
    writer.releaseLock();
  }
}
