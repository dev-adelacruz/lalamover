# frozen_string_literal: true

RSpec.describe Lalamover::Client do
  let(:client) { described_class.new(api_key: "pk_test", api_secret: "sk_test", market: "PH_MNL") }
  let(:host) { "https://rest.sandbox.lalamove.com" }
  let(:sender) { { stopId: "s1", name: "Alice", phone: "+639000000000" } }
  let(:recipients) { [{ stopId: "s2", name: "Bob", phone: "+639111111111" }] }

  def stub_json(method, path, status:, body:)
    stub_request(method, "#{host}#{path}").to_return(
      status: status, body: JSON.generate(body), headers: { "Content-Type" => "application/json" }
    )
  end

  def stub_error(method, path, status, message)
    stub_json(method, path, status: status, body: { errors: [{ message: message }] })
  end

  describe "#create_order" do
    it "posts the order and returns an Order" do
      stub = stub_json(:post, "/v3/orders", status: 201, body: {
                         data: { orderId: "o1", status: "ASSIGNING_DRIVER", shareLink: "https://share/PH1" }
                       })

      order = client.create_order(
        quotation_id: "q1", sender: sender, recipients: recipients, idempotency_key: "idem-123"
      )

      expect(order).to be_a(Lalamover::Resources::Order)
      expect(order.id).to eq("o1")
      expect(order.status).to eq("ASSIGNING_DRIVER")
      expect(order.share_link).to eq("https://share/PH1")
      expect(stub).to have_been_made
    end

    it "sends the idempotency key as the Request-ID header, never an idempotencyKey body field" do
      stub = stub_json(:post, "/v3/orders", status: 201, body: { data: { orderId: "o1" } })

      client.create_order(
        quotation_id: "q1", sender: sender, recipients: recipients, idempotency_key: "idem-xyz"
      )

      # The live v3 /orders endpoint rejects an unknown idempotencyKey property, so the key must
      # ride as the Request-ID header (and override the middleware's default UUID), never the body.
      expect(stub.with do |req|
        body = JSON.parse(req.body)
        req.headers["Request-Id"] == "idem-xyz" &&
          !body["data"].key?("idempotencyKey") &&
          body.dig("data", "quotationId") == "q1" &&
          body.dig("data", "recipients").length == 1
      end).to have_been_made
    end

    it "raises a validation error when the idempotency key is missing, before any request" do
      expect do
        client.create_order(quotation_id: "q1", sender: sender, recipients: recipients, idempotency_key: "")
      end.to raise_error(Lalamover::ValidationError, /idempotency_key/)
      expect(a_request(:post, "#{host}/v3/orders")).not_to have_been_made
    end

    it "raises a validation error when the quotation id is missing, before any request" do
      expect do
        client.create_order(quotation_id: nil, sender: sender, recipients: recipients, idempotency_key: "k")
      end.to raise_error(Lalamover::ValidationError, /quotation_id/)
      expect(a_request(:post, "#{host}/v3/orders")).not_to have_been_made
    end

    it "raises a validation error when recipients is empty, before any request" do
      expect do
        client.create_order(quotation_id: "q1", sender: sender, recipients: [], idempotency_key: "k")
      end.to raise_error(Lalamover::ValidationError, /recipients/)
      expect(a_request(:post, "#{host}/v3/orders")).not_to have_been_made
    end

    it "never auto-retries the POST: one timeout yields one request and a TransportError" do
      stub = stub_request(:post, "#{host}/v3/orders").to_timeout

      expect do
        client.create_order(quotation_id: "q1", sender: sender, recipients: recipients, idempotency_key: "k")
      end.to raise_error(Lalamover::TransportError)
      expect(stub).to have_been_made.once
    end
  end

  describe "#edit_order" do
    it "patches the order with the changes and returns an Order" do
      stub = stub_json(:patch, "/v3/orders/o1", status: 200, body: { data: { orderId: "o1", status: "ON_GOING" } })

      order = client.edit_order("o1", stops: [{ stopId: "s2", address: "New drop-off" }])

      expect(order.status).to eq("ON_GOING")
      expect(stub.with { |req| JSON.parse(req.body).dig("data", "stops").first["address"] == "New drop-off" })
        .to have_been_made
    end

    it "surfaces Lalamove's refusal of a second edit as a ClientError" do
      stub_error(:patch, "/v3/orders/o1", 422, "Order already edited")

      expect { client.edit_order("o1", stops: []) }.to raise_error(Lalamover::ClientError) do |error|
        expect(error.status).to eq(422)
        expect(error.message).to include("Order already edited")
      end
    end

    it "raises a validation error when id is missing" do
      expect { client.edit_order("", stops: []) }.to raise_error(Lalamover::ValidationError, /id/)
    end

    it "raises a validation error when there are no changes" do
      expect { client.edit_order("o1") }.to raise_error(Lalamover::ValidationError, /changes/)
    end
  end

  describe "#cancel_order" do
    it "deletes the order and returns nil on an empty success body" do
      stub = stub_request(:delete, "#{host}/v3/orders/o1").to_return(status: 200, body: "")

      expect(client.cancel_order("o1")).to be_nil
      expect(stub).to have_been_made
    end

    it "surfaces Lalamove's refusal past the cancellation window as a ClientError" do
      stub_error(:delete, "/v3/orders/o1", 409, "Past cancellation window")

      expect { client.cancel_order("o1") }.to raise_error(Lalamover::ClientError) do |error|
        expect(error.status).to eq(409)
        expect(error.message).to include("Past cancellation window")
      end
    end

    it "raises a validation error when id is missing" do
      expect { client.cancel_order(nil) }.to raise_error(Lalamover::ValidationError, /id/)
    end
  end
end
