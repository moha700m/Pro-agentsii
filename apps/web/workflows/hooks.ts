import { defineHook } from "workflow";
import { z } from "zod";

/** Human decision for a paused tool call. Token: `approval:<workflowRunId>:<toolCallId>`. */
export const approvalHook = defineHook({ schema: z.object({ approved: z.boolean() }) });
export const approvalToken = (workflowRunId: string, toolCallId: string) => `approval:${workflowRunId}:${toolCallId}`;
