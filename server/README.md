# Daily AI server

A Cloudflare Worker that calls Claude for Daily Pro subscribers, so the Anthropic key never ships in the app.

The app posts Anthropic Messages requests to `https://<worker>/v1/messages` with two headers:
`x-daily-app-token` (shared token) and `x-daily-transaction-id` (StoreKit original transaction id).
The Worker checks the subscription with the App Store Server API (production first, then sandbox for
TestFlight), caches the answer in KV (1 h active / 5 min not), allows `DAILY_LIMIT` requests per
subscriber per UTC day, pins the model to `MODEL` and caps `max_tokens`, then forwards to Anthropic.

## Deploy (once)

1. `cd server && npm i -D wrangler && npx wrangler login`
2. `npx wrangler kv namespace create DAILY_KV` and paste the id into `wrangler.toml`.
3. In App Store Connect → Users and Access → Integrations → **In-App Purchase**, generate a key. Note the
   key id and issuer id and download the `.p8`.
4. In the Anthropic Console, create a workspace with a monthly spend limit and an API key in it.
5. Set the secrets:
   ```
   npx wrangler secret put ANTHROPIC_API_KEY
   npx wrangler secret put APP_TOKEN          # e.g. output of: openssl rand -hex 32
   npx wrangler secret put ASC_KEY_ID
   npx wrangler secret put ASC_ISSUER_ID
   npx wrangler secret put ASC_PRIVATE_KEY    # paste the whole .p8, including BEGIN/END lines
   ```
6. `npx wrangler deploy` and note the URL (e.g. `https://daily-ai.<you>.workers.dev`).
7. In the app repo, create `Daily/Secrets/AIProxy.txt` (gitignored):
   ```
   https://daily-ai.<you>.workers.dev
   <the APP_TOKEN value>
   ```
   With that file present, Pro users' AI requests go through the Worker. Without it, builds fall back to the
   TestFlight tester key (`TesterKey.txt`) if there is one. Don't ship `TesterKey.txt` to the App Store.

Check it: `curl https://daily-ai.<you>.workers.dev/health` → `{"ok":true}`.

## Test

`npm test` (Node 22; Apple and Anthropic are mocked).
