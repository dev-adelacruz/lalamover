# Lalamover: Design

Status: Approved · Last updated: 2026-11-22

This says how we build what `docs/prd.md` asks for. Requirements stay there. Open
questions go in the PRD's list.

## 1. Overview

A pure-Ruby gem. A `Lalamover::Client` holds config and a Faraday connection that
signs every request. Each public method maps to one Lalamove v3 endpoint: it
validates input, asks the connection to make the signed call, and returns a typed
result or raises a typed error. A separate `Lalamover::Webhook` verifier checks
inbound callbacks. An optional Rails layer, loaded only via a Railtie when Rails
is present, adds a config block, a default client, a generator, and a webhook
controller concern. The gem holds no state between calls.

## 2. Tech stack

- **Ruby** — developed on 3.4.7 to match the consumer apps (Kalikaya and Bliss
  both run 3.4.7); gem floor `required_ruby_version >= 3.2` so slightly older apps
  can adopt it; CI tests 3.2, 3.4, and 4.0 for forward-compat. Nothing here needs
  4.0-only syntax, so building on 4.0 would only risk shipping code the consumers
  can't run.
- **`faraday`** — HTTP with swappable adapters and middleware; `net/http` adapter
  by default. One near-universal dependency.
- **Ruby stdlib `openssl` / `securerandom`** — HMAC-SHA256 signing and nonces; no
  extra crypto dependency.
- **`rspec` + WebMock/VCR** — unit tests and recorded sandbox interactions.
- **RuboCop** — lint and style.
- **`rails`** — development/test dependency only, to test the Rails layer. The
  core gemspec must not depend on Rails.
Starts empty via `bundle gem lalamover`.

## 3. Components

- **Configuration** — holds key, secret, market, env; picks the host; defaults to
  sandbox; rejects an unknown env rather than assuming production; fails fast on a
  missing secret. Must not log secret values.
- **Signing module** — builds the string to sign and the HMAC per request.
  Isolated and unit-tested with pinned fixtures so a Lalamove change touches one file.
- **Client / connection** — one public method per endpoint; attaches signed
  headers via Faraday middleware; parses JSON; maps 4xx/5xx and network failures
  to typed errors. Does not auto-retry `create_order`. Persists nothing.
- **Value objects** — lightweight request/response shapes (quotation, order,
  driver, city). Thin wrappers over parsed JSON; no ORM, no persistence.
- **Webhook verifier** — verifies an inbound callback's signature against the
  secret and returns a parsed, trusted event; rejects tampered or unsigned bodies.
- **Rails layer (optional)** — Railtie-gated. Install generator, `configure`
  block, thread-safe default client, credentials/ENV wiring, webhook controller
  concern (reuses the verifier), and logging via `Rails.logger` +
  `ActiveSupport::Notifications`. Loads no code when Rails is absent.

## 4. Data model

No persistent datastore. Stateless. In memory only, for the life of a call: the
loaded config (host, market, credentials), the Faraday connection, and value
objects for the request/response. The idempotency key for `create_order` is
**required**, supplied by the caller, and passed through to Lalamove (mechanism
per the PRD open question); the gem validates its presence before sending and
stores no keys. Recipient data (name, address, phone) exists
only during the call that forwards it and is never stored or logged.

## 5. Interfaces

**Public methods (11), each wrapping one v3 endpoint:**

| Method | Endpoint |
| --- | --- |
| `create_quotation` | POST `/v3/quotations` |
| `get_quotation` | GET `/v3/quotations/{id}` |
| `create_order` | POST `/v3/orders` |
| `get_order` | GET `/v3/orders/{id}` |
| `edit_order` | PATCH `/v3/orders/{id}` |
| `cancel_order` | DELETE `/v3/orders/{id}` |
| `get_driver` | GET `/v3/orders/{orderId}/drivers/{id}` |
| `change_driver` | DELETE `/v3/orders/{orderId}/drivers/{driverId}` |
| `add_priority_fee` | POST `/v3/orders/{orderId}/priority-fee` |
| `get_city_info` | GET `/v3/cities` |
| `set_webhook` | PATCH `/v3/webhook` |

**Plus:** `Lalamover::Webhook.verify(body:, signature:, secret:)` for inbound
callbacks (not an endpoint; a local verification helper).
**Outbound:** signed HTTPS calls to the Lalamove v3 host (sandbox or production).
**Rails:** `Lalamover.configure`, `rails g lalamover:install`, and a webhook
controller concern — all optional, Railtie-gated.

## 6. Key flows

- **Request signing.** For each call, compose the string to sign as
  `TIMESTAMP\r\nMETHOD\r\nPATH\r\n\r\nBODY`; HMAC-SHA256 it with the API secret in
  lowercase hex; send `Authorization: hmac {KEY}:{TIMESTAMP}:{SIGNATURE}`, plus
  `Market` and a unique `Request-ID` nonce. Unit tests pin the signature for known
  inputs so a regression is caught locally.
- **Quote → order → cancel.** `create_quotation` returns a quotation id;
  `create_order` consumes that id plus recipient info and an idempotency key and
  returns an order id; `get_order` tracks it; `cancel_order` ends it if within
  policy. Each step surfaces Lalamove's error if a prior artifact expired.
- **Idempotent order placement.** `create_order` requires a caller-supplied
  idempotency key and never auto-retries on timeout; a deliberate retry carrying
  the same key is recognized rather than creating a second delivery. Exact native
  mechanism confirmed in M3.
- **Inbound webhook.** The host app routes the callback to the verifier (or the
  Rails concern), which recomputes the signature over the raw body and rejects any
  mismatch before the app acts on the event.

## 7. User interface

Not needed: no UI. The only human-facing surface is method names, documentation,
and error messages, which must be clear and name the money/dispatch methods as such.

## 8. Security

- **Secrets, by name only:** `LALAMOVE_API_KEY`, `LALAMOVE_API_SECRET`. They come
  from the host app's config/credentials or the environment, never the repo. For
  local testing they live in `.env`, which `.gitignore` covers.
- **Config, not secret:** `LALAMOVE_MARKET`, `LALAMOVE_ENV`.
- Never log secret values, full signatures, or recipient phone numbers.
- Sandbox is the default host; production requires an explicit, validated
  `LALAMOVE_ENV=production` / `env: :production`. An unknown value is rejected.
- Input validation before any outbound call.
- Inbound webhooks are verified before the host app trusts them (F10).

## 9. Errors and operations

A typed error hierarchy under `Lalamover::Error`: `ConfigurationError`,
`ClientError` (4xx, carries status + body), `ServerError` (5xx), and
`TransportError` (timeouts, non-JSON). No silent nils. One optional retry on
idempotent reads only; never on `create_order`. No persistent logs by default; if
debug logging is enabled it redacts secrets, signatures, and phone numbers. No
datastore to back up.

## 10. Testing

- **Signing module:** unit tests pin signatures for known inputs.
- **Config/errors:** unit tests for sandbox default, rejection of an unknown env,
  missing-secret failure, and the error hierarchy.
- **Methods:** unit tests with HTTP mocked (WebMock); recorded sandbox
  interactions (VCR) for the happy paths; input-validation tests per method.
- **Idempotency:** a test proves the gem requires a non-empty idempotency key
  before any request fires and never auto-retries a `create_order` POST; whether
  Lalamove's own backend deduplicates a replay with the same key is unconfirmed
  (see §12) and not something the gem can test.
- **Webhook verifier:** tests for a valid payload, a tampered body, and a missing
  signature.
- **Rails layer:** tested in a sample app; a separate plain-Ruby context asserts
  `require "lalamover"` loads no Rails.
- **Manual milestone check:** with real sandbox creds, run quote → order → track →
  cancel from a plain Ruby script and confirm each method returns expected data.

## 11. Hosting and releases

Not a hosted service — a library required into host apps. "Release" is a tagged
commit on `main` plus a built `.gem`; distribution is **private via GitHub source**
(`gem "lalamover", git: "..."`), not public RubyGems. The agent who opened a PR merges it once it's tested and reviewed.

**Where agents work:** your cloud computer. What they need there:

- **Ruby 3.4.7**, pinned via `.ruby-version` (Agency builds the Ruby the
  `.ruby-version` names on the cloud). CI additionally runs 3.2 and 4.0.
- **Package site:** `rubygems.org` for `bundle install`.
- **Secrets**, set by the owner in the project Environment (names only):
  `LALAMOVE_API_KEY`, `LALAMOVE_API_SECRET`. Plus config `LALAMOVE_MARKET`,
  `LALAMOVE_ENV`. Agents use the sandbox values for testing.

## 12. Decisions

| Date | Decision | Why |
| --- | --- | --- |
| 2026-11-22 | A gem, not an in-app service object | The owner wants it reused across Ruby/Rails apps; a gem gives versioning and a clean test boundary. |
| 2026-11-22 | Build our own, not adopt `dyesiboy/lalamove` | The one existing gem is abandoned, undocumented, and would hold the API secret; we only trust reviewed code. |
| 2026-11-22 | Pure-Ruby core + Railtie-gated Rails layer | "Ruby/Rails apps" means non-Rails apps must work; Rails is sugar, loaded only when present. |
| 2026-11-22 | Develop on 3.4.7, floor 3.2, CI 3.2/3.4/4.0 | Consumers (Kalikaya, Bliss) run 3.4.7; building on 4.0 would risk shipping code they can't run. Floor 3.2 keeps headroom; CI proves 4.0 forward-compat. |
| 2026-11-22 | Faraday for HTTP | Swappable adapters + middleware for header signing; near-universal, low conflict risk. |
| 2026-11-22 | `create_order` requires an idempotency key; no auto-retry on order POST | A retried POST must never dispatch two real deliveries; requiring the key means the guard can't be forgotten. |
| 2026-11-22 | Private via GitHub source | Internal tooling; no gem server to run; publishable publicly later. |
| 2026-11-22 | Stateless, no datastore | It is a signing client; persisting recipient data would add privacy risk for no benefit. |
| 2026-11-22 | Agents merge their own PRs once tested and reviewed, not the owner | owner wants less back-and-forth; QA/review still gate the merge, just the merge button moves. |
| 2026-11-22 | Hosts: sandbox `https://rest.sandbox.lalamove.com`, production `https://rest.lalamove.com` | M2 needed concrete hosts; Lalamove's documented v3 REST endpoints, sandbox as the default. |
| 2026-11-22 | Added `ValidationError` under `Error`, alongside the §9 hierarchy | F11 requires a pre-flight error naming a missing field; it is distinct from the config/HTTP errors in §9. |
| 2026-11-22 | Signing reads the already-serialized body via Faraday middleware | The signature must cover exactly the bytes sent; a middleware signing `env.request_body` can't drift from the payload. |
| 2026-11-22 | `create_order` sends the idempotency key as an `idempotencyKey` body field — **provisional** | Lalamove's native idempotency mechanism (field name, or an HTTP header) is unconfirmed (PRD §12). Placement is flagged provisional in code and README and must be re-checked against Lalamove's spec; the "required, never auto-retried" contract holds regardless. |
| 2026-11-22 | A successful response with an empty body returns `nil`, not a parse error | `cancel_order`/`change_driver` DELETEs may return 200/204 with no body; parsing an empty body would have raised a spurious `TransportError`. |
| 2026-11-22 | `change_driver` reason and `add_priority_fee` amount passed through; wait/acceptance limits left to Lalamove | We don't know Lalamove's exact wait window or acceptance state, so enforcing them client-side would guess; Lalamove's own refusal is surfaced as a typed `ClientError`. |
| 2026-11-22 | `Lalamover.configure`/`.client` live in the pure-Ruby core; the Railtie only wires logging and the generator | The default client is useful in plain Ruby too; keeping it out of the Rails layer keeps the Railtie thin and the core free of Rails. |
| 2026-11-22 | Dev/test dependency is `railties`, not full `rails` | `railties` provides `Rails::Railtie`, `Rails::Generators`, and `ActiveSupport::Notifications` — all the Rails layer needs — at a far smaller footprint. The core gemspec still never depends on Rails. |
| 2026-11-22 | Requests emit an `ActiveSupport::Notifications` event carrying only method + path | Lets a Rails host log via `Rails.logger` without the gem ever logging secrets, signatures, bodies, or phone numbers; a no-op when ActiveSupport is absent. |
