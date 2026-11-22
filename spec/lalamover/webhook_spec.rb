# frozen_string_literal: true

require "json"
require "openssl"

RSpec.describe Lalamover::Webhook do
  # These fixtures are self-generated: we build a sample payload and sign it here
  # with the documented formula and a known test secret, then assert .verify
  # accepts it and rejects every mutation. This proves the gem's own round-trip is
  # internally consistent and matches the documented scheme — it is NOT a payload
  # recorded from Lalamove, so it does not prove live interop. The scheme itself
  # (string-to-sign, data-only body, no header) is confirmed from Lalamove's docs.
  let(:secret) { "sk_test_secret" }
  let(:api_key) { "pk_test_key" }
  let(:path) { "/webhooks/lalamove" }

  let(:event_data) do
    { "updatedAt" => "2026-11-22T10:00:00Z",
      "order" => { "orderId" => "o-123", "status" => "ON_GOING" } }
  end

  let(:payload) do
    {
      "apiKey" => api_key,
      "timestamp" => 1_700_000_000,
      "eventId" => "evt-1",
      "eventType" => "ORDER_STATUS_CHANGED",
      "eventVersion" => "v3",
      "data" => event_data
    }
  end

  # Sign exactly as Lalamove does: TIMESTAMP\r\nPOST\r\nPATH\r\n\r\nBODY, where
  # BODY is the data object re-serialized as compact JSON.
  def sign(payload, secret:, path:)
    string_to_sign = "#{payload["timestamp"]}\r\nPOST\r\n#{path}\r\n\r\n#{JSON.generate(payload["data"])}"
    OpenSSL::HMAC.hexdigest("SHA256", secret, string_to_sign)
  end

  def signed_body(overrides = {}, sign_with: secret, sign_path: path)
    full = payload.merge(overrides)
    full["signature"] = sign(full, secret: sign_with, path: sign_path)
    JSON.generate(full)
  end

  def verify(body)
    described_class.verify(body: body, path: path, secret: secret, api_key: api_key)
  end

  describe ".verify" do
    it "accepts a correctly signed payload and returns a trusted event" do
      event = verify(signed_body)

      expect(event).to be_a(Lalamover::Resources::WebhookEvent)
      expect(event.event_type).to eq("ORDER_STATUS_CHANGED")
      expect(event.event_version).to eq("v3")
      expect(event.event_id).to eq("evt-1")
      expect(event.timestamp).to eq(1_700_000_000)
      expect(event.updated_at).to eq("2026-11-22T10:00:00Z")
      expect(event.data).to eq(event_data)
    end

    it "reuses the outbound Signing formula (data-only body, literal POST)" do
      expected = Lalamover::Signing.sign(
        secret: secret, timestamp: "1700000000", method: "POST",
        path: path, body: JSON.generate(event_data)
      )
      body = signed_body
      expect(JSON.parse(body)["signature"]).to eq(expected)
      expect { verify(body) }.not_to raise_error
    end

    it "rejects a tampered body (data changed after signing)" do
      body = signed_body
      tampered = JSON.parse(body)
      tampered["data"]["order"]["status"] = "CANCELLED"

      expect { verify(JSON.generate(tampered)) }
        .to raise_error(Lalamover::WebhookError, /signature does not match/)
    end

    it "rejects a wrong/forged signature" do
      body = JSON.parse(signed_body).merge("signature" => "deadbeef")
      expect { verify(JSON.generate(body)) }
        .to raise_error(Lalamover::WebhookError, /signature does not match/)
    end

    it "rejects a signature computed for a different path" do
      body = signed_body({}, sign_path: "/some/other/path")
      expect { verify(body) }.to raise_error(Lalamover::WebhookError, /signature does not match/)
    end

    it "rejects a signature computed with a different secret" do
      body = signed_body({}, sign_with: "sk_wrong")
      expect { verify(body) }.to raise_error(Lalamover::WebhookError, /signature does not match/)
    end

    it "rejects a mismatched apiKey before checking the signature" do
      body = signed_body({ "apiKey" => "pk_someone_else" })
      expect { verify(body) }.to raise_error(Lalamover::WebhookError, /apiKey does not match/)
    end

    it "rejects a changed timestamp (it is part of the signed string)" do
      body = JSON.parse(signed_body)
      body["timestamp"] = 1_700_000_999
      expect { verify(JSON.generate(body)) }
        .to raise_error(Lalamover::WebhookError, /signature does not match/)
    end

    it "rejects a non-JSON body" do
      expect { verify("not json at all") }
        .to raise_error(Lalamover::WebhookError, /not valid JSON/)
    end

    it "rejects a JSON body that is not an object" do
      expect { verify("[1, 2, 3]") }
        .to raise_error(Lalamover::WebhookError, /not a JSON object/)
    end

    %w[apiKey timestamp signature data].each do |field|
      it "rejects a payload missing #{field}" do
        body = JSON.parse(signed_body)
        body.delete(field)
        expect { verify(JSON.generate(body)) }
          .to raise_error(Lalamover::WebhookError, /missing required field/)
      end
    end
  end
end
