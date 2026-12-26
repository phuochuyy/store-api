# frozen_string_literal: true

class ExpireUnpaidOrdersJob < ApplicationJob
  queue_as :default

  def perform
    Orders::OrderExpiryService.expired.reorder(nil).find_each do |order|
      Orders::OrderExpiryService.expire(order)
    rescue StandardError => e
      # One order must not keep the others from expiring. It is tried again on the next run.
      Rails.logger.error "Order #{order.id} could not expire: #{e.class}: #{e.message}"
      Sentry.capture_exception(e)
    end
  end
end
