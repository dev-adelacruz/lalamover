# frozen_string_literal: true

require_relative "lalamover/version"
require_relative "lalamover/errors"
require_relative "lalamover/configuration"
require_relative "lalamover/signing"
require_relative "lalamover/resources"
require_relative "lalamover/signature_middleware"
require_relative "lalamover/client"

# Lalamover wraps the Lalamove v3 delivery API with correct HMAC request signing,
# typed errors, and input validation. The pure-Ruby core loads no Rails.
module Lalamover
end
