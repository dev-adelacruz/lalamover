# frozen_string_literal: true

require "json"
require "faraday"

module Lalamover
  # The entry point: holds configuration and a signed Faraday connection, and
  # exposes one method per Lalamove v3 endpoint. Each method validates its input,
  # makes the signed call, and returns a value object or raises a typed error.
  # Holds no state between calls.
  #
  # @example Build a client (sandbox by default)
  #   client = Lalamover::Client.new(
  #     api_key: ENV["LALAMOVE_API_KEY"],
  #     api_secret: ENV["LALAMOVE_API_SECRET"],
  #     market: "PH_MNL"
  #   )
  #
  # @example Build a client with a block
  #   client = Lalamover::Client.new do |config|
  #     config.api_key = "pk_test_..."
  #     config.api_secret = "sk_test_..."
  #     config.market = "PH_MNL"
  #     config.env = :sandbox
  #   end
  class Client
    attr_reader :config

    # Accepts a ready Configuration, or keyword args / a block to build one.
    def initialize(configuration = nil, **, &)
      @config = configuration.is_a?(Configuration) ? configuration : Configuration.new(**, &)
      @connection = build_connection
    end

    # Price a set of stops for a service type.
    #
    # @param stops [Array<Hash>] ordered pickup/drop-off stops (required, non-empty)
    # @param service_type [String] e.g. "MOTORCYCLE" (required)
    # @param options [Hash] any other Lalamove quotation fields (camelCase), e.g.
    #   +language:+, +item:+, +isRouteOptimized:+
    # @return [Resources::Quotation]
    #
    # @example
    #   quotation = client.create_quotation(
    #     service_type: "MOTORCYCLE",
    #     stops: [
    #       { coordinates: { lat: "14.5", lng: "121.0" }, address: "Pickup" },
    #       { coordinates: { lat: "14.6", lng: "121.1" }, address: "Drop-off" }
    #     ]
    #   )
    #   quotation.id      # => "..."
    #   quotation.price   # => "99.00"
    def create_quotation(stops:, service_type:, **options)
      require_present!(service_type: service_type)
      require_non_empty!(stops: stops)
      body = { serviceType: service_type, stops: stops }.merge(options)
      Resources::Quotation.new(post("/v3/quotations", body))
    end

    # Re-fetch a quotation by id.
    #
    # @param id [String] the quotation id (required)
    # @return [Resources::Quotation]
    #
    # @example
    #   quotation = client.get_quotation("2797137318281318402")
    def get_quotation(id)
      require_present!(id: id)
      Resources::Quotation.new(get("/v3/quotations/#{id}"))
    end

    # Fetch an order's status, stops, and proof of delivery by id.
    #
    # @param id [String] the order id (required)
    # @return [Resources::Order]
    #
    # @example
    #   order = client.get_order("0a9b3e2c-...")
    #   order.status   # => "ON_GOING"
    def get_order(id)
      require_present!(id: id)
      Resources::Order.new(get("/v3/orders/#{id}"))
    end

    # List the cities, service types, and special requests for the configured
    # market.
    #
    # @return [Array<Resources::City>]
    #
    # @example
    #   cities = client.get_city_info
    #   cities.first.locode     # => "PH_MNL"
    #   cities.first.services   # => [{ "key" => "MOTORCYCLE", ... }, ...]
    def get_city_info
      Array(get("/v3/cities")).map { |city| Resources::City.new(city) }
    end

    # Place an order from a quotation and recipient details. Places a *real*
    # delivery and costs money in production.
    #
    # A non-empty idempotency key is **required**: its presence is validated
    # before any request is sent, and this method never auto-retries the POST, so
    # a retry can never dispatch two real deliveries.
    #
    # @note Confirmed against Lalamove's live v3 sandbox: the key is sent as the
    #   +Request-ID+ HTTP header, not a body field (the API rejects an unknown
    #   +idempotencyKey+ property). Lalamove v3 has **no** native idempotency —
    #   Request-ID is documented as a tracing nonce only — so it provides no
    #   server-side de-dup. Preventing a double booking is therefore the caller's
    #   job: the "required + never auto-retried" contract here, plus a caller-side
    #   guard (e.g. refusing to re-book an order that already has a Lalamove order
    #   id). Passing a stable key still gives one Request-ID per logical order for
    #   tracing across retries.
    #
    # @param quotation_id [String] a quotation id from #create_quotation (required)
    # @param sender [Hash] sender stop details, e.g. +stopId+, +name+, +phone+ (required)
    # @param recipients [Array<Hash>] recipient details per drop-off (required, non-empty)
    # @param idempotency_key [String] a caller-supplied, non-empty unique key (required)
    # @param options [Hash] any other v3 order fields (camelCase), e.g. +isPODEnabled:+
    # @return [Resources::Order]
    #
    # @example
    #   order = client.create_order(
    #     quotation_id: quotation.id,
    #     sender:     { stopId: "s1", name: "Alice", phone: "+639000000000" },
    #     recipients: [{ stopId: "s2", name: "Bob", phone: "+639111111111" }],
    #     idempotency_key: SecureRandom.uuid
    #   )
    #   order.id      # => "..."
    #   order.status  # => "ASSIGNING_DRIVER"
    def create_order(quotation_id:, sender:, recipients:, idempotency_key:, **options)
      require_present!(quotation_id: quotation_id, sender: sender, idempotency_key: idempotency_key)
      require_non_empty!(recipients: recipients)
      # The idempotency key rides as the Request-ID header, NOT a body field: the live v3
      # /orders endpoint rejects an unknown +idempotencyKey+ property ("additionalProperties
      # not allowed"). Request-ID is the only per-request identifier Lalamove documents; it is
      # a tracing nonce, so it gives no server-side de-dup — the "required + never auto-retried"
      # contract plus a caller-side guard remain the real double-booking protection (see @note).
      body = { quotationId: quotation_id, sender: sender, recipients: recipients }.merge(options)
      Resources::Order.new(post("/v3/orders", body, headers: { "Request-ID" => idempotency_key }))
    end

    # Edit a placed order (e.g. change a drop-off). Lalamove allows ONE edit per
    # order; a second edit is refused by Lalamove and surfaced as a ClientError.
    #
    # @param id [String] the order id (required)
    # @param changes [Hash] the v3 fields to change (camelCase), e.g. +stops:+ (required, non-empty)
    # @return [Resources::Order]
    #
    # @example
    #   client.edit_order("o1", stops: [{ stopId: "s2", address: "New drop-off" }])
    def edit_order(id, **changes)
      require_present!(id: id)
      require_non_empty!(changes: changes)
      Resources::Order.new(patch("/v3/orders/#{id}", changes))
    end

    # Cancel a placed order if it is within Lalamove's cancellation policy. Past
    # the window Lalamove refuses, surfaced as a ClientError. Acts on a *real*
    # delivery in production.
    #
    # @param id [String] the order id (required)
    # @return [Object, nil] Lalamove's response, or nil on an empty success body
    #
    # @example
    #   client.cancel_order("o1")
    def cancel_order(id)
      require_present!(id: id)
      delete("/v3/orders/#{id}")
    end

    # Fetch an assigned driver's details for an order.
    #
    # Before a driver is assigned Lalamove returns a "not yet" error, surfaced as
    # a Lalamover::ClientError carrying Lalamove's status and message.
    #
    # @param order_id [String] the order id (required)
    # @param driver_id [String] the driver id (required)
    # @return [Resources::Driver]
    #
    # @example
    #   driver = client.get_driver("o1", "38274")
    #   driver.name   # => "Juan"
    #   driver.phone  # => "+639..."
    def get_driver(order_id, driver_id)
      require_present!(order_id: order_id, driver_id: driver_id)
      Resources::Driver.new(get("/v3/orders/#{order_id}/drivers/#{driver_id}"))
    end

    # Replace an order's driver (e.g. unresponsive or late). The allowed wait is
    # enforced by Lalamove, not here: a change before the window is refused and
    # surfaced as a ClientError. Acts on a *real* delivery in production.
    #
    # @param order_id [String] the order id (required)
    # @param driver_id [String] the current driver id to replace (required)
    # @param options [Hash] other v3 fields (camelCase), e.g. +reason:+ "DRIVER_UNRESPONSIVE"
    # @return [Object, nil] Lalamove's response, or nil on an empty success body
    #
    # @example
    #   client.change_driver("o1", "38274", reason: "DRIVER_UNRESPONSIVE")
    def change_driver(order_id, driver_id, **options)
      require_present!(order_id: order_id, driver_id: driver_id)
      delete("/v3/orders/#{order_id}/drivers/#{driver_id}", options.empty? ? nil : options)
    end

    # Add or raise a priority fee (tip) on an order before a driver accepts it.
    # After acceptance Lalamove refuses, surfaced as a ClientError.
    #
    # @param order_id [String] the order id (required)
    # @param amount [String, Numeric] the priority fee amount (required)
    # @param options [Hash] other v3 fields (camelCase)
    # @return [Object, nil] Lalamove's response, or nil on an empty success body
    #
    # @example
    #   client.add_priority_fee("o1", amount: "20")
    def add_priority_fee(order_id, amount:, **options)
      require_present!(order_id: order_id, amount: amount)
      post("/v3/orders/#{order_id}/priority-fee", { priorityFee: amount }.merge(options))
    end

    # Register a status-callback URL with Lalamove. This only registers the URL;
    # it does not make callbacks arrive in local dev, and the host app must still
    # route and verify inbound webhooks before trusting them (F10).
    #
    # @param url [String] the HTTPS callback URL (required)
    # @return [Object, nil] Lalamove's response, or nil on an empty success body
    #
    # @example
    #   client.set_webhook("https://app.example.com/webhooks/lalamove")
    def set_webhook(url)
      require_present!(url: url)
      patch("/v3/webhook", { url: url })
    end

    private

    def build_connection
      Faraday.new(url: @config.host) do |conn|
        conn.use SignatureMiddleware, @config
        conn.adapter Faraday.default_adapter
      end
    end

    def post(path, data, headers: {})
      request(:post, path, body: { data: data }, headers: headers)
    end

    def get(path)
      request(:get, path)
    end

    def patch(path, data)
      request(:patch, path, body: { data: data })
    end

    def delete(path, data = nil)
      request(:delete, path, body: data ? { data: data } : nil)
    end

    def request(method, path, body: nil, headers: {})
      instrument(method, path) do
        payload = body ? JSON.generate(body) : nil
        response = @connection.run_request(method, path, payload, nil) do |req|
          req.headers["Content-Type"] = "application/json" if payload
          headers.each { |name, value| req.headers[name] = value }
        end
        handle(response)
      end
    rescue Faraday::TimeoutError, Faraday::ConnectionFailed, Faraday::SSLError, Faraday::Error => e
      raise TransportError, "Network error contacting Lalamove: #{e.message}"
    end

    # Emits an ActiveSupport::Notifications event (method and path only — never
    # headers, body, or recipient data) when ActiveSupport is loaded, so a Rails
    # host can log requests via the Railtie. A no-op in plain Ruby.
    def instrument(method, path, &)
      return yield unless defined?(ActiveSupport::Notifications)

      ActiveSupport::Notifications.instrument("request.lalamover", method: method, path: path, &)
    end

    def handle(response)
      status = response.status
      if (200..299).cover?(status)
        body = response.body.to_s
        # A successful mutation (e.g. cancel_order) may return an empty body.
        return nil if body.strip.empty?

        return unwrap(parse_json!(body))
      end

      raise_http_error(status, safe_parse(response.body))
    end

    def raise_http_error(status, body)
      case status
      when 400..499
        raise ClientError.new(error_message(status, body), status: status, body: body)
      when 500..599
        raise ServerError.new("Lalamove server error (HTTP #{status})", status: status, body: body)
      else
        raise TransportError, "Unexpected HTTP status #{status} from Lalamove"
      end
    end

    # Lalamove wraps request and response payloads in a top-level "data" envelope.
    def unwrap(parsed)
      parsed.is_a?(Hash) && parsed.key?("data") ? parsed["data"] : parsed
    end

    def parse_json!(raw)
      JSON.parse(raw.to_s)
    rescue JSON::ParserError
      raise TransportError, "Non-JSON response from Lalamove"
    end

    def safe_parse(raw)
      JSON.parse(raw.to_s)
    rescue JSON::ParserError
      raw
    end

    def error_message(status, body)
      details = extract_error_details(body)
      details ? "Lalamove request failed (HTTP #{status}): #{details}" : "Lalamove request failed (HTTP #{status})"
    end

    def extract_error_details(body)
      return nil unless body.is_a?(Hash)

      errors = body["errors"]
      return nil unless errors.is_a?(Array) && !errors.empty?

      errors.filter_map { |e| e.is_a?(Hash) ? (e["message"] || e["id"]) : e }.join("; ")
    end

    def require_present!(fields)
      fields.each do |name, value|
        raise ValidationError, "#{name} is required" if value.nil? || (value.respond_to?(:empty?) && value.empty?)
      end
    end

    def require_non_empty!(fields)
      fields.each do |name, value|
        raise ValidationError, "#{name} must not be empty" if value.nil? || !value.respond_to?(:empty?) || value.empty?
      end
    end
  end
end
