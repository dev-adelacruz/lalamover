# frozen_string_literal: true

module Lalamover
  # Lightweight value objects wrapping the JSON Lalamove returns. They are thin
  # readers over a parsed hash — no persistence, no ORM. Unknown or future fields
  # stay reachable through #[] and #to_h.
  module Resources
    # Shared behaviour: hold the parsed data, expose raw access, compare by value.
    module Wrapper
      attr_reader :data

      def initialize(data)
        @data = data || {}
      end

      def [](key)
        @data[key]
      end

      def to_h
        @data
      end

      def ==(other)
        other.is_a?(self.class) && other.data == @data
      end
    end

    # A priced quotation: id, price, distance, and the stops it covers.
    class Quotation
      include Wrapper

      def id
        @data["quotationId"]
      end

      def price
        @data.dig("priceBreakdown", "total")
      end

      def currency
        @data.dig("priceBreakdown", "currency")
      end

      def distance
        @data["distance"]
      end

      def stops
        @data["stops"] || []
      end

      def expires_at
        @data["expiresAt"]
      end
    end

    # A placed order: id, status, stops, and proof of delivery when available.
    class Order
      include Wrapper

      def id
        @data["orderId"]
      end

      def status
        @data["status"]
      end

      def stops
        @data["stops"] || []
      end

      def price
        @data.dig("priceBreakdown", "total")
      end

      def driver_id
        @data["driverId"]
      end

      def share_link
        @data["shareLink"]
      end
    end

    # An assigned driver: id, name, masked phone, plate, and location when the
    # order has one. A thin reader over Lalamove's driver payload.
    class Driver
      include Wrapper

      def id
        @data["driverId"]
      end

      def name
        @data["name"]
      end

      def phone
        @data["phone"]
      end

      def plate_number
        @data["plateNumber"]
      end

      def coordinates
        @data["coordinates"]
      end
    end

    # A verified inbound webhook event. Built only by Lalamover::Webhook.verify
    # after the signature checks pass, so holding one means the payload was
    # genuinely signed with the API secret. A thin reader over Lalamove's webhook
    # payload; the event-specific shape stays reachable through #data / #[], so we
    # don't over-model each eventType. Not a Wrapper because its #data exposes the
    # inner event payload, not the whole envelope.
    class WebhookEvent
      # @param payload [Hash] the full, already-verified webhook envelope
      def initialize(payload)
        @payload = payload || {}
      end

      def event_type
        @payload["eventType"]
      end

      def event_version
        @payload["eventVersion"]
      end

      def event_id
        @payload["eventId"]
      end

      # The event's own unix timestamp — the one covered by the signature. The
      # unit (seconds vs milliseconds) is not independently confirmed; it is used
      # verbatim in verification, so correctness does not depend on it.
      def timestamp
        @payload["timestamp"]
      end

      # When the underlying resource changed, when Lalamove includes it in the
      # event body (e.g. an order's +updatedAt+); nil otherwise.
      def updated_at
        @payload.dig("data", "updatedAt")
      end

      # The event payload — the part the host app acts on. Its shape depends on
      # +event_type+ and is left as a plain hash on purpose.
      def data
        @payload["data"]
      end

      # Any envelope field by key (e.g. "apiKey", "signature").
      def [](key)
        @payload[key]
      end

      # The full verified envelope.
      def to_h
        @payload
      end

      def ==(other)
        other.is_a?(self.class) && other.to_h == @payload
      end
    end

    # A single city in a market: its locode, name, and available service types.
    class City
      include Wrapper

      def locode
        @data["locode"]
      end

      def name
        @data["name"]
      end

      def services
        @data["services"] || []
      end
    end
  end
end
