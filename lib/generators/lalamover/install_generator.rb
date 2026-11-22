# frozen_string_literal: true

require "rails/generators"

module Lalamover
  module Generators
    # Writes config/initializers/lalamover.rb into a host Rails app. Run with
    # +rails g lalamover:install+. The generated initializer calls
    # +Lalamover.configure+ to build the default client from the environment.
    class InstallGenerator < ::Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      desc "Creates a Lalamover initializer at config/initializers/lalamover.rb"

      def copy_initializer
        copy_file "lalamover.rb", "config/initializers/lalamover.rb"
      end
    end
  end
end
