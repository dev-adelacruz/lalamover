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
    #         head :ok
    #       end
    #     end
    #   end
    #
    # On a verification failure the method renders +401 Unauthorized+, does not
    # yield, and returns nil. Put your success response (+head :ok+ above) *inside*
    # the block so it runs only on the verified path: the concern fails closed and
    # never yields on failure, but any statement placed *after* the block runs
    # unconditionally — a second +head+ there would double-render (a 500) on exactly
    # the forged-webhook case. (Two statements in one action body both run; only a
    # +before_action+ filter short-circuits the action when it renders.)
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
