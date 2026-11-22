# frozen_string_literal: true

require "rbconfig"

# The pure-Ruby core must load zero Rails code. Because other specs in this suite
# load Rails in-process, this check runs in a FRESH child process that requires
# only "lalamover" and asserts no Rails/ActiveSupport constant appears.
RSpec.describe "plain-Ruby load" do
  it "loads no Rails code when lalamover is required in a fresh process" do
    includes = $LOAD_PATH.flat_map { |path| ["-I", path] }
    script = <<~RUBY
      require "lalamover"
      leaks = []
      leaks << "Rails"        if defined?(Rails)
      leaks << "ActiveSupport" if defined?(ActiveSupport)
      leaks << "Lalamover::Railtie" if Lalamover.const_defined?(:Railtie)
      if leaks.empty?
        exit 0
      else
        warn "Rails code leaked into a plain-Ruby require: \#{leaks.join(", ")}"
        exit 1
      end
    RUBY

    loaded_cleanly = system(RbConfig.ruby, *includes, "-e", script)

    expect(loaded_cleanly).to be(true)
  end
end
