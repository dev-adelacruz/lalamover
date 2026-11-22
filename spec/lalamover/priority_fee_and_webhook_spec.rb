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

  describe "#add_priority_fee" do
    it "posts the fee as a priorityFee field and returns the response" do
      stub = stub_json(:post, "/v3/orders/o1/priority-fee", status: 200, body: { data: { priorityFee: "20" } })

      result = client.add_priority_fee("o1", amount: "20")

      expect(result["priorityFee"]).to eq("20")
      expect(stub.with { |req| JSON.parse(req.body).dig("data", "priorityFee") == "20" }).to have_been_made
    end

    it "surfaces Lalamove's refusal after driver acceptance as a ClientError" do
      stub_error(:post, "/v3/orders/o1/priority-fee", 422, "Driver already accepted")

      expect { client.add_priority_fee("o1", amount: "20") }
        .to raise_error(Lalamover::ClientError) { |e| expect(e.message).to include("Driver already accepted") }
    end

    it "raises a validation error when the order id is missing" do
      expect { client.add_priority_fee("", amount: "20") }.to raise_error(Lalamover::ValidationError, /order_id/)
    end

    it "raises a validation error when the amount is missing" do
      expect { client.add_priority_fee("o1", amount: nil) }.to raise_error(Lalamover::ValidationError, /amount/)
    end
  end

  describe "#set_webhook" do
    it "patches the webhook URL and returns the response" do
      stub = stub_json(:patch, "/v3/webhook", status: 200, body: { data: { url: "https://app/hooks" } })

      client.set_webhook("https://app/hooks")

      expect(stub.with { |req| JSON.parse(req.body).dig("data", "url") == "https://app/hooks" }).to have_been_made
    end

    it "raises a validation error when the url is missing, before any request" do
      expect { client.set_webhook("") }.to raise_error(Lalamover::ValidationError, /url/)
      expect(a_request(:patch, "#{host}/v3/webhook")).not_to have_been_made
    end
  end
end
