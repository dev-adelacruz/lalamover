# frozen_string_literal: true

RSpec.describe Lalamover::Signing do
  # A regression here means Lalamove's scheme changed or the code broke it. The
  # expected signatures are pinned: recomputing them is the whole point.
  let(:secret) { "sk_test_secret" }
  let(:timestamp) { "1700000000000" }

  describe ".string_to_sign" do
    it "joins timestamp, method, path, a blank line, then the body with CRLFs" do
      result = described_class.string_to_sign(
        timestamp: timestamp, method: "POST", path: "/v3/quotations", body: '{"data":{}}'
      )

      expect(result).to eq("1700000000000\r\nPOST\r\n/v3/quotations\r\n\r\n{\"data\":{}}")
    end

    it "upcases the method and defaults the body to empty" do
      result = described_class.string_to_sign(timestamp: timestamp, method: "get", path: "/v3/cities")

      expect(result).to eq("1700000000000\r\nGET\r\n/v3/cities\r\n\r\n")
    end
  end

  describe ".sign" do
    it "pins the HMAC-SHA256 hex for a known POST with a body" do
      signature = described_class.sign(
        secret: secret, timestamp: timestamp, method: "POST", path: "/v3/quotations",
        body: '{"data":{"serviceType":"MOTORCYCLE"}}'
      )

      expect(signature).to eq("32186b35984633d79520ec26d892ca624d20e08a12aa3935250bc9baf56e5de5")
    end

    it "pins the HMAC-SHA256 hex for a known bodiless GET" do
      signature = described_class.sign(
        secret: secret, timestamp: timestamp, method: "GET", path: "/v3/cities"
      )

      expect(signature).to eq("b4a6ab82cf9e5b6349509a429143b0215a407ade28a7df40b668c58767c9efbe")
    end

    it "is lowercase hex" do
      signature = described_class.sign(
        secret: secret, timestamp: timestamp, method: "GET", path: "/v3/cities"
      )

      expect(signature).to match(/\A[0-9a-f]{64}\z/)
    end

    it "changes when the secret changes" do
      a = described_class.sign(secret: "one", timestamp: timestamp, method: "GET", path: "/v3/cities")
      b = described_class.sign(secret: "two", timestamp: timestamp, method: "GET", path: "/v3/cities")

      expect(a).not_to eq(b)
    end
  end
end
