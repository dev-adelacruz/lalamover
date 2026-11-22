# frozen_string_literal: true

source "https://rubygems.org"

# Specify your gem's dependencies in lalamover.gemspec
gemspec

gem "irb"
gem "rake", "~> 13.0"

gem "rspec", "~> 3.0"

gem "rubocop", "~> 1.21"

# HTTP mocking and recorded sandbox interactions for the client specs.
gem "vcr", "~> 6.0"
gem "webmock", "~> 3.0"

# Rails is an optional development/test dependency only, used to exercise the
# Railtie, the install generator, and ActiveSupport::Notifications logging. We
# depend on `railties` (which pulls in `activesupport`) rather than full `rails`:
# it provides Rails::Railtie, Rails::Generators, and ActiveSupport::Notifications
# — everything the Rails layer needs — while keeping the dev footprint small. The
# core gemspec never depends on Rails.
gem "railties", ">= 6.1"
