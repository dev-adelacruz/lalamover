# frozen_string_literal: true

require "openssl"

module Lalamover
  # Builds the HMAC-SHA256 signature Lalamove requires on every v3 request.
  #
  # The string to sign is, with CRLF (\r\n) separators and a blank line before
  # the body:
  #
  #   TIMESTAMP\r\nMETHOD\r\nPATH\r\n\r\nBODY
  #
  # It is signed with the API secret and emitted as lowercase hex. This module is
  # isolated and pinned by unit-test fixtures so a Lalamove signing change touches
  # one file.
  module Signing
    SEPARATOR = "\r\n"

    module_function

    # Compose the raw string that gets signed. BODY is empty for bodiless
    # requests (GET/DELETE). PATH includes the query string when present.
    def string_to_sign(timestamp:, method:, path:, body: "")
      [timestamp, method.to_s.upcase, path].join(SEPARATOR) + SEPARATOR + SEPARATOR + body.to_s
    end

    # The lowercase-hex HMAC-SHA256 of the string to sign.
    def sign(secret:, timestamp:, method:, path:, body: "")
      OpenSSL::HMAC.hexdigest(
        "SHA256", secret, string_to_sign(timestamp: timestamp, method: method, path: path, body: body)
      )
    end
  end
end
