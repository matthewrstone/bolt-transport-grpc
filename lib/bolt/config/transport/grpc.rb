# frozen_string_literal: true

require 'bolt/config/transport/base'

module Bolt
  class Config
    module Transport
      class GRPC < Base
        OPTIONS = %w[
          port
          username
          password
          tls
          skip_verify
          timeout
        ].freeze

        DEFAULTS = {
          'port' => 9339,
          'tls' => true,
          'skip_verify' => false,
          'timeout' => 10
        }.freeze

        # Pass all config through unfiltered since our keys aren't in
        # Bolt's global TRANSPORT_OPTIONS schema.
        private def filter(unfiltered)
          unfiltered
        end

        # Skip Bolt's built-in schema validation since our options aren't
        # in TRANSPORT_OPTIONS. We do our own validation in the transport's
        # Config class.
        private def validate; end
      end
    end
  end
end
