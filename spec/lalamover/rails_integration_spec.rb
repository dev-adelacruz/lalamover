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

  describe Lalamover::Rails::WebhookVerification do
    let(:secret) { "sk_test_secret" }
    let(:api_key) { "pk_test_key" }
    let(:path) { "/webhooks/lalamove" }
    let(:event_data) { { "order" => { "orderId" => "o-123", "status" => "ON_GOING" } } }

    # A minimal controller harness: the concern only needs #request (with
    # #raw_post and #path) and #head, so we avoid booting full ActionController.
    let(:controller_class) do
      Class.new do
        include Lalamover::Rails::WebhookVerification

        attr_reader :request, :rendered_status

        def initialize(request)
          @request = request
        end

        def head(status)
          @rendered_status = status
        end
      end
    end

    def fake_request(body)
      Struct.new(:raw_post, :path).new(body, path)
    end

    def signed_body(overrides = {})
      full = {
        "apiKey" => api_key, "timestamp" => 1_700_000_000, "eventId" => "evt-1",
        "eventType" => "ORDER_STATUS_CHANGED", "eventVersion" => "v3", "data" => event_data
      }.merge(overrides)
      string_to_sign = "#{full["timestamp"]}\r\nPOST\r\n#{path}\r\n\r\n#{JSON.generate(full["data"])}"
      full["signature"] = OpenSSL::HMAC.hexdigest("SHA256", secret, string_to_sign)
      JSON.generate(full)
    end

    around do |example|
      Lalamover.configure do |config|
        config.api_key = api_key
        config.api_secret = secret
        config.market = "PH_MNL"
      end
      example.run
      Lalamover.reset_configuration!
    end

    it "yields the trusted event for a valid webhook and does not render an error" do
      controller = controller_class.new(fake_request(signed_body))

      yielded = nil
      result = controller.verify_lalamove_webhook { |event| yielded = event }

      expect(yielded).to be_a(Lalamover::Resources::WebhookEvent)
      expect(yielded.event_type).to eq("ORDER_STATUS_CHANGED")
      expect(yielded.data).to eq(event_data)
      expect(result).to eq(yielded)
      expect(controller.rendered_status).to be_nil
    end

    it "renders 401 and does not yield when verification fails" do
      forged = JSON.parse(signed_body).merge("signature" => "forged")
      controller = controller_class.new(fake_request(JSON.generate(forged)))

      yielded = false
      result = controller.verify_lalamove_webhook { |_event| yielded = true }

      expect(yielded).to be(false)
      expect(result).to be_nil
      expect(controller.rendered_status).to eq(:unauthorized)
    end

    it "signs against the request's own path" do
      controller = controller_class.new(fake_request(signed_body))
      # The body above was signed for `path`; the fake request reports the same
      # path, so verification passes — proving the concern uses request.path.
      expect { controller.verify_lalamove_webhook }.not_to raise_error
      expect(controller.rendered_status).to be_nil
    end

    # A controller harness that mimics ActionController's single-render guard:
    # calling #head twice raises, as AbstractController::DoubleRenderError would.
    # The #create action follows the documented example verbatim — success
    # response INSIDE the block — so the rejected path renders exactly 401 and
    # never a second time. A trailing unconditional head :ok would double-render.
    let(:single_render_controller_class) do
      Class.new do
        include Lalamover::Rails::WebhookVerification

        attr_reader :request, :rendered_status, :applied_event

        def initialize(request)
          @request = request
        end

        def head(status)
          raise "DoubleRenderError" if @rendered_status

          @rendered_status = status
        end

        def create
          verify_lalamove_webhook do |event|
            @applied_event = event
            head :ok
          end
        end
      end
    end

    it "renders exactly once (200) on the verified path, applying the event" do
      controller = single_render_controller_class.new(fake_request(signed_body))

      expect { controller.create }.not_to raise_error
      expect(controller.rendered_status).to eq(:ok)
      expect(controller.applied_event).to be_a(Lalamover::Resources::WebhookEvent)
    end

    it "renders exactly once (401) on the forged path, without double-rendering" do
      forged = JSON.parse(signed_body).merge("signature" => "forged")
      controller = single_render_controller_class.new(fake_request(JSON.generate(forged)))

      # The documented example is safe only because head :ok lives inside the
      # block; a trailing head :ok would raise DoubleRenderError here (a 500).
      expect { controller.create }.not_to raise_error
      expect(controller.rendered_status).to eq(:unauthorized)
      expect(controller.applied_event).to be_nil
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
