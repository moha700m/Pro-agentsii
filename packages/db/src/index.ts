import { drizzle, type NodePgDatabase } from "drizzle-orm/node-postgres";
import { Pool } from "pg";
import * as schema from "./schema";

export * from "./schema";
export { and, asc, desc, eq, inArray, isNull, or, sql } from "drizzle-orm";

export type Db = NodePgDatabase<typeof schema>;

const globalForDb = globalThis as unknown as { __agentsiiPool?: Pool; __agentsiiDb?: Db };

/** One pool per process (serverless-friendly: small pool, reused across invocations). */
export function getDb(url = process.env.DATABASE_URL): Db {
  if (globalForDb.__agentsiiDb) return globalForDb.__agentsiiDb;
  if (!url) throw new Error("DATABASE_URL is not set");
  const pool = new Pool({ connectionString: url, max: Number(process.env.DB_POOL_MAX ?? 5) });
  globalForDb.__agentsiiPool = pool;
  globalForDb.__agentsiiDb = drizzle(pool, { schema });
  return globalForDb.__agentsiiDb;
}

export async function closeDb() {
  await globalForDb.__agentsiiPool?.end();
  globalForDb.__agentsiiPool = undefined;
  globalForDb.__agentsiiDb = undefined;
}
