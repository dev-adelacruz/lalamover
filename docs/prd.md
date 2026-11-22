# Lalamover: PRD

Status: Approved · Last updated: 2026-11-22

## 1. Summary

A reusable Ruby gem that wraps the Lalamove v3 delivery API, so any Ruby or Rails
app can price, place, track, and cancel deliveries without hand-rolling HMAC
request signing or re-implementing webhook verification. A pure-Ruby core with an
optional Rails layer. Kalikaya is the first consumer; Bliss is a likely second.

## 2. Problem

Every Ruby/Rails app that integrates Lalamove must build an HMAC-SHA256 signature
for every v3 call, attach the right headers, map Lalamove's errors, guard against
double-booking a real delivery on a retry, and verify inbound webhooks before
trusting them. Doing this per app is repetitive and error-prone. The one existing
Ruby gem is abandoned and undocumented. No reviewed, reusable client exists.

## 3. Users

- **Ruby/Rails app developer** — adds the gem, configures credentials once, and
  calls Lalamove through typed methods. You, on Kalikaya, first.
- **The host application itself** — calls the gem at runtime to quote, order,
  track, and cancel, and to verify webhook callbacks. The caller is app code, not
  an AI agent (that is the separate MCP server's job).

## 4. Goals

- Cover the full Lalamove v3 surface (11 endpoints) as documented Ruby methods
  with correct request signing.
- Make a quote → place → track → cancel flow a few method calls in any Ruby app.
- Prevent a retried order from dispatching two real deliveries (idempotency).
- Let host apps verify inbound webhooks with one call, not hand-rolled crypto.
- Work in plain Ruby and in Rails, with Rails as an optional convenience layer.
- Success after adoption: used by Kalikaya and one more app with no hand-signed
  requests and no per-app webhook-verification code.

## 5. Scope

**First version:** all 11 v3 endpoints as methods, each documented with a runnable
example; HMAC signing; sandbox/production switch; idempotent order placement;
inbound webhook signature verification; typed errors; readable passthrough of
Lalamove errors; input validation; pure-Ruby core + optional Rails layer.

**Not in the first version:** background-job wrappers; response caching;
multi-account or multi-market in one client instance; a CLI; aggressive auto-retry
or rate-limit backoff beyond one optional retry on idempotent reads; a hosted
webhook receiver (we verify; the app routes); publishing to public RubyGems.

**Later ideas:** public release; multi-market client; ActiveJob helpers for async
order placement; a shared types package with the MCP server.

## 6. Features

### F1. Client and configuration
Priority: Must
What it does: Build a client from API key, secret, market, and environment. Reads
config from an explicit constructor, a block, or the environment. Defaults to the
sandbox host; production requires an explicit opt-in.
Acceptance checks:
- [ ] `Lalamover::Client.new(...)` with key/secret/market returns a usable client.
- [ ] With no environment set, the client targets sandbox.
- [ ] `env: :production` (or `LALAMOVE_ENV=production`) targets production; any
      other value is rejected, not treated as production.
- [ ] A missing key or secret raises a clear configuration error naming what is missing.
Edge cases: unknown market code is reported by the first API call, not guessed.

### F2. Request signing and HTTP client
Priority: Must
What it does: Builds the HMAC-SHA256 signature for every request per Lalamove's
scheme, attaches the `Authorization`, `Market`, and `Request-ID` headers, sends
over Faraday, and returns parsed results or a typed error.
Acceptance checks:
- [ ] A signed `get_city_info` call against sandbox returns service types (200).
- [ ] A deliberately wrong secret surfaces an authentication error, not a crash.
- [ ] Signature fixtures for known inputs are pinned by unit tests.
Edge cases: clock skew, network timeout, non-JSON body — surfaced as typed errors.

### F3. Quotation methods
Priority: Must
What it does: `create_quotation` (price a set of stops/service type) and
`get_quotation` (re-fetch by id).
Acceptance checks:
- [ ] `create_quotation` returns a quotation id, price, and distance for valid stops.
- [ ] `get_quotation` returns the same quotation by id.
- [ ] Both are documented with a runnable example.
Edge cases: invalid coordinates or unsupported service type return Lalamove's error.

### F4. Order read
Priority: Must
What it does: `get_order` returns status, stops, and proof of delivery for an id.
Acceptance checks:
- [ ] `get_order` on a placed sandbox order returns its current status.
- [ ] Documented with a runnable example.
Edge cases: unknown order id returns a typed not-found error.

### F5. Order booking and modification (idempotent)
Priority: Must
What it does: `create_order` (from a quotation id + recipient info; a non-empty
idempotency key is **required**), `edit_order` (change drop-off, one edit per
order), `cancel_order` (if within policy).
Acceptance checks:
- [ ] `create_order` with a valid quotation and an idempotency key returns an order id.
- [ ] `create_order` called without an idempotency key raises a validation error
      before any request is sent.
- [ ] Calling `create_order` twice with the same idempotency key does not create a
      second order; the gem does not auto-retry a `create_order` POST.
- [ ] `cancel_order` cancels a cancellable sandbox order.
- [ ] `edit_order` updates a drop-off once; a second edit is refused by Lalamove.
- [ ] All three are documented with runnable examples.
Edge cases: expired quotation, order past cancellation window — errors surfaced.

### F6. Driver methods
Priority: Should
What it does: `get_driver` (location/contact) and `change_driver` (replace an
unresponsive/late driver after the allowed wait).
Acceptance checks:
- [ ] `get_driver` returns driver details once a sandbox order has one assigned.
- [ ] `change_driver` is refused before the allowed wait and accepted after.
- [ ] Both are documented with runnable examples.
Edge cases: no driver yet assigned returns a clear "not yet" error.

### F7. Priority fee
Priority: Should
What it does: `add_priority_fee` adds or raises a tip before a driver accepts.
Acceptance checks:
- [ ] `add_priority_fee` on an unaccepted sandbox order succeeds.
- [ ] Documented with a runnable example.
Edge cases: fee after acceptance is refused by Lalamove; surfaced as an error.

### F8. Market info
Priority: Must
What it does: `get_city_info` returns cities, service types, and special requests
valid for the configured market.
Acceptance checks:
- [ ] `get_city_info` returns at least one city with its service types.
- [ ] Documented with a runnable example.
Edge cases: market with no coverage returns an empty-but-valid result.

### F9. Webhook registration
Priority: Should
What it does: `set_webhook` registers a status-callback URL with Lalamove.
Acceptance checks:
- [ ] `set_webhook` with a URL returns success from Lalamove.
- [ ] Documented with a runnable example.
Edge cases: registering a URL does not mean callbacks arrive in local dev; the
host app must route and verify them (see F10). Documented as a known limit.

### F10. Inbound webhook verification
Priority: Must
What it does: A helper that verifies the signature of an inbound Lalamove webhook
and returns a parsed, trusted event — so no host app re-implements the crypto.
Acceptance checks:
- [ ] A sample payload signed with the known secret verifies and parses.
- [ ] A payload with a tampered body or wrong signature is rejected.
- [ ] Works as a plain method and (in Rails) via the controller concern (see F12).
Edge cases: missing signature header is rejected with a clear error, not a pass.

### F11. Typed errors and input validation
Priority: Must
What it does: A typed error hierarchy (configuration, client/4xx, server/5xx,
transport). Validates required inputs before a call; passes Lalamove's error body
through readably.
Acceptance checks:
- [ ] Missing required fields raise a validation error naming the field.
- [ ] A 4xx from Lalamove raises a typed error carrying its status and message.
- [ ] A 5xx or non-JSON response raises a typed transport error, not a silent nil.
Edge cases: errors never leak the secret, full signature, or phone numbers.

### F12. Optional Rails integration
Priority: Should
What it does: A Rails layer that loads only via a Railtie when Rails is present:
install generator, global `Lalamover.configure` block, thread-safe default client,
credentials/ENV wiring, a webhook controller concern (reusing F10), and logging
via `Rails.logger` + `ActiveSupport::Notifications`.
Acceptance checks:
- [ ] `require "lalamover"` in a plain Ruby app loads zero Rails code.
- [ ] `rails g lalamover:install` writes a config initializer in a sample app.
- [ ] The controller concern verifies a sample webhook and yields a trusted event.
- [ ] `Lalamover.configure` sets up a usable default client in a Rails app.
Edge cases: absence of Rails never raises; the layer is simply inert.

## 7. Data and privacy

Stateless. The gem stores nothing. It reads credentials from the host app's
config/credentials or the environment per call, and passes recipient names,
addresses, and phone numbers through to Lalamove without persisting them. Secrets,
full signatures, and recipient phone numbers are never logged. See
`docs/design.md` for how.

## 8. Outside services

- **Lalamove v3 API** — the only external service. If it is down, calls raise a
  typed transport error; nothing is queued or retried beyond one optional retry on
  idempotent reads.

## 9. Limits

Developed on Ruby 3.4.7; gem floor 3.2; CI covers 3.2/3.4/4.0. One market/account
per client instance. Thread-safe. No UI. English-only documentation and messages.
Semantic versioning from 0.1.0.

## 10. Milestones

### M0. Setup
Features: none
Includes: `bundle gem` skeleton, gemspec with `required_ruby_version >= 3.2`,
`.ruby-version` (3.4.7), a `.gitignore` for Ruby gems (first, before anything else
is committed), `rspec`, RuboCop, a Rakefile default task, and a CI matrix for
3.2/3.4/4.0. Real commands in `CLAUDE.md`. These are control files, so expect
approval prompts.
Done when: a fresh clone runs `bundle install`, `bundle exec rspec`, and
`bundle exec rubocop` green, and the gem builds.

### M1. Design
Not needed: no screens. This is a library with no UI.

### M2. Signing and read methods
Features: F1, F2, F3, F4, F8, F11
Done when: with sandbox creds, `get_city_info`, `create_quotation`,
`get_quotation`, and `get_order` round-trip successfully with valid signatures,
typed errors, and validated inputs; each method is documented with a runnable
example.

### M3. Mutating methods, idempotency, webhooks, and Rails
Features: F5, F6, F7, F9, F10, F12
Done when: a full `create_quotation` → `create_order` → `get_order` →
`cancel_order` flow works in sandbox; a replayed `create_order` with the same
idempotency key does not double-book; a sample inbound webhook verifies and
rejects a tampered one; the Rails generator, config block, and webhook concern
work in a sample Rails app while a plain-Ruby require loads no Rails; every one of
the 11 endpoints is documented with a runnable example.

## 11. Risks

- **Accidental double-booking.** A retried `create_order` could dispatch two real
  deliveries. Mitigated by F5: idempotency key, no auto-retry on order POST.
- **Lalamove changes its signing or endpoints.** Mitigated by isolating signing
  and the client in one module with pinned fixtures.
- **Webhook trust.** A host app acting on an unverified callback is a security
  hole. Mitigated by F10 making verification one call, reused by the Rails concern.
- **Rails coupling creep.** The core must never load Rails. Mitigated by the
  Railtie boundary and a plain-Ruby test context.
- **Credential leakage.** Mitigated by config/ENV-only secrets, no logging of
  secrets, and `.gitignore` covering `.env`.

## 12. Open questions

- **Lalamove's native idempotency mechanism** — whether v3 supports an idempotency
  key header, or idempotency must rest on reusing a single quotation id. To confirm
  against Lalamove docs in M3; the gem's no-auto-retry contract holds regardless.
  Blocks nothing in M0–M2.
- **Exact inbound webhook signature scheme** — ✅ **Confirmed in M3** (was: the
  header name and string-to-sign for callbacks). There is no header; the signature
  rides in the JSON body, and the string-to-sign is
  `TIMESTAMP\r\nPOST\r\nPATH\r\n\r\nBODY` (HMAC-SHA256, same API secret as
  outbound). Implemented in F10; full scheme in `docs/design.md` §6.
- Success metrics beyond "used by Kalikaya and one more app" — owner to decide
  later; blocks nothing.
