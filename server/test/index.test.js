import { test } from "node:test";
import assert from "node:assert/strict";
import { handle, cleanBody, activeFromStatuses, appleJWT, safeEqual } from "../src/index.js";

function kv() {
  const m = new Map();
  return { m, get: async (k) => (m.has(k) ? m.get(k) : null), put: async (k, v) => { m.set(k, v); } };
}

async function makeEnv(overrides = {}) {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const der = Buffer.from(await crypto.subtle.exportKey("pkcs8", pair.privateKey)).toString("base64");
  return {
    env: {
      APP_TOKEN: "secret-token", ANTHROPIC_API_KEY: "sk-test", BUNDLE_ID: "com.kgeee.daily",
      ASC_KEY_ID: "KEY123", ASC_ISSUER_ID: "issuer", MODEL: "claude-haiku-4-5", MAX_TOKENS: "4096",
      DAILY_LIMIT: "2", ASC_PRIVATE_KEY: `-----BEGIN PRIVATE KEY-----\n${der}\n-----END PRIVATE KEY-----`,
      DAILY_KV: kv(), ...overrides,
    },
    publicKey: pair.publicKey,
  };
}

function fakeFetch({ prod = 404, sandbox = { data: [{ lastTransactions: [{ status: 1 }] }] } } = {}) {
  const calls = [];
  const fn = async (url, init) => {
    calls.push({ url: String(url), init });
    if (String(url).startsWith("https://api.storekit.itunes")) {
      return typeof prod === "number" ? new Response("{}", { status: prod }) : Response.json(prod);
    }
    if (String(url).startsWith("https://api.storekit-sandbox")) {
      return typeof sandbox === "number" ? new Response("{}", { status: sandbox }) : Response.json(sandbox);
    }
    return Response.json({ content: [{ type: "tool_use", input: { ok: true } }] });
  };
  fn.calls = calls;
  return fn;
}

function req(headers = {}, body = { messages: [{ role: "user", content: "hi" }], model: "claude-opus-5-5", max_tokens: 99999 }) {
  return new Request("https://daily.example.workers.dev/v1/messages", {
    method: "POST",
    headers: { "x-daily-app-token": "secret-token", "x-daily-transaction-id": "2000000123", ...headers },
    body: JSON.stringify(body),
  });
}

const now = () => Date.parse("2026-10-26T12:00:00Z");

test("rejects a missing or wrong app token", async () => {
  const { env } = await makeEnv();
  const res = await handle(req({ "x-daily-app-token": "nope" }), env, { fetch: fakeFetch(), now });
  assert.equal(res.status, 401);
  const body = await res.json();
  assert.equal(body.error.type, "daily");
});

test("needs a transaction id", async () => {
  const { env } = await makeEnv();
  const res = await handle(req({ "x-daily-transaction-id": "" }), env, { fetch: fakeFetch(), now });
  assert.equal(res.status, 402);
});

test("falls back to sandbox, forwards with the model and token cap pinned", async () => {
  const { env } = await makeEnv();
  const f = fakeFetch();
  const res = await handle(req(), env, { fetch: f, now });
  assert.equal(res.status, 200);
  const anthropic = f.calls.find((c) => c.url === "https://api.anthropic.com/v1/messages");
  assert.ok(anthropic);
  assert.equal(anthropic.init.headers["x-api-key"], "sk-test");
  const sent = JSON.parse(anthropic.init.body);
  assert.equal(sent.model, "claude-haiku-4-5");
  assert.equal(sent.max_tokens, 4096);
  assert.equal(env.DAILY_KV.m.get("sub:2000000123"), "1");
  assert.ok(f.calls[0].init.headers.authorization.startsWith("Bearer "));
});

test("an expired subscription gets 402 and is cached as inactive", async () => {
  const { env } = await makeEnv();
  const f = fakeFetch({ prod: { data: [{ lastTransactions: [{ status: 2 }] }] } });
  const res = await handle(req(), env, { fetch: f, now });
  assert.equal(res.status, 402);
  assert.equal(env.DAILY_KV.m.get("sub:2000000123"), "0");
  assert.ok(!f.calls.some((c) => c.url.includes("anthropic")));
});

test("uses the cache instead of asking Apple again", async () => {
  const { env } = await makeEnv();
  env.DAILY_KV.m.set("sub:2000000123", "1");
  const f = fakeFetch({ prod: 500 });
  const res = await handle(req(), env, { fetch: f, now });
  assert.equal(res.status, 200);
  assert.ok(!f.calls.some((c) => c.url.includes("storekit")));
});

test("daily limit", async () => {
  const { env } = await makeEnv();
  const f = fakeFetch();
  assert.equal((await handle(req(), env, { fetch: f, now })).status, 200);
  assert.equal((await handle(req(), env, { fetch: f, now })).status, 200);
  assert.equal((await handle(req(), env, { fetch: f, now })).status, 429);
  assert.equal(env.DAILY_KV.m.get("use:2000000123:2026-10-26"), "2");
});

test("Apple errors are 502, not a free pass", async () => {
  const { env } = await makeEnv();
  const res = await handle(req(), env, { fetch: fakeFetch({ prod: 500 }), now });
  assert.equal(res.status, 502);
});

test("other paths and methods", async () => {
  const { env } = await makeEnv();
  const deps = { fetch: fakeFetch(), now };
  assert.equal((await handle(new Request("https://x.dev/health"), env, deps)).status, 200);
  assert.equal((await handle(new Request("https://x.dev/other", { method: "POST" }), env, deps)).status, 404);
  assert.equal((await handle(new Request("https://x.dev/v1/messages"), env, deps)).status, 405);
});

test("cleanBody keeps only known fields", () => {
  const out = cleanBody({ messages: [{ role: "user", content: "x" }], stream: true, metadata: { a: 1 }, max_tokens: 100 },
    { MODEL: "m", MAX_TOKENS: "4096" });
  assert.deepEqual(Object.keys(out).sort(), ["max_tokens", "messages", "model"]);
  assert.equal(out.max_tokens, 100);
  assert.equal(cleanBody({ messages: [] }, {}), null);
  assert.equal(cleanBody(null, {}), null);
});

test("subscription statuses", () => {
  assert.equal(activeFromStatuses({ data: [{ lastTransactions: [{ status: 4 }] }] }), true);
  assert.equal(activeFromStatuses({ data: [{ lastTransactions: [{ status: 3 }, { status: 5 }] }] }), false);
  assert.equal(activeFromStatuses({}), false);
});

test("JWT is ES256 and verifies", async () => {
  const { env, publicKey } = await makeEnv();
  const token = await appleJWT(env, now());
  const [h, p, s] = token.split(".");
  const header = JSON.parse(Buffer.from(h, "base64url").toString());
  const payload = JSON.parse(Buffer.from(p, "base64url").toString());
  assert.deepEqual(header, { alg: "ES256", kid: "KEY123", typ: "JWT" });
  assert.equal(payload.aud, "appstoreconnect-v1");
  assert.equal(payload.bid, "com.kgeee.daily");
  assert.equal(payload.exp - payload.iat, 1200);
  const ok = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, publicKey,
    Buffer.from(s, "base64url"), new TextEncoder().encode(`${h}.${p}`));
  assert.ok(ok);
});

test("safeEqual", () => {
  assert.ok(safeEqual("abc", "abc"));
  assert.ok(!safeEqual("abc", "abd"));
  assert.ok(!safeEqual("abc", "ab"));
});
