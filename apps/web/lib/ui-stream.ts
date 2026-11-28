/**
 * Durable workflow stream (raw model parts + our own data parts) → UIMessageChunks.
 * Counts UI chunks so a client can resume at `startIndex` after a dropped connection.
 */
import { toUIMessageChunk, type ModelCallStreamPart } from "@ai-sdk/workflow";
import type { UIMessageChunk } from "ai";
import { safeErrorText } from "./safe-error";

export type RunStreamPart = ModelCallStreamPart | { type: `data-${string}`; id?: string; data: unknown; transient?: boolean } | { type: "message-metadata"; messageMetadata: unknown };

export function runToUIStream({ messageId, startIndex = 0 }: { messageId: string; startIndex?: number }) {
  let n = 0;
  const push = (c: TransformStreamDefaultController<UIMessageChunk>, chunk: UIMessageChunk) => { if (n++ >= startIndex) c.enqueue(chunk); };
  return new TransformStream<RunStreamPart, UIMessageChunk>({
    start: (c) => { push(c, { type: "start", messageId }); push(c, { type: "start-step" }); },
    transform: (part, c) => {
      if (part.type === "message-metadata") return push(c, part as UIMessageChunk);
      if (part.type.startsWith("data-")) {
        push(c, part as UIMessageChunk);
        // Close the step so a following model call's `reset-step` (retry hygiene) can't wipe this card.
        push(c, { type: "finish-step" });
        push(c, { type: "start-step" });
        return;
      }
      // Model errors are reported once, localized, by the run's final `data-run-error` part.
      if (part.type === "error") { console.warn("[run] model error", safeErrorText((part as { error?: unknown }).error)); return; }
      const t = part.type as string;
      if (t === "finish" || t === "start") return;
      const chunk = toUIMessageChunk(part as ModelCallStreamPart);
      if (chunk) push(c, chunk);
    },
    flush: (c) => { push(c, { type: "finish-step" }); push(c, { type: "finish" }); },
  });
}
