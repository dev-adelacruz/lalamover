# frozen_string_literal: true

require "rails/railtie"
require_relative "rails/webhook_verification"

module Lalamover
  # Loaded only when Rails is present (see lib/lalamover.rb). It subscribes to the
  # gem's request instrumentation and logs each call through +Rails.logger+, lets
  # Rails discover the install generator under lib/generators, and pulls in the
  # webhook controller concern (Lalamover::Rails::WebhookVerification). The
  # pure-Ruby core never loads this file, so a non-Rails app pulls in zero Rails
  # code.
  class Railtie < ::Rails::Railtie
    initializer "lalamover.logging" do
      ActiveSupport::Notifications.subscribe("request.lalamover") do |*args|
        event = ActiveSupport::Notifications::Event.new(*args)
        logger = ::Rails.logger
        next unless logger

        # Method and path only — never the signed headers, body, or recipient
        # data, which must never reach the logs.
        logger.info(
          format("[Lalamover] %<method>s %<path>s (%<duration>.1fms)",
                 method: event.payload[:method].to_s.upcase,
                 path: event.payload[:path],
                 duration: event.duration)
        )
      end
    end
  end
end
