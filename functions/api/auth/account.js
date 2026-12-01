import {
  apiError,
  applyRateLimit,
  clearSessionCookie,
  json,
  normalizeEmail,
  requireUser,
  verifyPassword,
  withErrorHandling
} from "../_utils.js";

const MAX_BODY_BYTES = 4096;

// Unlike a Content-Length-only check, this also bounds chunked/native requests.
async function deletionBody(request) {
  const type = (request.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
  if (type !== "application/json") throw apiError("Use a JSON request.", 415);

  const origin = request.headers.get("origin");
  if (origin && origin !== new URL(request.url).origin) {
    throw apiError("This request must come from ezDealTrack.", 403);
  }
  if (request.headers.get("sec-fetch-site") === "cross-site") {
    throw apiError("This request must come from ezDealTrack.", 403);
  }
  if (Number(request.headers.get("content-length") || 0) > MAX_BODY_BYTES) {
    throw apiError("Request is too large.", 413);
  }
  if (!request.body) throw apiError("A password and deletion confirmation are required.", 400);

  const reader = request.body.getReader();
  const chunks = [];
  let size = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > MAX_BODY_BYTES) {
        await reader.cancel();
        throw apiError("Request is too large.", 413);
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }

  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  let body;
  try {
    body = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  } catch {
    throw apiError("Enter a valid deletion request.", 400);
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw apiError("Enter a valid deletion request.", 400);
  }
  return body;
}

export async function onRequestDelete(context) {
  return withErrorHandling(context, async () => {
    const body = await deletionBody(context.request);
    const { user, response } = await requireUser(context);
    if (response) return response;

    if (body.confirmation !== "DELETE") {
      throw apiError("Confirm that you want to permanently delete your account.", 400);
    }
    if (typeof body.password !== "string" || !body.password || body.password.length > 128) {
      throw apiError("Enter your current password.", 400);
    }

    await applyRateLimit(context, {
      action: "account_delete_attempt_user",
      identifier: user.id,
      max: 5,
      windowMinutes: 15,
      message: "Too many deletion attempts. Please wait 15 minutes and try again.",
      userId: user.id
    });

    const account = await context.env.DB.prepare(
      "SELECT password_hash FROM users WHERE id = ?"
    ).bind(user.id).first();
    if (!account || !(await verifyPassword(body.password, account.password_hash))) {
      // A wrong confirmation password does not invalidate an otherwise valid session.
      throw apiError("Your current password is incorrect.", 403);
    }

    // Older deployments may not yet have tasks or analytics. Table names come
    // only from this fixed allowlist, never from client input.
    const tableNames = [
      "deals", "daily_tasks", "user_settings", "sessions", "analytics_events",
      "page_views", "security_events", "account_lockouts", "users"
    ];
    const tableResult = await context.env.DB.prepare(
      `SELECT name FROM sqlite_master WHERE type = 'table' AND name IN (${tableNames.map(() => "?").join(",")})`
    ).bind(...tableNames).all();
    const available = new Set((tableResult.results || []).map(row => row.name));
    const statements = [];
    for (const table of ["deals", "daily_tasks", "user_settings", "sessions", "analytics_events", "page_views"]) {
      if (available.has(table)) {
        statements.push(context.env.DB.prepare(`DELETE FROM ${table} WHERE user_id = ?`).bind(user.id));
      }
    }

    const email = normalizeEmail(user.email);
    if (available.has("security_events")) {
      statements.push(context.env.DB.prepare(
        "DELETE FROM security_events WHERE user_id = ? OR identifier = ? OR identifier = ?"
      ).bind(user.id, user.id, email));
    }
    if (available.has("account_lockouts")) {
      // An IP can be shared by a dealership; do not erase shared IP protections.
      statements.push(context.env.DB.prepare(
        "DELETE FROM account_lockouts WHERE scope = 'login_email' AND identifier = ?"
      ).bind(email));
    }
    statements.push(context.env.DB.prepare("DELETE FROM users WHERE id = ?").bind(user.id));

    // D1 batches run transactionally: a failed statement rolls everything back.
    // Do not append analytics after deletion, which would retain a deleted identity.
    await context.env.DB.batch(statements);
    return json({ ok: true }, 200, { "Set-Cookie": clearSessionCookie() });
  });
}
