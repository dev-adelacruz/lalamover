# frozen_string_literal: true

require "active_support/concern"

module Lalamover
  module Rails
    # A controller concern that verifies an inbound Lalamove webhook with the core
    # Lalamover::Webhook verifier, so a Rails host adds one +include+ instead of
    # hand-rolling crypto. Loaded only when Rails is present (see the Railtie).
    # Stateless: it reads the raw request body and the request path, verifies, and
    # yields the trusted event — it persists nothing.
    #
    # The signed path is the request's own path (+request.path+), which must be the
    # path you registered with #set_webhook. Credentials come from a configured
    # default client (+Lalamover.configure+); pass +client:+ to override.
    #
    # @example
    #   class LalamoveWebhooksController < ApplicationController
    #     include Lalamover::Rails::WebhookVerification
    #     skip_before_action :verify_authenticity_token  # Lalamove isn't a browser
    #
    #     def create
    #       verify_lalamove_webhook do |event|
    #         # event is trusted: its signature matched the API secret.
    #         OrderStatusSync.apply(event.event_type, event.data)
    #       end
    #       head :ok
    #     end
    #   end
    #
    # On a verification failure the method renders +401 Unauthorized+, does not
    # yield, and returns nil — so the +head :ok+ above is reached only when the
    # event was genuine (Rails skips the rest of the action once a response is sent).
    module WebhookVerification
      extend ActiveSupport::Concern

      # Verify the current request as a Lalamove webhook.
      #
      # @param client [Lalamover::Client] the client whose config supplies the
      #   api_secret and api_key (defaults to the configured default client)
      # @yieldparam event [Lalamover::Resources::WebhookEvent] the trusted event,
      #   yielded only when verification passes
      # @return [Lalamover::Resources::WebhookEvent, nil] the event, or nil if
      #   verification failed (after rendering 401)
      def verify_lalamove_webhook(client: Lalamover.client)
        event = Lalamover::Webhook.verify(
          body: request.raw_post, path: request.path,
          secret: client.config.api_secret, api_key: client.config.api_key
        )
        yield event if block_given?
        event
      rescue Lalamover::WebhookError
        head :unauthorized
        nil
      end
    end
  end
end
