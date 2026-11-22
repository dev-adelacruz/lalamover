# frozen_string_literal: true

RSpec.describe Lalamover::Client do
  let(:client) { described_class.new(api_key: "pk_test", api_secret: "sk_test", market: "PH_MNL") }
  let(:host) { "https://rest.sandbox.lalamove.com" }
  let(:stops) do
    [
      { coordinates: { lat: "14.5995", lng: "120.9842" }, address: "Manila City Hall" },
      { coordinates: { lat: "14.5547", lng: "121.0244" }, address: "Makati CBD" }
    ]
  end

  def stub_json(method, path, status:, body:)
    stub_request(method, "#{host}#{path}").to_return(
      status: status, body: JSON.generate(body), headers: { "Content-Type" => "application/json" }
    )
  end

  describe "signed headers" do
    it "attaches the hmac Authorization, Market, and a unique Request-ID" do
      stub = stub_json(:get, "/v3/cities", status: 200, body: { data: [] })

      client.get_city_info

      expect(stub.with do |req|
        req.headers["Authorization"] =~ /\Ahmac pk_test:\d+:[0-9a-f]{64}\z/ &&
          req.headers["Market"] == "PH_MNL" &&
          !req.headers["Request-Id"].to_s.empty?
      end).to have_been_made
    end
  end

  describe "#create_quotation" do
    it "wraps the body in a data envelope and returns a Quotation" do
      stub = stub_json(:post, "/v3/quotations", status: 201, body: {
                         data: {
                           quotationId: "q1",
                           priceBreakdown: { total: "99.00", currency: "PHP" },
                           distance: { value: "7000" }
                         }
                       })

      quotation = client.create_quotation(service_type: "MOTORCYCLE", stops: stops)

      expect(quotation).to be_a(Lalamover::Resources::Quotation)
      expect(quotation.id).to eq("q1")
      expect(quotation.price).to eq("99.00")
      expect(quotation.currency).to eq("PHP")
      expect(stub.with do |req|
        body = JSON.parse(req.body)
        body.key?("data") && body.dig("data", "serviceType") == "MOTORCYCLE" && body.dig("data", "stops").length == 2
      end).to have_been_made
    end

    it "raises a validation error naming service_type when it is missing" do
      expect { client.create_quotation(service_type: nil, stops: stops) }
        .to raise_error(Lalamover::ValidationError, /service_type/)
      expect(a_request(:post, "#{host}/v3/quotations")).not_to have_been_made
    end

    it "raises a validation error when stops is empty, before any request" do
      expect { client.create_quotation(service_type: "MOTORCYCLE", stops: []) }
        .to raise_error(Lalamover::ValidationError, /stops/)
      expect(a_request(:post, "#{host}/v3/quotations")).not_to have_been_made
    end
  end

  describe "#get_quotation" do
    it "fetches by id and returns a Quotation" do
      stub_json(:get, "/v3/quotations/q1", status: 200, body: { data: { quotationId: "q1" } })

      expect(client.get_quotation("q1").id).to eq("q1")
    end

    it "raises a validation error when id is missing" do
      expect { client.get_quotation("") }.to raise_error(Lalamover::ValidationError, /id/)
    end
  end

  describe "#get_order" do
    it "fetches by id and returns an Order with its status" do
      stub_json(:get, "/v3/orders/o1", status: 200, body: { data: { orderId: "o1", status: "ON_GOING" } })

      order = client.get_order("o1")

      expect(order).to be_a(Lalamover::Resources::Order)
      expect(order.status).to eq("ON_GOING")
    end

    it "raises a validation error when id is missing" do
      expect { client.get_order(nil) }.to raise_error(Lalamover::ValidationError, /id/)
    end
  end

  describe "#get_city_info" do
    it "returns an array of City value objects" do
      stub_json(:get, "/v3/cities", status: 200, body: {
                  data: [{ locode: "PH_MNL", name: "Manila", services: [{ key: "MOTORCYCLE" }] }]
                })

      cities = client.get_city_info

      expect(cities.first).to be_a(Lalamover::Resources::City)
      expect(cities.first.locode).to eq("PH_MNL")
      expect(cities.first.services.first["key"]).to eq("MOTORCYCLE")
    end
  end

  describe "error mapping" do
    it "maps a 4xx to a ClientError carrying status and parsed body" do
      stub_json(:get, "/v3/orders/missing", status: 404,
                                            body: { errors: [{ id: "ERR_NOT_FOUND", message: "Order not found" }] })

      expect { client.get_order("missing") }.to raise_error(Lalamover::ClientError) do |error|
        expect(error.status).to eq(404)
        expect(error.message).to include("Order not found")
        expect(error.body).to be_a(Hash)
      end
    end

    it "maps an authentication failure (401) to a ClientError, not a crash" do
      stub_json(:get, "/v3/cities", status: 401, body: { errors: [{ id: "ERR_INVALID_SIGNATURE" }] })

      expect { client.get_city_info }.to raise_error(Lalamover::ClientError) { |e| expect(e.status).to eq(401) }
    end

    it "maps a 5xx to a ServerError" do
      stub_json(:get, "/v3/cities", status: 503, body: { errors: [] })

      expect { client.get_city_info }.to raise_error(Lalamover::ServerError) { |e| expect(e.status).to eq(503) }
    end

    it "maps a non-JSON 200 body to a TransportError, not a silent nil" do
      stub_request(:get, "#{host}/v3/cities").to_return(status: 200, body: "<html>maintenance</html>")

      expect { client.get_city_info }.to raise_error(Lalamover::TransportError, /Non-JSON/)
    end

    it "maps a network timeout to a TransportError" do
      stub_request(:get, "#{host}/v3/cities").to_timeout

      expect { client.get_city_info }.to raise_error(Lalamover::TransportError, /Network error/)
    end

    it "maps any other Faraday error to a TransportError via the backstop rescue" do
      stub_request(:get, "#{host}/v3/cities").to_raise(Faraday::Error.new("adapter blew up"))

      expect { client.get_city_info }.to raise_error(Lalamover::TransportError, /Network error/)
    end
  end
end
