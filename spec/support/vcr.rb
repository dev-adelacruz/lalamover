# frozen_string_literal: true

require "vcr"
require "webmock/rspec"

VCR.configure do |config|
  config.cassette_library_dir = "spec/cassettes"
  config.hook_into :webmock
  config.configure_rspec_metadata!
  # Replay only — never reach the network from the suite. Cassettes are authored
  # to Lalamove's documented v3 response shapes (no sandbox creds in CI).
  config.default_cassette_options = { record: :none }
  # Belt and braces: keep credentials out of any future recording.
  config.filter_sensitive_data("<AUTHORIZATION>") { |i| i.request.headers["Authorization"]&.first }
  config.filter_sensitive_data("<REQUEST_ID>") { |i| i.request.headers["Request-Id"]&.first }
end
