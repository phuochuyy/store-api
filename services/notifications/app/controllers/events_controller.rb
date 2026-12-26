class EventsController < ApplicationController
  # Answers the same when the event had arrived before, so the store can safely send it again.
  def create
    event = request.request_parameters.slice('uuid', 'name', 'payload', 'admin_ids', 'occurred_at')
    return render_unknown(event['name']) unless Announcer.knows?(event['name'])

    Event.receive(**event.symbolize_keys, request_id: request.request_id)
    head :no_content
  end

  private

  # The store is newer than this service: deploy the service first.
  def render_unknown(name)
    render json: { success: false, message: "Unknown event: #{name}" }, status: :unprocessable_content
  end
end
