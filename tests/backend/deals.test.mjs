import test, { before, after, mock } from "node:test";
import assert from "node:assert/strict";
import { onRequestPost, onRequestPut } from "../../functions/api/deals.js";
import { context, fixture, VERSION } from "./d1.mjs";

before(() => mock.method(console, "error", () => {}));
after(() => mock.restoreAll());

const draft = (overrides = {}) => ({
  id: "deal-a", saleDate: "2026-11-01", customerName: "Updated Sample Customer", stockNumber: "SAMPLE1",
  vehicleType: "New", insurance: true, gas: false, registration: false, inspectionSticker: false,
  detail: false, delivered: false, paid: false, deliveryDate: "", status: "Pending Delivery", notes: "Fictional test",
  ...overrides
});
const update = (DB, body) => onRequestPut(context(DB, { path: "/api/deals", method: "PUT", body }));

test("guarded deal update stores the whole draft and returns its new version", async t => {
  const DB = await fixture(t);
  const response = await update(DB, draft({ expectedUpdatedAt: VERSION }));
  assert.equal(response.status, 200);
  const body = await response.json();
  const row = DB.sqlite.prepare("SELECT * FROM deals WHERE id = ?").get("deal-a");
  assert.equal(row.customer_name, "Updated Sample Customer");
  assert.equal(row.insurance, 1);
  assert.equal(row.updated_at, body.updatedAt);
  assert.notEqual(body.updatedAt, VERSION);
});

test("a stale draft cannot overwrite a newer website or app edit", async t => {
  const DB = await fixture(t);
  DB.sqlite.prepare("UPDATE deals SET customer_name = ?, updated_at = ? WHERE id = ?")
    .run("Newer website edit", "2026-11-02T12:00:00.000Z", "deal-a");
  const response = await update(DB, draft({ expectedUpdatedAt: VERSION }));
  assert.equal(response.status, 409);
  assert.equal(DB.sqlite.prepare("SELECT customer_name FROM deals WHERE id = ?").get("deal-a").customer_name, "Newer website edit");
});

test("reusing a saved version produces a conflict, including same-time writes", async t => {
  const DB = await fixture(t);
  const futureVersion = new Date(Date.now() + 60000).toISOString();
  DB.sqlite.prepare("UPDATE deals SET updated_at = ? WHERE id = ?").run(futureVersion, "deal-a");
  const body = draft({ expectedUpdatedAt: futureVersion });
  const first = await update(DB, body);
  assert.equal(first.status, 200);
  assert.equal(Date.parse((await first.json()).updatedAt), Date.parse(futureVersion) + 1);
  assert.equal((await update(DB, body)).status, 409);
});

test("guarded updates cannot access another user's deal or reveal its existence", async t => {
  const DB = await fixture(t);
  assert.equal((await update(DB, draft({ id: "deal-b", expectedUpdatedAt: VERSION }))).status, 404);
  assert.equal((await update(DB, draft({ id: "unknown", expectedUpdatedAt: VERSION }))).status, 404);
  assert.equal(DB.sqlite.prepare("SELECT customer_name FROM deals WHERE id = ?").get("deal-b").customer_name, "Sample Customer b");
});

test("legacy rows with no timestamp accept an empty expected version", async t => {
  const DB = await fixture(t);
  DB.sqlite.prepare("UPDATE deals SET updated_at = NULL WHERE id = ?").run("deal-a");
  assert.equal((await update(DB, draft({ expectedUpdatedAt: "" }))).status, 200);
});

test("website updates without a version retain their existing behavior", async t => {
  const DB = await fixture(t);
  assert.equal((await update(DB, draft())).status, 200);
  assert.equal((await update(DB, draft({ id: "missing" }))).status, 200);
});

test("invalid version values are rejected before changing the deal", async t => {
  const DB = await fixture(t);
  for (const expectedUpdatedAt of [null, 5, [], "x".repeat(65)]) {
    assert.equal((await update(DB, draft({ expectedUpdatedAt }))).status, 400);
  }
  assert.equal(DB.sqlite.prepare("SELECT updated_at FROM deals WHERE id = ?").get("deal-a").updated_at, VERSION);
});

test("new deals return the saved version for immediate native editing", async t => {
  const DB = await fixture(t);
  const response = await onRequestPost(context(DB, { path: "/api/deals", method: "POST", body: draft({ id: "new-deal" }) }));
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.updatedAt, body.deal.updated_at);
  assert.equal(body.updatedAt, DB.sqlite.prepare("SELECT updated_at FROM deals WHERE id = ?").get("new-deal").updated_at);
});
