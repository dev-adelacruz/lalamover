# Lalamover

A reusable Ruby gem that wraps the [Lalamove v3 delivery API](https://developers.lalamove.com/)
so any Ruby or Rails app can price, place, track, and cancel deliveries without
hand-rolling HMAC request signing or re-implementing webhook verification. A
pure-Ruby core with an optional Rails integration layer.

Internal tooling, distributed as a private gem — not public RubyGems.

See [`docs/prd.md`](docs/prd.md) for requirements and [`docs/design.md`](docs/design.md)
for the design and decisions. Contributor guidance lives in [`CLAUDE.md`](CLAUDE.md).

## Status

Early development. **M2 — Signing and read methods** is in: configuration, HMAC
request signing, typed errors, input validation, and the four read-only v3
methods (`get_city_info`, `create_quotation`, `get_quotation`, `get_order`). The
mutating methods, webhooks, and the Rails layer land in M3.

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
