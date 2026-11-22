# Lalamover

A reusable Ruby gem that wraps the [Lalamove v3 delivery API](https://developers.lalamove.com/)
so any Ruby or Rails app can price, place, track, and cancel deliveries without
hand-rolling HMAC request signing or re-implementing webhook verification. A
pure-Ruby core with an optional Rails integration layer.

Internal tooling, distributed as a private gem — not public RubyGems.

See [`docs/prd.md`](docs/prd.md) for requirements and [`docs/design.md`](docs/design.md)
for the design and decisions. Contributor guidance lives in [`CLAUDE.md`](CLAUDE.md).

## Status

Early development.

**M2 — Signing and read methods** is in: configuration, HMAC request signing,
typed errors, input validation, and the four read-only v3 methods
(`get_city_info`, `create_quotation`, `get_quotation`, `get_order`).

**M3 — Mutating methods, idempotency, webhooks, and Rails** is in: order booking
and modification (`create_order`, `edit_order`, `cancel_order`), driver methods
(`get_driver`, `change_driver`), `add_priority_fee`, webhook registration
(`set_webhook`), inbound webhook verification (`Lalamover::Webhook.verify`), and
the optional Rails layer (install generator, `Lalamover.configure`, a thread-safe
default client, request logging, and the webhook controller concern). All 11 v3
endpoint methods now exist. The `create_order` idempotency key placement is still
provisional (see below).

## Installation

Distributed privately via GitHub source. Add it to your app's `Gemfile`:

```ruby
gem "lalamover", git: "https://github.com/dev-adelacruz/lalamover.git"
```

Then run `bundle install`.

## Usage

Build a client from a key, secret, and market. It targets the **sandbox** host by
default; production needs an explicit `env: :production` (or
`LALAMOVE_ENV=production`). Credentials and config can also come from the
environment (`LALAMOVE_API_KEY`, `LALAMOVE_API_SECRET`, `LALAMOVE_MARKET`,
`LALAMOVE_ENV`) or a configuration block.

```ruby
require "lalamover"

# Explicit keyword arguments (sandbox by default):
client = Lalamover::Client.new(
  api_key: ENV.fetch("LALAMOVE_API_KEY"),
  api_secret: ENV.fetch("LALAMOVE_API_SECRET"),
  market: "PH_MNL"
)

# ...or a configuration block:
client = Lalamover::Client.new do |config|
  config.api_key = ENV.fetch("LALAMOVE_API_KEY")
  config.api_secret = ENV.fetch("LALAMOVE_API_SECRET")
  config.market = "PH_MNL"
  config.env = :sandbox
end
```

### Market info — `get_city_info`

```ruby
cities = client.get_city_info
cities.first.locode    # => "PH_MNL"
cities.first.name      # => "Manila"
cities.first.services  # => [{ "key" => "MOTORCYCLE", ... }, ...]
```

### Price a delivery — `create_quotation`

```ruby
quotation = client.create_quotation(
  service_type: "MOTORCYCLE",
  stops: [
    { coordinates: { lat: "14.5995", lng: "120.9842" }, address: "Manila City Hall" },
    { coordinates: { lat: "14.5547", lng: "121.0244" }, address: "Makati CBD" }
  ]
)
quotation.id        # => "2797137318281318402"
quotation.price     # => "99.00"
quotation.currency  # => "PHP"
```

Any additional Lalamove quotation fields (e.g. `language:`, `item:`) can be passed
as extra keyword arguments and are forwarded as-is.

### Re-fetch a quotation — `get_quotation`

```ruby
quotation = client.get_quotation("2797137318281318402")
quotation.price  # => "99.00"
```

### Track an order — `get_order`

```ruby
order = client.get_order("0a9b3e2c-9f5a-4e7b-8c21-1d2e3f4a5b6c")
order.status  # => "ON_GOING"
order.stops   # => [{ "stopId" => "s1", ... }, ...]
```

### Place an order — `create_order`

> ⚠️ `create_order` places a **real** delivery and costs money in production.

A non-empty `idempotency_key` is **required**: its presence is validated before
any request is sent, and the gem never auto-retries the order POST — so a retry
can never dispatch two real deliveries.

```ruby
require "securerandom"

order = client.create_order(
  quotation_id: quotation.id,
  sender:     { stopId: "s1", name: "Alice", phone: "+639000000000" },
  recipients: [{ stopId: "s2", name: "Bob", phone: "+639111111111" }],
  idempotency_key: SecureRandom.uuid
)
order.id      # => "0a9b3e2c-..."
order.status  # => "ASSIGNING_DRIVER"
```

> **⚠️ Provisional idempotency-key placement.** The key is currently sent as an
> `idempotencyKey` field inside the request body. Lalamove's native idempotency
> mechanism — the exact body-field name, or whether it expects an HTTP header
> instead — is **not yet confirmed** against their v3 spec (see `docs/prd.md`
> §12). **This placement must be re-checked against Lalamove's real documentation
> before it can be trusted to actually prevent a double-booking on Lalamove's
> side.** The "required, never auto-retried" contract holds regardless of where
> the key lands on the wire.

### Edit an order — `edit_order`

Lalamove allows **one** edit per order; a second edit is refused by Lalamove and
surfaced as a `ClientError`.

```ruby
client.edit_order("0a9b3e2c-...", stops: [{ stopId: "s2", address: "New drop-off" }])
```

### Cancel an order — `cancel_order`

```ruby
client.cancel_order("0a9b3e2c-...")  # raises a ClientError if past the policy window
```

### Driver — `get_driver` and `change_driver`

```ruby
driver = client.get_driver("0a9b3e2c-...", "38274")
driver.name   # => "Juan"
driver.phone  # => "+639..."

# Replace a late/unresponsive driver. The allowed wait is enforced by Lalamove,
# not here: a change too early is refused and surfaced as a ClientError.
client.change_driver("0a9b3e2c-...", "38274", reason: "DRIVER_UNRESPONSIVE")
```

Before a driver is assigned, `get_driver` surfaces Lalamove's "not yet" response
as a `ClientError`.

### Priority fee — `add_priority_fee`

```ruby
# Add or raise a tip before a driver accepts. After acceptance Lalamove refuses.
client.add_priority_fee("0a9b3e2c-...", amount: "20")
```

### Register a webhook URL — `set_webhook`

```ruby
client.set_webhook("https://app.example.com/webhooks/lalamove")
```

This only registers the callback URL. It does not make callbacks arrive in local
dev, and the host app must still route and verify inbound webhooks before
trusting them (see the next section).

### Verify an inbound webhook — `Lalamover::Webhook.verify`

When Lalamove POSTs a status callback to your URL, verify it before acting on it.
Unlike outbound calls, Lalamove does **not** put the signature in a header — the
JSON body carries `apiKey`, `timestamp`, `signature`, `eventId`, `eventType`,
`eventVersion`, and `data`. `verify` recomputes the signature over the documented
string and, on a match, returns a trusted event; on any failure it raises
`Lalamover::WebhookError` (never a silent pass). You pass the raw body, the path
you registered with `set_webhook`, and your secret and key:

```ruby
require "lalamover"

event = Lalamover::Webhook.verify(
  body: raw_request_body,              # the raw POST body, unparsed
  path: "/webhooks/lalamove",          # the path you registered with set_webhook
  secret: ENV.fetch("LALAMOVE_API_SECRET"),
  api_key: ENV.fetch("LALAMOVE_API_KEY")
)

event.event_type   # => "ORDER_STATUS_CHANGED"
event.event_id     # => "evt-1"
event.data         # => { "order" => { ... } }   # trusted; safe to act on

# A tampered body, forged signature, wrong apiKey, missing field, or non-JSON
# body raises instead:
begin
  Lalamover::Webhook.verify(body: tampered, path: "/webhooks/lalamove",
                            secret: secret, api_key: api_key)
rescue Lalamover::WebhookError => e
  # reject the request (e.g. render 401) — do not act on the event
end
```

The signature covers `TIMESTAMP\r\nPOST\r\nPATH\r\n\r\nBODY`, where `BODY` is the
`data` object re-serialized as compact JSON — the same HMAC-SHA256 scheme as
outbound signing, with the same secret (there is no separate webhook secret). See
`docs/design.md` §6 for the full scheme. The gem's tests sign their own fixtures
with this formula and assert `verify` accepts them and rejects every mutation;
that proves the round-trip is internally consistent, not live interop with a
Lalamove-recorded payload.

## Rails

The gem works in plain Ruby with no Rails loaded. In a Rails app, an optional
layer loads automatically via a Railtie. Generate an initializer:

```bash
bin/rails g lalamover:install
```

This writes `config/initializers/lalamover.rb`, which configures a process-wide,
thread-safe default client from the environment:

```ruby
Lalamover.configure do |config|
  config.api_key    = ENV.fetch("LALAMOVE_API_KEY", nil)
  config.api_secret = ENV.fetch("LALAMOVE_API_SECRET", nil)
  config.market     = ENV.fetch("LALAMOVE_MARKET", "PH_MNL")
  config.env        = ENV.fetch("LALAMOVE_ENV", "sandbox")
end
```

Then call Lalamove from anywhere via the default client:

```ruby
Lalamover.client.get_city_info
```

`Lalamover.configure` also works without Rails if you prefer a single shared
client. Each request emits an `ActiveSupport::Notifications` event
(`request.lalamover`, carrying only the method and path — never secrets, bodies,
or phone numbers); in Rails the layer logs these through `Rails.logger`.

### Webhook controller concern

For inbound callbacks, `include Lalamover::Rails::WebhookVerification` in a
controller instead of hand-rolling the crypto. It verifies the request with
`Lalamover::Webhook.verify`, pulling the signed path from `request.path` and the
secret/key from the configured default client, then yields the trusted event — or
renders `401 Unauthorized` and does not yield when verification fails:

```ruby
class LalamoveWebhooksController < ApplicationController
  include Lalamover::Rails::WebhookVerification
  skip_before_action :verify_authenticity_token   # Lalamove isn't a browser

  def create
    verify_lalamove_webhook do |event|
      # event is trusted: its signature matched the API secret.
      OrderStatusSync.apply(event.event_type, event.data)
      head :ok
    end
  end
end
```

Route Lalamove's callback to this action, and register the matching path with
`set_webhook("https://app.example.com/webhooks/lalamove")`. The concern persists
nothing. On a failure it renders `401` and does not yield. Keep your success
response (`head :ok`) **inside** the block: unlike a `before_action` filter, a
statement placed *after* the block still runs unconditionally, so a second `head`
there would double-render (a 500) on exactly the forged-webhook case.

Lalamove may retry or replay callbacks, and verification alone doesn't prove
freshness — a captured valid payload stays valid. Treat the handler as
idempotent (key off `event.event_id`), and reject or ignore events whose
`timestamp` is implausibly old if your flow is sensitive to replay.

### Errors

Every failure raises a typed error under `Lalamover::Error`:

- `ConfigurationError` — a missing key/secret/market, or an unknown environment.
- `ValidationError` — a required input is missing or empty, raised before any call.
- `ClientError` — a 4xx from Lalamove; carries `#status` and the parsed `#body`.
- `ServerError` — a 5xx from Lalamove; carries `#status` and `#body`.
- `TransportError` — a network failure, timeout, or non-JSON response.

```ruby
begin
  client.get_order("does-not-exist")
rescue Lalamover::ClientError => e
  e.status  # => 404
  e.body    # => { "errors" => [{ "message" => "Order not found" }] }
end
```

## Development

After checking out the repo:

```bash
bundle install          # install dependencies
bundle exec rspec       # run the tests
bundle exec rubocop     # run the linter
bundle exec rake        # run both (the default task)
gem build lalamover.gemspec   # build the gem
```

Ruby 3.4.7 is used for development (pinned in `.ruby-version`); the gem supports
Ruby >= 3.2, and CI covers 3.2, 3.4, and 4.0.

Credentials for local testing come from `.env` (gitignored) or the environment —
never commit secrets. See `docs/design.md` for the variable names.
