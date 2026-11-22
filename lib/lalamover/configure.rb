# frozen_string_literal: true

# A process-wide default client lives on the Lalamover module: configured once
# (typically from a Rails initializer via +Lalamover.configure+) and read
# concurrently by request threads. The build and every read are guarded by a
# mutex so the default client is published safely across threads. Pure Ruby —
# this works without Rails; the Railtie just calls it from a generated initializer.
module Lalamover
  @default_client_mutex = Mutex.new
  @default_client = nil

  class << self
    # Configure the process-wide default client. Takes the same block as
    # +Client.new+, so a host app sets credentials and environment in one place.
    #
    # @example In a Rails initializer
    #   Lalamover.configure do |config|
    #     config.api_key    = ENV["LALAMOVE_API_KEY"]
    #     config.api_secret = ENV["LALAMOVE_API_SECRET"]
    #     config.market     = "PH_MNL"
    #     config.env        = :sandbox
    #   end
    #
    # @return [Client] the configured default client
    def configure(&)
      @default_client_mutex.synchronize { @default_client = Client.new(&) }
    end

    # The configured default client.
    #
    # @raise [ConfigurationError] if +configure+ has not been called
    # @return [Client]
    def client
      @default_client_mutex.synchronize { @default_client } ||
        raise(ConfigurationError, "Lalamover is not configured; call Lalamover.configure first")
    end

    # Whether a default client has been configured.
    def configured?
      @default_client_mutex.synchronize { !@default_client.nil? }
    end

    # Clear the default client. Mainly for tests and app reloads.
    def reset_configuration!
      @default_client_mutex.synchronize { @default_client = nil }
    end
  end
end
