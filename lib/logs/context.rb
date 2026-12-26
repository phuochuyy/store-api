# frozen_string_literal: true

module Logs
  # Rails empties it after each request. Apart from Current, which reloads with the app's code and
  # is therefore out of reach for lines written while Rails starts.
  class Context < ActiveSupport::CurrentAttributes
    attribute :request_id
  end
end
