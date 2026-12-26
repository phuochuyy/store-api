# frozen_string_literal: true

module Api
  module V1
    module Orders
      # The history of an order. Its customer sees it without what is internal to the shop.
      class EventsController < Api::V1::BaseController
        MAX_NOTE = 2000

        # Authorized before the lookup, so a customer gets 403 without the order being looked up.
        before_action -> { authorize!(:add_note, Order) }, only: :create
        before_action :set_order

        # GET /api/v1/orders/:order_id/events, oldest first
        def index
          events = @order.events.order(:id)
          events = current_user.admin? ? events.includes(:actor) : events.for_customer

          render_success({ events: events.map { |event| serialize(event) } }, 'Order history retrieved successfully')
        end

        # POST /api/v1/orders/:order_id/notes
        def create
          note = params[:note].to_s.strip
          return render_error('Note is required', :unprocessable_content) if note.empty?
          if note.length > MAX_NOTE
            return render_error("Note is too long (maximum is #{MAX_NOTE} characters)", :unprocessable_content)
          end

          event = @order.events.create!(event: 'note', actor: current_user, details: { note: note })
          render_success({ event: serialize(event) }, 'Note added successfully', :created)
        end

        private

        # Another customer's order answers 404, not 403, so its existence is not confirmed.
        def set_order
          @order = policy_scope(Order).find_by(id: params[:order_id])
          render_error('Order not found', :not_found) unless @order
        end

        def serialize(event)
          serializer = OrderEventSerializer.new(event)
          current_user.admin? ? serializer.as_admin_json : serializer.as_json
        end
      end
    end
  end
end
