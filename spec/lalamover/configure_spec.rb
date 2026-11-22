# frozen_string_literal: true

RSpec.describe "Lalamover.configure" do
  after { Lalamover.reset_configuration! }

  it "builds a usable default client from a block" do
    Lalamover.configure do |config|
      config.api_key = "pk_test"
      config.api_secret = "sk_test"
      config.market = "PH_MNL"
    end

    expect(Lalamover.client).to be_a(Lalamover::Client)
    expect(Lalamover.client.config.market).to eq("PH_MNL")
    expect(Lalamover.client.config.production?).to be(false)
  end

  it "returns the same default client instance across threads" do
    Lalamover.configure do |config|
      config.api_key = "pk_test"
      config.api_secret = "sk_test"
      config.market = "PH_MNL"
    end

    clients = Array.new(8).map { Thread.new { Lalamover.client } }.map(&:value)

    expect(clients.uniq.length).to eq(1)
  end

  it "raises a ConfigurationError when used before configure" do
    Lalamover.reset_configuration!

    expect { Lalamover.client }.to raise_error(Lalamover::ConfigurationError, /not configured/)
  end

  it "reports whether it has been configured" do
    Lalamover.reset_configuration!
    expect(Lalamover.configured?).to be(false)

    Lalamover.configure do |c|
      c.api_key = "k"
      c.api_secret = "s"
      c.market = "PH_MNL"
    end
    expect(Lalamover.configured?).to be(true)
  end

  it "propagates a configuration error (e.g. missing secret) from the block" do
    expect do
      Lalamover.configure do |c|
        c.api_key = "k"
        c.market = "PH_MNL"
      end
    end.to raise_error(Lalamover::ConfigurationError, /api_secret/)
  end
end
