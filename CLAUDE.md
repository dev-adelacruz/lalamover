# CLAUDE.md: Lalamover

Read this first in every session.

## What this is

A reusable Ruby gem that wraps the Lalamove v3 delivery API so any Ruby or Rails
app can price, place, track, and cancel deliveries without hand-rolling HMAC
request signing. A pure-Ruby core with an optional Rails integration layer.
Kalikaya is the first consumer. Internal tooling, distributed as a private gem —
not public RubyGems.

## Read before you work

- Requirements: `docs/prd.md`. Read it before you build a feature.
- Design and past decisions: `docs/design.md`. Read it before you change how
  something works.
- Your branch may be behind `main`. To read the latest version of a document,
  use `git show main:docs/prd.md`.

## Current milestone

M3 — Mutating methods, idempotency, webhooks, and Rails (F5, F6, F7, F9, F10, F12).

M3a (done): order mutation (F5 — `create_order`/`edit_order`/`cancel_order`,
with the required, never-auto-retried idempotency key; its body-field placement
is **provisional** pending Lalamove's real spec), drivers (F6), priority fee
(F7), webhook registration (F9), and the Rails layer (F12 minus the webhook
concern).

M3b (done): inbound webhook **verification** (F10 — `Lalamover::Webhook.verify`)
and its Rails controller concern (`Lalamover::Rails::WebhookVerification`),
completing F12. Lalamove's callback signature scheme is now confirmed (the
signature is in the JSON body, not a header; see `docs/design.md` §6). With this,
M3 — and the PRD's M0–M3 — is complete.

## Tech stack

Ruby (developed on 3.4.7, gem floor 3.2, CI covers 3.2/3.4/4.0). `faraday` for
HTTP. Ruby stdlib `openssl`/`securerandom` for HMAC signing and nonces. `rspec`
+ WebMock/VCR for tests, RuboCop for lint. `rails` is an optional
development/test dependency only — the core must not require Rails. Reasons are
in `docs/design.md`.

## Commands

- Install: `bundle install`
- Test: `bundle exec rspec`
- Lint: `bundle exec rubocop`
- All checks: `bundle exec rake` (runs rspec then rubocop; the default task)
- Build gem: `gem build lalamover.gemspec`

## How to work here

- Work on the branch Agency gave you (`agent/<id>`). Don't make others. Small commits.
- When your work's checks pass, push your branch and open a PR. Don't wait to be asked. Once the PR is tested (tests and lint pass, run by you or confirmed by QA) and reviewed (by the Code Reviewer, or checked yourself for trivial or doc-only changes), merge it to `main` yourself. I can still say on a task that I'll merge it.
- Write tests with every change. Once M0 is done, a task is done only when rspec
  and rubocop pass. Say which ones you ran.
- Check `git status` before you commit. Never commit `.env`, `*.gem`, `vendor/`,
  `.bundle/`, coverage output, or secrets.
- The core must not load Rails. Rails code loads only via a Railtie when `Rails`
  is defined, and must be tested in a plain-Ruby context too.
- Every public method that wraps a v3 endpoint ships with a documented, runnable
  example (README and/or YARD). Undocumented endpoints are not done.
- If a change alters how the gem works, update `docs/design.md` in the same
  branch and add a line to its decisions table.
- Don't change `docs/prd.md` unless the owner said so. If a task conflicts with
  it, stop and ask.
- Ask before adding a dependency. Keep the footprint small.

## Safety rules

- **No secrets in the repo.** The API key and secret come from the host app's
  config/credentials or the environment; for local testing they live in `.env`
  (gitignored) or the project Environment. Names only live in `docs/design.md`:
  `LALAMOVE_API_KEY`, `LALAMOVE_API_SECRET`. Config (not secret):
  `LALAMOVE_MARKET`, `LALAMOVE_ENV`.
- **Sandbox by default.** Default to the sandbox host. Production requires an
  explicit `LALAMOVE_ENV=production`. Never default to production.
- **Live orders cost money and dispatch real drivers.** `create_order`,
  `cancel_order`, `change_driver`, and `add_priority_fee` act on the real world
  in production. `create_order` must be idempotent so a retry never double-books.
- **Never log secrets, full signatures, or recipient phone numbers.** Redact them.
- **Stateless.** The gem persists nothing. Pass recipient data through to
  Lalamove and keep nothing.
