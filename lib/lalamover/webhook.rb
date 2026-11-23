# frozen_string_literal: true

require "json"
require "openssl"

module Lalamover
  # Verifies an inbound Lalamove webhook callback and returns a parsed, trusted
  # event — so no host app has to re-implement the crypto. Local verification
  # only; it makes no network call and persists nothing.
  #
  # Unlike the outbound scheme, Lalamove does NOT put the signature in an HTTP
  # header. The inbound JSON body carries everything: +apiKey+, +timestamp+ (a
  # unix timestamp; unit not independently confirmed — verification uses it
  # verbatim, so it is unit-agnostic), +signature+, +eventId+, +eventType+,
  # +eventVersion+, and +data+ (the event payload). The signature covers a string
  # of the same shape as the
  # outbound signing string (see Lalamover::Signing):
  #
  #   TIMESTAMP\r\nPOST\r\nPATH\r\n\r\nBODY
  #
  # where TIMESTAMP is the payload's own +timestamp+ (as a string), +POST+ is
  # literal (Lalamove always POSTs to the callback URL), PATH is the path of the
  # URL you registered with #set_webhook (the gem can't know its own mount path,
  # so the caller supplies it), and BODY is the +data+ object re-serialized as
  # compact JSON. It is HMAC-SHA256 with the same API secret used for outbound
  # signing, emitted as lowercase hex — there is no separate webhook secret.
  #
  # @note The fixtures proving this logic are self-generated (we sign a sample
  #   payload with a known test secret using the formula above, then assert
  #   +verify+ accepts it and rejects every mutation). They are not a payload
  #   recorded from Lalamove, so they prove the gem's round-trip is internally
  #   consistent and matches the documented formula — not live interop. The scheme
  #   itself is confirmed from Lalamove's webhook documentation.
  module Webhook
    module_function

    # Verify an inbound webhook body and return the trusted event.
    #
    # @param body [String] the raw inbound request body (the JSON Lalamove POSTed)
    # @param path [String] the path of the callback URL registered via #set_webhook
    #   (e.g. "/lalamove/webhook") — the portion Lalamove signed
    # @param secret [String] the API secret (the same LALAMOVE_API_SECRET used for
    #   outbound signing; there is no separate webhook secret)
    # @param api_key [String] the configured API key; the payload's +apiKey+ must match it
    # @return [Resources::WebhookEvent] the parsed, trusted event
    # @raise [WebhookError] on a non-JSON body, a missing required field, an
    #   apiKey mismatch, or a signature mismatch — never a silent pass
    #
    # @example
    #   event = Lalamover::Webhook.verify(
    #     body: request.raw_post,            # the raw POST body, unparsed
    #     path: "/webhooks/lalamove",        # the path you registered with set_webhook
    #     secret: ENV.fetch("LALAMOVE_API_SECRET"),
    #     api_key: ENV.fetch("LALAMOVE_API_KEY")
    #   )
    #   event.event_type  # => "ORDER_STATUS_CHANGED"
    #   event.data        # => { "order" => { ... } }  # trusted; safe to act on
    def verify(body:, path:, secret:, api_key:)
      payload = parse(body)
      require_fields!(payload)
      verify_api_key!(payload, api_key)
      verify_signature!(payload, path: path, secret: secret)
      Resources::WebhookEvent.new(payload)
    end

    # --- internal steps -----------------------------------------------------

    def parse(body)
      parsed = JSON.parse(body.to_s)
      raise WebhookError, "Webhook body is not a JSON object" unless parsed.is_a?(Hash)

      parsed
    rescue JSON::ParserError
      raise WebhookError, "Webhook body is not valid JSON"
    end

    def require_fields!(payload)
      missing = %w[apiKey timestamp signature data].select { |f| blank?(payload[f]) }
      return if missing.empty?

      raise WebhookError, "Webhook payload missing required field(s): #{missing.join(", ")}"
    end

    def verify_api_key!(payload, api_key)
      return if !blank?(api_key) && secure_equal?(payload["apiKey"].to_s, api_key.to_s)

      raise WebhookError, "Webhook apiKey does not match the configured API key"
    end

    def verify_signature!(payload, path:, secret:)
      expected = Signing.sign(
        secret: secret,
        timestamp: payload["timestamp"].to_s,
        method: "POST",
        path: path,
        body: JSON.generate(payload["data"])
      )
      return if secure_equal?(expected, payload["signature"].to_s)

      raise WebhookError, "Webhook signature does not match"
    end

    # Constant-time comparison, to keep signature/key checks off the timing side
    # channel that a plain == would open.
    def secure_equal?(left, right)
      OpenSSL.secure_compare(left, right)
    end

    def blank?(value)
      value.nil? || (value.respond_to?(:empty?) && value.empty?)
    end
  end
end
