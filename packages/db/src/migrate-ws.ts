/**
 * Runs migrations over Neon's WebSocket proxy (port 443) — for networks where Postgres
 * port 5432 is blocked. Same migrations as migrate.ts. Usage: DATABASE_URL=… tsx src/migrate-ws.ts
 */
import { Pool, neonConfig } from "@neondatabase/serverless";
import { drizzle } from "drizzle-orm/neon-serverless";
import { migrate } from "drizzle-orm/neon-serverless/migrator";
import { sql } from "drizzle-orm";
import { fileURLToPath } from "node:url";

neonConfig.webSocketConstructor = WebSocket;
const pool = new Pool({ connectionString: process.env.DATABASE_URL });
const db = drizzle(pool);
await db.execute(sql`create extension if not exists vector`);
await migrate(db, { migrationsFolder: fileURLToPath(new URL("../migrations", import.meta.url)) });
const r = await db.execute(sql`select (select extversion from pg_extension where extname='vector') as vector, (select count(*) from information_schema.tables where table_schema='public') as tables`);
console.log("migrations applied", r.rows[0]);
await pool.end();
