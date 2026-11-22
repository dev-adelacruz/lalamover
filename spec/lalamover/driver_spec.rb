# frozen_string_literal: true

RSpec.describe Lalamover::Client do
  let(:client) { described_class.new(api_key: "pk_test", api_secret: "sk_test", market: "PH_MNL") }
  let(:host) { "https://rest.sandbox.lalamove.com" }

  def stub_json(method, path, status:, body:)
    stub_request(method, "#{host}#{path}").to_return(
      status: status, body: JSON.generate(body), headers: { "Content-Type" => "application/json" }
    )
  end

  def stub_error(method, path, status, message)
    stub_json(method, path, status: status, body: { errors: [{ message: message }] })
  end

  describe "#get_driver" do
    it "returns a Driver with details" do
      stub_json(:get, "/v3/orders/o1/drivers/38274", status: 200, body: {
                  data: { driverId: "38274", name: "Juan", phone: "+639170000000", plateNumber: "ABC123",
                          coordinates: { lat: "14.5", lng: "121.0" } }
                })

      driver = client.get_driver("o1", "38274")

      expect(driver).to be_a(Lalamover::Resources::Driver)
      expect(driver.id).to eq("38274")
      expect(driver.name).to eq("Juan")
      expect(driver.plate_number).to eq("ABC123")
      expect(driver.coordinates["lat"]).to eq("14.5")
    end

    it "surfaces Lalamove's 'no driver yet' as a typed ClientError" do
      stub_error(:get, "/v3/orders/o1/drivers/0", 404, "No driver assigned yet")

      expect { client.get_driver("o1", "0") }.to raise_error(Lalamover::ClientError) do |error|
        expect(error.status).to eq(404)
        expect(error.message).to include("No driver assigned yet")
      end
    end

    it "raises a validation error when the order id is missing" do
      expect { client.get_driver("", "38274") }.to raise_error(Lalamover::ValidationError, /order_id/)
    end

    it "raises a validation error when the driver id is missing" do
      expect { client.get_driver("o1", nil) }.to raise_error(Lalamover::ValidationError, /driver_id/)
    end
  end

  describe "#change_driver" do
    it "deletes the current driver, forwarding the reason, and returns the response" do
      stub = stub_json(:delete, "/v3/orders/o1/drivers/38274", status: 200, body: { data: { driverId: "99999" } })

      result = client.change_driver("o1", "38274", reason: "DRIVER_UNRESPONSIVE")

      expect(result["driverId"]).to eq("99999")
      expect(stub.with { |req| JSON.parse(req.body).dig("data", "reason") == "DRIVER_UNRESPONSIVE" })
        .to have_been_made
    end

    it "sends no body when no options are given" do
      stub = stub_request(:delete, "#{host}/v3/orders/o1/drivers/38274").to_return(status: 200, body: "")

      expect(client.change_driver("o1", "38274")).to be_nil
      expect(stub.with { |req| req.body.nil? || req.body.empty? }).to have_been_made
    end

    it "surfaces Lalamove's refusal before the allowed wait as a ClientError" do
      stub_error(:delete, "/v3/orders/o1/drivers/38274", 422, "Cannot change driver yet")

      expect { client.change_driver("o1", "38274", reason: "DRIVER_LATE") }
        .to raise_error(Lalamover::ClientError) { |e| expect(e.message).to include("Cannot change driver yet") }
    end

    it "raises a validation error when the driver id is missing" do
      expect { client.change_driver("o1", "") }.to raise_error(Lalamover::ValidationError, /driver_id/)
    end
  end
end
