# frozen_string_literal: true

RSpec.describe "Lalamover error hierarchy" do
  it "roots every error at Lalamover::Error" do
    [Lalamover::ConfigurationError, Lalamover::ValidationError, Lalamover::ClientError,
     Lalamover::ServerError, Lalamover::TransportError].each do |klass|
      expect(klass.ancestors).to include(Lalamover::Error)
    end
  end

  it "carries status and body on a ClientError" do
    error = Lalamover::ClientError.new("boom", status: 422, body: { "errors" => [] })

    expect(error.status).to eq(422)
    expect(error.body).to eq({ "errors" => [] })
  end

  it "carries status and body on a ServerError" do
    error = Lalamover::ServerError.new("boom", status: 500, body: "oops")

    expect(error.status).to eq(500)
    expect(error.body).to eq("oops")
  end
end
