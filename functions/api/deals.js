import {
  json,
  readJson,
  requireUser,
  normalizeDeal,
  dealRowToClient,
  withErrorHandling,
  apiError,
  applyRateLimit,
  clientIp,
  recordAnalyticsEvent
} from "./_utils.js";

export async function onRequestGet(context) {
  return withErrorHandling(context, async () => {
    const { user, response } = await requireUser(context);
    if (response) return response;

    const result = await context.env.DB.prepare(
      "SELECT * FROM deals WHERE user_id = ? ORDER BY sale_date DESC, created_at DESC"
    ).bind(user.id).all();

    return json({ deals: (result.results || []).map(dealRowToClient) });
  });
}

export async function onRequestPost(context) {
  return withErrorHandling(context, async () => {
    const { user, response } = await requireUser(context);
    if (response) return response;

    await applyRateLimit(context, {
      action: "deal_write_user",
      identifier: user.id,
      max: 120,
      windowMinutes: 15,
      message: "Too many deal updates. Please wait and try again.",
      userId: user.id
    });

    await applyRateLimit(context, {
      action: "deal_write_ip",
      identifier: clientIp(context.request),
      max: 200,
      windowMinutes: 15,
      message: "Too many deal updates. Please wait and try again.",
      userId: user.id
    });

    const body = await readJson(context.request, 25000);
    const deal = normalizeDeal(body, user.id);

    await context.env.DB.prepare(
      `INSERT INTO deals (
        id, user_id, sale_date, stock_number, vehicle_type, customer_name,
        insurance, gas, registration, inspection_sticker, detail, delivered, paid,
        delivery_date, status, notes, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    ).bind(
      deal.id, deal.user_id, deal.sale_date, deal.stock_number, deal.vehicle_type, deal.customer_name,
      deal.insurance, deal.gas, deal.registration, deal.inspection_sticker, deal.detail, deal.delivered, deal.paid,
      deal.delivery_date, deal.status, deal.notes, deal.updated_at
    ).run();

    await recordAnalyticsEvent(context, "deal_created", user.id, deal.id);
    return json({ ok: true, deal, updatedAt: deal.updated_at });
  });
}

export async function onRequestPut(context) {
  return withErrorHandling(context, async () => {
    const { user, response } = await requireUser(context);
    if (response) return response;

    await applyRateLimit(context, {
      action: "deal_write_user",
      identifier: user.id,
      max: 120,
      windowMinutes: 15,
      message: "Too many deal updates. Please wait and try again.",
      userId: user.id
    });

    const body = await readJson(context.request, 25000);
    if (!body.id) return json({ error: "Missing deal ID." }, 400);

    const deal = normalizeDeal(body, user.id);
    // Native clients can protect a draft from changes made on another device.
    // Existing website clients omit this field and keep their current behavior.
    const checkVersion = Object.prototype.hasOwnProperty.call(body, "expectedUpdatedAt");
    if (checkVersion && (typeof body.expectedUpdatedAt !== "string" || body.expectedUpdatedAt.length > 64)) {
      throw apiError("Invalid deal version. Refresh this deal and try again.", 400);
    }
    if (checkVersion) {
      const previousTime = Date.parse(body.expectedUpdatedAt);
      if (Number.isFinite(previousTime) && previousTime >= Date.parse(deal.updated_at)) {
        deal.updated_at = new Date(previousTime + 1).toISOString();
      }
    }

    const values = [
      deal.sale_date, deal.stock_number, deal.vehicle_type, deal.customer_name,
      deal.insurance, deal.gas, deal.registration, deal.inspection_sticker, deal.detail,
      deal.delivered, deal.paid, deal.delivery_date, deal.status, deal.notes, deal.updated_at,
      deal.id, user.id
    ];
    if (checkVersion) values.push(body.expectedUpdatedAt);

    const result = await context.env.DB.prepare(
      `UPDATE deals
       SET sale_date = ?, stock_number = ?, vehicle_type = ?, customer_name = ?,
           insurance = ?, gas = ?, registration = ?, inspection_sticker = ?, detail = ?,
           delivered = ?, paid = ?, delivery_date = ?, status = ?, notes = ?, updated_at = ?
       WHERE id = ? AND user_id = ?${checkVersion ? " AND COALESCE(updated_at, '') = ?" : ""}`
    ).bind(...values).run();

    if (checkVersion && Number(result.meta?.changes || 0) === 0) {
      const existing = await context.env.DB.prepare(
        "SELECT id FROM deals WHERE id = ? AND user_id = ?"
      ).bind(deal.id, user.id).first();
      if (!existing) throw apiError("Deal not found.", 404);
      throw apiError("This deal changed on another device. Refresh it before saving again.", 409);
    }

    await recordAnalyticsEvent(context, "deal_updated", user.id, deal.id);
    return json({ ok: true, updatedAt: deal.updated_at });
  });
}

export async function onRequestDelete(context) {
  return withErrorHandling(context, async () => {
    const { user, response } = await requireUser(context);
    if (response) return response;

    await applyRateLimit(context, {
      action: "deal_delete_user",
      identifier: user.id,
      max: 60,
      windowMinutes: 15,
      message: "Too many delete attempts. Please wait and try again.",
      userId: user.id
    });

    const url = new URL(context.request.url);
    const id = String(url.searchParams.get("id") || "").trim();
    if (!id || id.length > 80) return json({ error: "Missing deal ID." }, 400);

    await context.env.DB.prepare("DELETE FROM deals WHERE id = ? AND user_id = ?").bind(id, user.id).run();
    await recordAnalyticsEvent(context, "deal_deleted", user.id, id);
    return json({ ok: true });
  });
}
