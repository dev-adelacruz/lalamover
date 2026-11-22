# frozen_string_literal: true

module Lalamover
  # Base class for every error the gem raises. Rescue this to catch them all.
  class Error < StandardError; end

  # Raised when configuration is missing or invalid (no key/secret, unknown env).
  # Never carries the secret value in its message.
  class ConfigurationError < Error; end

  # Raised before any outbound call when a required input is missing or empty.
  # The message names the offending field.
  class ValidationError < Error; end

  # Raised for a 4xx from Lalamove. Carries the HTTP status and the parsed
  # response body (or the raw string if it was not JSON) for inspection.
  class ClientError < Error
    attr_reader :status, :body

    def initialize(message, status: nil, body: nil)
      @status = status
      @body = body
      super(message)
    end
  end

  # Raised for a 5xx from Lalamove. Carries the HTTP status and body.
  class ServerError < Error
    attr_reader :status, :body

    def initialize(message, status: nil, body: nil)
      @status = status
      @body = body
      super(message)
    end
  end

  # Raised for a network failure, timeout, or a non-JSON response body — never a
  # silent nil.
  class TransportError < Error; end

  # Raised when an inbound webhook fails verification: a non-JSON body, a missing
  # required field (apiKey, timestamp, signature, data), an apiKey that does not
  # match the configured key, or a signature that does not match the recomputed
  # one. A rejection, never a silent pass — the host app must not act on the event.
  class WebhookError < Error; end
end
