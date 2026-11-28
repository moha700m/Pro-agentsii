import "server-only";
import { auditEvent } from "@agentsii/db";
import { headers } from "next/headers";
import { db } from "./db";

export async function audit(userId: string | null, action: string, target?: string, meta?: Record<string, unknown>) {
  const h = await headers();
  const ip = h.get("x-forwarded-for")?.split(",")[0]?.trim() ?? h.get("x-real-ip") ?? null;
  await db().insert(auditEvent).values({ userId, action, target, ip, meta });
}
