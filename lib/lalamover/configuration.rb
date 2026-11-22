# frozen_string_literal: true

module Lalamover
  # Holds the API key, secret, market, and environment for a client, and picks
  # the Lalamove host. Reads from an explicit constructor, a yielded block, or
  # the environment (LALAMOVE_API_KEY, LALAMOVE_API_SECRET, LALAMOVE_MARKET,
  # LALAMOVE_ENV). Defaults to the sandbox host; production requires an explicit,
  # validated opt-in. Secret values are never logged or exposed in messages.
  class Configuration
    SANDBOX_HOST = "https://rest.sandbox.lalamove.com"
    PRODUCTION_HOST = "https://rest.lalamove.com"

    attr_accessor :api_key, :api_secret, :market
    attr_reader :env, :host

    def initialize(api_key: nil, api_secret: nil, market: nil, env: nil)
      @api_key = api_key || ENV.fetch("LALAMOVE_API_KEY", nil)
      @api_secret = api_secret || ENV.fetch("LALAMOVE_API_SECRET", nil)
      @market = market || ENV.fetch("LALAMOVE_MARKET", nil)
      self.env = env || ENV.fetch("LALAMOVE_ENV", nil)
      yield self if block_given?
      validate!
    end

    # Setting the environment also re-selects the host. Any value other than
    # sandbox/production (case-insensitive) is rejected, never assumed production.
    def env=(value)
      @env = normalize_env(value)
      @host = @env == :production ? PRODUCTION_HOST : SANDBOX_HOST
    end

    def production?
      @env == :production
    end

    # A short, secret-free description for logs and inspection.
    def to_s
      "#<Lalamover::Configuration env=#{@env} market=#{@market.inspect} host=#{@host}>"
    end
    alias inspect to_s

    private

    def normalize_env(value)
      return :sandbox if value.nil? || value.to_s.strip.empty?

      case value.to_s.strip.downcase
      when "sandbox" then :sandbox
      when "production" then :production
      else
        raise ConfigurationError,
              "Unknown environment #{value.inspect}; expected \"sandbox\" or \"production\""
      end
    end

    def validate!
      missing = []
      missing << "api_key (LALAMOVE_API_KEY)" if blank?(@api_key)
      missing << "api_secret (LALAMOVE_API_SECRET)" if blank?(@api_secret)
      missing << "market (LALAMOVE_MARKET)" if blank?(@market)
      return if missing.empty?

      raise ConfigurationError, "Missing required configuration: #{missing.join(", ")}"
    end

    def blank?(value)
      value.nil? || value.to_s.strip.empty?
    end
  end
end
