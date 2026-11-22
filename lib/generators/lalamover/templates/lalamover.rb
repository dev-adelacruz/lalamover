# frozen_string_literal: true

# Configures the default Lalamover client for this app. Credentials come from the
# environment (or Rails credentials) — never commit secrets. Sandbox is the
# default host; set env: :production explicitly to target production.
Lalamover.configure do |config|
  config.api_key    = ENV.fetch("LALAMOVE_API_KEY", nil)
  config.api_secret = ENV.fetch("LALAMOVE_API_SECRET", nil)
  config.market     = ENV.fetch("LALAMOVE_MARKET", "PH_MNL")
  config.env        = ENV.fetch("LALAMOVE_ENV", "sandbox")
end
