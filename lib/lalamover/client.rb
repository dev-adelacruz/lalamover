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

    private

    def build_connection
      Faraday.new(url: @config.host) do |conn|
        conn.use SignatureMiddleware, @config
        conn.adapter Faraday.default_adapter
      end
    end

    def post(path, data)
      request(:post, path, body: { data: data })
    end

    def get(path)
      request(:get, path)
    end

    def request(method, path, body: nil)
      payload = body ? JSON.generate(body) : nil
      response = @connection.run_request(method, path, payload, nil) do |req|
        req.headers["Content-Type"] = "application/json" if payload
      end
      handle(response)
    rescue Faraday::TimeoutError, Faraday::ConnectionFailed, Faraday::SSLError, Faraday::Error => e
      raise TransportError, "Network error contacting Lalamove: #{e.message}"
    end

    def handle(response)
      status = response.status
      return unwrap(parse_json!(response.body)) if (200..299).cover?(status)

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
