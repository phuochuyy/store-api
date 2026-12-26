# frozen_string_literal: true

module Logs
  # Rack middleware: remembers the id that ActionDispatch::RequestId gave the request.
  class RequestMiddleware
    def initialize(app)
      @app = app
    end

    def call(env)
      Context.request_id = env['action_dispatch.request_id']
      Traces.annotate('request_id' => Context.request_id)
      @app.call(env)
    end
  end
end
