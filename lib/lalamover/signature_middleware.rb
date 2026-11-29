# frozen_string_literal: true

require "faraday"
require "securerandom"

module Lalamover
  # Faraday middleware that signs each outbound request and attaches the headers
  # Lalamove requires: an HMAC Authorization header, the Market, and a unique
  # Request-ID nonce. It reads the already-serialized request body so the
  # signature covers exactly what is sent.
  #
  # Request-ID is only defaulted when the caller hasn't already set one, so a
  # method that wants a stable, caller-supplied nonce (e.g. #create_order passing
  # its idempotency key) can set the header itself and have it preserved.
  class SignatureMiddleware < Faraday::Middleware
    def initialize(app, configuration)
      super(app)
      @config = configuration
    end

    def on_request(env)
      timestamp = (Time.now.to_f * 1000).round.to_s
      signature = Signing.sign(
        secret: @config.api_secret, timestamp: timestamp,
        method: env.method, path: request_path(env), body: env.request_body.to_s
      )
      apply_headers(env.request_headers, timestamp, signature)
    end

    private

    def apply_headers(headers, timestamp, signature)
      headers["Authorization"] = "hmac #{@config.api_key}:#{timestamp}:#{signature}"
      headers["Market"] = @config.market
      headers["Request-ID"] ||= SecureRandom.uuid
      headers["Accept"] = "application/json"
    end

    def request_path(env)
      query = env.url.query
      query && !query.empty? ? "#{env.url.path}?#{query}" : env.url.path
    end
  end
end
