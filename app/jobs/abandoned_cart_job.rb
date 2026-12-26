# frozen_string_literal: true

class AbandonedCartJob < ApplicationJob
  queue_as :default

  def perform
    Carts::ReminderService.due.find_each do |cart|
      Carts::ReminderService.remind(cart)
    rescue StandardError => e
      # One cart must not keep the others from their reminder. It is tried again on the next run.
      ErrorReport.call(e, "Cart #{cart.id} got no reminder")
    end
  end
end
