import test, { before, after, mock } from "node:test";
import assert from "node:assert/strict";
import { onRequestDelete } from "../../functions/api/auth/account.js";
import { context, fixture, PASSWORD, rowCount } from "./d1.mjs";

before(() => mock.method(console, "error", () => {}));
after(() => mock.restoreAll());

test("deletion authenticates the session and rejects expired or missing sessions", async t => {
  const DB = await fixture(t);
  for (const session of ["", "unknown"]) {
    assert.equal((await onRequestDelete(context(DB, { session }))).status, 401);
  }
  DB.sqlite.prepare("UPDATE sessions SET expires_at = ? WHERE id = ?").run("2000-01-01T00:00:00Z", "session-a");
  assert.equal((await onRequestDelete(context(DB))).status, 401);
  assert.equal(rowCount(DB, "users"), 2);
  assert.equal(rowCount(DB, "deals"), 2);
});

test("deletion requires exact confirmation and current password without invalidating the session", async t => {
  const DB = await fixture(t);
  assert.equal((await onRequestDelete(context(DB, { body: { password: PASSWORD } }))).status, 400);
  assert.equal((await onRequestDelete(context(DB, { body: { password: "wrong", confirmation: "DELETE" } }))).status, 403);
  assert.equal(rowCount(DB, "users"), 2);
  assert.equal(rowCount(DB, "sessions", "WHERE id = ?", "session-a"), 1);
});

test("deletion rejects cross-origin and non-JSON browser requests", async t => {
  const DB = await fixture(t);
  for (const headers of [
    { origin: "https://unrelated.example" },
    { origin: "null" },
    { "sec-fetch-site": "cross-site" }
  ]) {
    assert.equal((await onRequestDelete(context(DB, { headers }))).status, 403);
  }
  assert.equal((await onRequestDelete(context(DB, { headers: { "content-type": "text/plain" } }))).status, 415);
  assert.equal(rowCount(DB, "users"), 2);
});

test("deletion bounds actual request bytes, including absent or misleading Content-Length", async t => {
  const DB = await fixture(t);
  const rawBody = JSON.stringify({ password: PASSWORD, confirmation: "DELETE", padding: "x".repeat(5000) });
  assert.equal((await onRequestDelete(context(DB, { rawBody }))).status, 413);
  assert.equal((await onRequestDelete(context(DB, { rawBody, headers: { "content-length": "1" } }))).status, 413);
  assert.equal((await onRequestDelete(context(DB, { headers: { "content-length": "5001" } }))).status, 413);
  assert.equal(rowCount(DB, "users"), 2);
});

test("deletion rejects malformed or non-object JSON and invalid password types", async t => {
  const DB = await fixture(t);
  for (const rawBody of ["{", "null", "[]", "\"x\"", "{}"])
    assert.equal((await onRequestDelete(context(DB, { rawBody }))).status, 400);
  for (const password of [null, [], 1, "", "a".repeat(129)])
    assert.equal((await onRequestDelete(context(DB, { body: { password, confirmation: "DELETE" } }))).status, 400);
  assert.equal(rowCount(DB, "users"), 2);
});

test("deletion throttles password attempts before expensive verification", async t => {
  const DB = await fixture(t);
  for (let attempt = 0; attempt < 5; attempt++) {
    assert.equal((await onRequestDelete(context(DB, { body: { password: "wrong", confirmation: "DELETE" } }))).status, 403);
  }
  assert.equal((await onRequestDelete(context(DB))).status, 429);
  assert.equal(rowCount(DB, "users"), 2);
});

test("successful native deletion atomically removes only the authenticated user's data and all sessions", async t => {
  const DB = await fixture(t);
  const response = await onRequestDelete(context(DB, {
    body: { password: PASSWORD, confirmation: "DELETE", user_id: "b", email: "b@example.invalid" }
  }));
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ok: true });
  assert.match(response.headers.get("set-cookie"), /mdt_session=;.*Max-Age=0/);
  assert.equal(response.headers.get("cache-control"), "no-store");
  assert.equal(rowCount(DB, "users", "WHERE id = ?", "a"), 0);
  assert.equal(rowCount(DB, "users", "WHERE id = ?", "b"), 1);
  for (const table of ["deals", "daily_tasks", "user_settings", "sessions", "analytics_events", "page_views"]) {
    assert.equal(rowCount(DB, table, "WHERE user_id = ?", "a"), 0, table);
    assert.equal(rowCount(DB, table, "WHERE user_id = ?", "b"), 1, table);
  }
  assert.equal(rowCount(DB, "security_events", "WHERE user_id = ? OR identifier IN (?,?)", "a", "a", "a@example.invalid"), 0);
  assert.equal(rowCount(DB, "security_events", "WHERE identifier = ?", "b@example.invalid"), 2);
  assert.equal(rowCount(DB, "security_events", "WHERE id = ?", "shared-ip-event"), 1);
  assert.equal(rowCount(DB, "account_lockouts", "WHERE identifier = ?", "a@example.invalid"), 0);
  assert.equal(rowCount(DB, "account_lockouts", "WHERE identifier = ?", "b@example.invalid"), 1);
  assert.equal(rowCount(DB, "account_lockouts", "WHERE scope = 'login_ip'"), 1);
  assert.equal((await onRequestDelete(context(DB))).status, 401, "retries never delete another account");
});

test("same-origin JSON browser deletion is accepted", async t => {
  const DB = await fixture(t);
  assert.equal((await onRequestDelete(context(DB, { headers: { origin: "https://ezdealtrack.com" } }))).status, 200);
});

test("deletion supports old databases without optional tasks or analytics tables", async t => {
  const DB = await fixture(t);
  DB.sqlite.exec("DROP TABLE daily_tasks; DROP TABLE analytics_events; DROP TABLE page_views;");
  assert.equal((await onRequestDelete(context(DB))).status, 200);
  assert.equal(rowCount(DB, "users"), 1);
  assert.equal(rowCount(DB, "deals"), 1);
});

test("a failure midway through deletion leaves the entire account intact", async t => {
  const DB = await fixture(t);
  DB.failBatchAt = 4;
  assert.equal((await onRequestDelete(context(DB))).status, 500);
  for (const table of ["users", "deals", "daily_tasks", "user_settings", "analytics_events", "page_views"]) {
    assert.equal(rowCount(DB, table), 2, table);
  }
  assert.equal(rowCount(DB, "sessions"), 3);
  assert.equal(rowCount(DB, "account_lockouts"), 3);
});
