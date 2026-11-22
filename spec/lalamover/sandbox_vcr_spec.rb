# frozen_string_literal: true

# Recorded sandbox happy paths, replayed from cassettes. Each cassette holds one
# documented v3 response shape so the full parse-and-wrap path is exercised
# without live credentials.
RSpec.describe "Lalamover::Client sandbox round-trips", :vcr do
  let(:client) { Lalamover::Client.new(api_key: "pk_test", api_secret: "sk_test", market: "PH_MNL") }
  let(:stops) do
    [
      { coordinates: { lat: "14.5995", lng: "120.9842" }, address: "Manila City Hall" },
      { coordinates: { lat: "14.5547", lng: "121.0244" }, address: "Makati CBD" }
    ]
  end

  it "get_city_info returns at least one city with its service types", vcr: { cassette_name: "get_city_info" } do
    cities = client.get_city_info

    expect(cities).not_to be_empty
    expect(cities.first.locode).to eq("PH_MNL")
    expect(cities.first.services).not_to be_empty
  end

  it "create_quotation returns an id, price, and distance", vcr: { cassette_name: "create_quotation" } do
    quotation = client.create_quotation(service_type: "MOTORCYCLE", stops: stops)

    expect(quotation.id).to eq("2797137318281318402")
    expect(quotation.price).to eq("99.00")
    expect(quotation.distance["value"]).to eq("7000")
  end

  it "get_quotation returns the same quotation by id", vcr: { cassette_name: "get_quotation" } do
    quotation = client.get_quotation("2797137318281318402")

    expect(quotation.id).to eq("2797137318281318402")
    expect(quotation.currency).to eq("PHP")
  end

  it "get_order returns the order's current status", vcr: { cassette_name: "get_order" } do
    order = client.get_order("0a9b3e2c-9f5a-4e7b-8c21-1d2e3f4a5b6c")

    expect(order.id).to eq("0a9b3e2c-9f5a-4e7b-8c21-1d2e3f4a5b6c")
    expect(order.status).to eq("ON_GOING")
  end

  it "create_order returns a placed order id and status", vcr: { cassette_name: "create_order" } do
    order = client.create_order(
      quotation_id: "2797137318281318402",
      sender: { stopId: "s1", name: "Alice", phone: "+639000000000" },
      recipients: [{ stopId: "s2", name: "Bob", phone: "+639111111111" }],
      idempotency_key: "idem-abc-123"
    )

    expect(order.id).to eq("0a9b3e2c-9f5a-4e7b-8c21-1d2e3f4a5b6c")
    expect(order.status).to eq("ASSIGNING_DRIVER")
  end

  it "cancel_order succeeds on a cancellable order", vcr: { cassette_name: "cancel_order" } do
    expect(client.cancel_order("0a9b3e2c-9f5a-4e7b-8c21-1d2e3f4a5b6c")).to be_nil
  end
end
