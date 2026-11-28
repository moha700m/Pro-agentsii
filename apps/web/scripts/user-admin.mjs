// Admin helper for private mode (sign-ups closed): create or delete a user directly in the DB.
// Talks to Neon over its WebSocket proxy (443), so it also works where port 5432 is blocked.
// The password is read from a file (never from argv / chat):
//   DATABASE_URL=… node scripts/user-admin.mjs create <email> <password-file> [name]
//   DATABASE_URL=… node scripts/user-admin.mjs delete <email>
import { readFileSync } from "node:fs";
import { randomBytes } from "node:crypto";
import { Pool, neonConfig } from "@neondatabase/serverless";
import { hashPassword } from "better-auth/crypto";

neonConfig.webSocketConstructor = WebSocket;
const [cmd, email, pwFile, name = "Owner"] = process.argv.slice(2);
if (!cmd || !email) { console.error("usage: create <email> <password-file> [name] | delete <email>"); process.exit(2); }
const pool = new Pool({ connectionString: process.env.DATABASE_URL });
try {
  if (cmd === "create") {
    const password = readFileSync(pwFile, "utf8").trim();
    if (password.length < 10) throw new Error("password must be at least 10 characters");
    const id = randomBytes(16).toString("hex");
    const hash = await hashPassword(password);
    const c = await pool.connect();
    try {
      await c.query("begin");
      await c.query(`insert into "user" (id, name, email, email_verified) values ($1, $2, $3, true)`, [id, name, email.toLowerCase()]);
      await c.query(`insert into account (id, account_id, provider_id, user_id, password) values ($1, $2, 'credential', $2, $3)`, [randomBytes(16).toString("hex"), id, hash]);
      await c.query("commit");
    } catch (e) { await c.query("rollback"); throw e; } finally { c.release(); }
    console.log(`created ${email}`);
  } else if (cmd === "delete") {
    const r = await pool.query(`delete from "user" where email = $1`, [email.toLowerCase()]);
    console.log(`deleted ${r.rowCount} user(s)`);
  } else throw new Error(`unknown command ${cmd}`);
} finally {
  await pool.end();
}
