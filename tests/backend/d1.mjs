import { DatabaseSync } from "node:sqlite";
import { readFile } from "node:fs/promises";
import { hashPassword } from "../../functions/api/_utils.js";

// Executes the actual production SQL, with the transaction contract of D1.batch.
export class TestD1 {
  constructor() {
    this.sqlite = new DatabaseSync(":memory:");
    this.sqlite.exec("PRAGMA foreign_keys = ON");
    this.failBatchAt = -1;
  }

  prepare(sql) {
    const database = this;
    const statement = {
      values: [],
      bind(...values) { this.values = values; return this; },
      async first() { return database.sqlite.prepare(sql).get(...this.values) || null; },
      async all() {
        return { success: true, results: database.sqlite.prepare(sql).all(...this.values) };
      },
      async run() {
        const result = database.sqlite.prepare(sql).run(...this.values);
        return { success: true, meta: { changes: Number(result.changes) } };
      }
    };
    return statement;
  }

  async batch(statements) {
    this.sqlite.exec("BEGIN IMMEDIATE");
    try {
      const results = [];
      for (const [index, statement] of statements.entries()) {
        if (index === this.failBatchAt) throw new Error("Simulated database failure");
        results.push(await statement.run());
      }
      this.sqlite.exec("COMMIT");
      return results;
    } catch (error) {
      this.sqlite.exec("ROLLBACK");
      throw error;
    }
  }

  close() { this.sqlite.close(); }
}

export const PASSWORD = "Example-only-strong-password";
export const VERSION = "2026-11-01T12:00:00.000Z";
const passwordHash = hashPassword(PASSWORD);

export async function fixture(test) {
  const DB = new TestD1();
  test.after(() => DB.close());
  DB.sqlite.exec(await readFile(new URL("../../schema.sql", import.meta.url), "utf8"));
  const hash = await passwordHash;
  const expiry = new Date(Date.now() + 30 * 86400000).toISOString();
  for (const owner of ["a", "b"]) {
    DB.sqlite.prepare("INSERT INTO users (id,email,name,password_hash) VALUES (?,?,?,?)")
      .run(owner, `${owner}@example.invalid`, `Fictional ${owner}`, hash);
    DB.sqlite.prepare("INSERT INTO sessions (id,user_id,expires_at) VALUES (?,?,?)")
      .run(`session-${owner}`, owner, expiry);
    DB.sqlite.prepare("INSERT INTO user_settings (user_id,monthly_goal) VALUES (?,?)").run(owner, 15);
    DB.sqlite.prepare("INSERT INTO deals (id,user_id,sale_date,customer_name,updated_at) VALUES (?,?,?,?,?)")
      .run(`deal-${owner}`, owner, "2026-11-01", `Sample Customer ${owner}`, VERSION);
    DB.sqlite.prepare("INSERT INTO daily_tasks (id,user_id,task_date,task_text) VALUES (?,?,?,?)")
      .run(`task-${owner}`, owner, "2026-11-01", `Sample task ${owner}`);
    DB.sqlite.prepare("INSERT INTO analytics_events (id,event_type,user_id) VALUES (?,?,?)")
      .run(`analytics-${owner}`, "deal_created", owner);
    DB.sqlite.prepare("INSERT INTO page_views (id,visitor_id,user_id,path) VALUES (?,?,?,?)")
      .run(`view-${owner}`, `visitor-${owner}`, owner, "/");
    DB.sqlite.prepare("INSERT INTO security_events (id,action,identifier,user_id,ip) VALUES (?,?,?,?,?)")
      .run(`security-${owner}`, "successful_login", `${owner}@example.invalid`, owner, "192.0.2.1");
    DB.sqlite.prepare("INSERT INTO security_events (id,action,identifier) VALUES (?,?,?)")
      .run(`email-event-${owner}`, "failed_login_email", `${owner}@example.invalid`);
    DB.sqlite.prepare("INSERT INTO account_lockouts (scope,identifier,locked_until) VALUES (?,?,?)")
      .run("login_email", `${owner}@example.invalid`, expiry);
  }
  DB.sqlite.prepare("INSERT INTO sessions (id,user_id,expires_at) VALUES (?,?,?)")
    .run("second-session-a", "a", expiry);
  DB.sqlite.prepare("INSERT INTO security_events (id,action,identifier,ip) VALUES (?,?,?,?)")
    .run("shared-ip-event", "failed_login_ip", "192.0.2.1", "192.0.2.1");
  DB.sqlite.prepare("INSERT INTO account_lockouts (scope,identifier,locked_until) VALUES (?,?,?)")
    .run("login_ip", "192.0.2.1", expiry);
  return DB;
}

export function context(DB, {
  path = "/api/auth/account", method = "DELETE", session = "session-a",
  body = { password: PASSWORD, confirmation: "DELETE" }, rawBody,
  headers = {}
} = {}) {
  return {
    env: { DB },
    request: new Request(`https://ezdealtrack.com${path}`, {
      method,
      headers: {
        "content-type": "application/json",
        ...(session ? { cookie: `mdt_session=${session}` } : {}),
        "cf-connecting-ip": "192.0.2.1",
        ...headers
      },
      body: rawBody === undefined ? JSON.stringify(body) : rawBody
    })
  };
}

export function rowCount(DB, table, where = "", ...values) {
  return DB.sqlite.prepare(`SELECT COUNT(*) AS count FROM ${table} ${where}`).get(...values).count;
}
