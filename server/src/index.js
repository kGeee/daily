// Daily's Claude proxy (Cloudflare Worker).
//
// The app sends Anthropic Messages requests here instead of to api.anthropic.com, so the Anthropic key
// never ships in the app. Each request must carry:
//   x-daily-app-token       the shared token baked into the app (stops casual abuse of the URL)
//   x-daily-transaction-id  the subscriber's StoreKit original transaction id
// The id is checked with the App Store Server API (production, then sandbox for TestFlight), cached in
// KV, and each subscriber gets DAILY_LIMIT requests a day. The model and max_tokens are fixed here.

const ANTHROPIC_URL = "https://api.anthropic.com/v1/messages";
const APPLE_HOSTS = {
  production: "https://api.storekit.itunes.apple.com",
  sandbox: "https://api.storekit-sandbox.itunes.apple.com",
};
const ALLOWED_FIELDS = ["system", "messages", "tools", "tool_choice", "temperature", "max_tokens"];
const MAX_BODY_BYTES = 8 * 1024 * 1024;

export default {
  async fetch(request, env, ctx) {
    return handle(request, env, { fetch: (...args) => fetch(...args), now: () => Date.now() });
  },
};

export async function handle(request, env, deps) {
  const url = new URL(request.url);
  if (url.pathname === "/health") return json(200, { ok: true });
  if (url.pathname !== "/v1/messages") return json(404, { error: "Not found" });
  if (request.method !== "POST") return json(405, { error: "Use POST" });

  if (!env.APP_TOKEN || !safeEqual(request.headers.get("x-daily-app-token") || "", env.APP_TOKEN)) {
    return json(401, { error: "This app can't use the Daily server." });
  }
  const txid = request.headers.get("x-daily-transaction-id") || "";
  if (!/^\d{1,32}$/.test(txid)) {
    return json(402, { error: "Daily Pro is needed for AI features. Try Restore Purchases in Settings." });
  }

  const length = Number(request.headers.get("content-length") || 0);
  if (length > MAX_BODY_BYTES) return json(413, { error: "That request is too large." });

  let active;
  try {
    active = await isSubscribed(txid, env, deps);
  } catch (e) {
    return json(502, { error: "Couldn't check your subscription with Apple. Try again." });
  }
  if (!active) {
    return json(402, { error: "Your Daily Pro subscription isn't active. Try Restore Purchases in Settings." });
  }

  const limit = Number(env.DAILY_LIMIT || 200);
  const day = new Date(deps.now()).toISOString().slice(0, 10);
  const usageKey = `use:${txid}:${day}`;
  const used = Number((await env.DAILY_KV.get(usageKey)) || 0);
  if (used >= limit) {
    return json(429, { error: "You've hit today's AI limit. It resets at midnight UTC." });
  }

  let body;
  try {
    const text = await request.text();
    if (text.length > MAX_BODY_BYTES) return json(413, { error: "That request is too large." });
    body = JSON.parse(text);
  } catch {
    return json(400, { error: "Bad request." });
  }
  const forwarded = cleanBody(body, env);
  if (!forwarded) return json(400, { error: "Bad request." });

  await env.DAILY_KV.put(usageKey, String(used + 1), { expirationTtl: 60 * 60 * 48 });

  const upstream = await deps.fetch(ANTHROPIC_URL, {
    method: "POST",
    headers: {
      "x-api-key": env.ANTHROPIC_API_KEY,
      "anthropic-version": "2023-06-01",
      "content-type": "application/json",
    },
    body: JSON.stringify(forwarded),
  });
  return new Response(upstream.body, {
    status: upstream.status,
    headers: { "content-type": upstream.headers.get("content-type") || "application/json" },
  });
}

/// Keeps only the fields the app uses, and pins the model and token cap.
export function cleanBody(body, env) {
  if (!body || typeof body !== "object" || !Array.isArray(body.messages) || body.messages.length === 0) return null;
  const out = {};
  for (const key of ALLOWED_FIELDS) if (key in body) out[key] = body[key];
  const cap = Number(env.MAX_TOKENS || 4096);
  const asked = Number(out.max_tokens) || cap;
  out.max_tokens = Math.max(1, Math.min(asked, cap));
  out.model = env.MODEL || "claude-haiku-4-5";
  return out;
}

// MARK: App Store

export async function isSubscribed(txid, env, deps) {
  const cacheKey = `sub:${txid}`;
  const cached = await env.DAILY_KV.get(cacheKey);
  if (cached === "1") return true;
  if (cached === "0") return false;

  const token = await appleJWT(env, deps.now());
  let status = null;
  for (const host of [APPLE_HOSTS.production, APPLE_HOSTS.sandbox]) {
    const res = await deps.fetch(`${host}/inApps/v1/subscriptions/${txid}`, {
      headers: { authorization: `Bearer ${token}` },
    });
    if (res.status === 404) continue; // not in this environment; TestFlight purchases live in sandbox
    if (!res.ok) throw new Error(`Apple ${res.status}`);
    status = activeFromStatuses(await res.json());
    break;
  }
  const active = status === true;
  await env.DAILY_KV.put(cacheKey, active ? "1" : "0", { expirationTtl: active ? 60 * 60 : 60 * 5 });
  return active;
}

/// App Store Server API "Get All Subscription Statuses": 1 = active, 4 = billing grace period.
export function activeFromStatuses(payload) {
  for (const group of payload?.data || []) {
    for (const last of group.lastTransactions || []) {
      if (last.status === 1 || last.status === 4) return true;
    }
  }
  return false;
}

export async function appleJWT(env, nowMs) {
  const header = { alg: "ES256", kid: env.ASC_KEY_ID, typ: "JWT" };
  const iat = Math.floor(nowMs / 1000);
  const payload = { iss: env.ASC_ISSUER_ID, iat, exp: iat + 20 * 60, aud: "appstoreconnect-v1", bid: env.BUNDLE_ID };
  const input = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(payload))}`;
  const key = await crypto.subtle.importKey("pkcs8", pemToDer(env.ASC_PRIVATE_KEY), { name: "ECDSA", namedCurve: "P-256" },
    false, ["sign"]);
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(input));
  return `${input}.${b64url(new Uint8Array(sig))}`;
}

// MARK: Helpers

function pemToDer(pem) {
  const base64 = String(pem || "").replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const raw = atob(base64);
  const bytes = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
  return bytes.buffer;
}

function b64url(input) {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function safeEqual(a, b) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function json(status, obj) {
  const body = obj.error ? { type: "error", error: { type: "daily", message: obj.error } } : obj;
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}
