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
