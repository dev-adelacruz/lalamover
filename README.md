# Lalamover

A reusable Ruby gem that wraps the [Lalamove v3 delivery API](https://developers.lalamove.com/)
so any Ruby or Rails app can price, place, track, and cancel deliveries without
hand-rolling HMAC request signing or re-implementing webhook verification. A
pure-Ruby core with an optional Rails integration layer.

Internal tooling, distributed as a private gem — not public RubyGems.

See [`docs/prd.md`](docs/prd.md) for requirements and [`docs/design.md`](docs/design.md)
for the design and decisions. Contributor guidance lives in [`CLAUDE.md`](CLAUDE.md).

## Status

Early development. The current milestone is **M0 — Setup**: project skeleton,
test and lint tooling, and CI. The Lalamove API methods land in later milestones.

## Installation

Distributed privately via GitHub source. Add it to your app's `Gemfile`:

```ruby
gem "lalamover", git: "https://github.com/dev-adelacruz/lalamover.git"
```

Then run `bundle install`.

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
