# frozen_string_literal: true

RSpec.describe Lalamover::Configuration do
  # Isolate ENV: clear the four vars before each example and fully restore after,
  # so a value set inside an example never leaks into the rest of the suite.
  around do |example|
    keys = %w[LALAMOVE_API_KEY LALAMOVE_API_SECRET LALAMOVE_MARKET LALAMOVE_ENV]
    saved = ENV.to_hash.slice(*keys)
    keys.each { |k| ENV.delete(k) }
    example.run
  ensure
    keys.each { |k| ENV.delete(k) }
    ENV.update(saved)
  end

  let(:valid) { { api_key: "pk", api_secret: "sk", market: "PH_MNL" } }

  describe "host selection" do
    it "defaults to the sandbox host when no env is set" do
      config = described_class.new(**valid)

      expect(config.env).to eq(:sandbox)
      expect(config.host).to eq(described_class::SANDBOX_HOST)
    end

    it "targets production only on an explicit env: :production" do
      config = described_class.new(**valid, env: :production)

      expect(config.env).to eq(:production)
      expect(config.host).to eq(described_class::PRODUCTION_HOST)
    end

    it "reads production from LALAMOVE_ENV" do
      ENV["LALAMOVE_ENV"] = "production"

      expect(described_class.new(**valid).env).to eq(:production)
    end

    it "rejects an unknown env instead of assuming production" do
      expect { described_class.new(**valid, env: "prod") }
        .to raise_error(Lalamover::ConfigurationError, /Unknown environment/)
    end
  end

  describe "sources" do
    it "reads credentials from the environment" do
      ENV.update("LALAMOVE_API_KEY" => "pk_env", "LALAMOVE_API_SECRET" => "sk_env", "LALAMOVE_MARKET" => "SG_SIN")

      config = described_class.new

      expect(config.api_key).to eq("pk_env")
      expect(config.market).to eq("SG_SIN")
    end

    it "accepts a configuration block, overriding the environment" do
      ENV["LALAMOVE_MARKET"] = "SG_SIN"

      config = described_class.new do |c|
        c.api_key = "pk"
        c.api_secret = "sk"
        c.market = "PH_MNL"
      end

      expect(config.market).to eq("PH_MNL")
    end
  end

  describe "validation" do
    it "names a missing key and secret" do
      expect { described_class.new(market: "PH_MNL") }
        .to raise_error(Lalamover::ConfigurationError, /api_key.*api_secret/m)
    end

    it "names a missing market" do
      expect { described_class.new(api_key: "pk", api_secret: "sk") }
        .to raise_error(Lalamover::ConfigurationError, /market/)
    end
  end

  describe "secret safety" do
    it "does not expose the secret in its string representation" do
      config = described_class.new(**valid, api_secret: "super-secret-value")

      expect(config.to_s).not_to include("super-secret-value")
      expect(config.inspect).not_to include("super-secret-value")
    end
  end
end
