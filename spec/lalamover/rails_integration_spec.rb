# frozen_string_literal: true

require "tmpdir"
require "stringio"
require "rails"
require "rails/generators"
require "lalamover/railtie"
require "generators/lalamover/install_generator"

# Exercises the optional Rails layer with Rails loaded in-process. The companion
# plain_ruby_load_spec proves a non-Rails require stays free of all this.
RSpec.describe "Rails integration" do
  describe "request instrumentation" do
    let(:client) { Lalamover::Client.new(api_key: "pk_test", api_secret: "sk_test", market: "PH_MNL") }

    it "emits a request.lalamover event carrying only the method and path" do
      stub_request(:get, "https://rest.sandbox.lalamove.com/v3/cities")
        .to_return(status: 200, body: '{"data":[]}', headers: { "Content-Type" => "application/json" })

      events = []
      subscriber = ActiveSupport::Notifications.subscribe("request.lalamover") do |*args|
        events << ActiveSupport::Notifications::Event.new(*args)
      end

      client.get_city_info
      ActiveSupport::Notifications.unsubscribe(subscriber)

      expect(events.length).to eq(1)
      # Method and path only — nothing that could carry a secret or phone number.
      expect(events.first.payload).to eq(method: :get, path: "/v3/cities")
    end
  end

  describe Lalamover::Railtie do
    it "is a Rails::Railtie" do
      expect(described_class.ancestors).to include(Rails::Railtie)
    end

    it "registers a logging initializer" do
      expect(described_class.initializers.map(&:name)).to include("lalamover.logging")
    end
  end

  describe Lalamover::Generators::InstallGenerator do
    around do |example|
      Dir.mktmpdir { |dir| (@dest = dir) && example.run }
    end

    it "writes a config initializer that calls Lalamover.configure" do
      silence_stdout { described_class.start([], destination_root: @dest) }

      path = File.join(@dest, "config", "initializers", "lalamover.rb")
      expect(File).to exist(path)
      contents = File.read(path)
      expect(contents).to include("Lalamover.configure")
      expect(contents).to include("config.api_key")
      expect(contents).to include("config.api_secret")
    end

    def silence_stdout
      original = $stdout
      $stdout = StringIO.new
      yield
    ensure
      $stdout = original
    end
  end
end
