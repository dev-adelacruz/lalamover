# frozen_string_literal: true

require_relative "lib/lalamover/version"

Gem::Specification.new do |spec|
  spec.name = "lalamover"
  spec.version = Lalamover::VERSION
  spec.authors = ["Lalamover maintainers"]

  spec.summary = "Ruby client for the Lalamove v3 delivery API."
  spec.description = "A reusable Ruby gem that wraps the Lalamove v3 delivery " \
                     "API so any Ruby or Rails app can price, place, track, and " \
                     "cancel deliveries without hand-rolling HMAC request " \
                     "signing. A pure-Ruby core with an optional Rails " \
                     "integration layer. Internal tooling, distributed as a " \
                     "private gem."
  spec.homepage = "https://github.com/dev-adelacruz/lalamover"
  spec.required_ruby_version = ">= 3.2"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["rubygems_mfa_required"] = "true"

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  gemspec = File.basename(__FILE__)
  spec.files = IO.popen(%w[git ls-files -z], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true).reject do |f|
      (f == gemspec) ||
        f.start_with?(*%w[bin/ test/ spec/ features/ docs/ .git .github appveyor Gemfile])
    end
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  # HTTP client. Signing uses the Ruby stdlib (openssl/securerandom/json), so no
  # extra crypto dependency. The Rails layer (M3) stays a development dependency.
  spec.add_dependency "faraday", "~> 2.0"
end
