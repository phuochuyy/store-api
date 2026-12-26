# frozen_string_literal: true

# Issued once, when the order is paid (Invoices::InvoiceService). content is a copy of everything the document
# shows, so later changes to the order, its products or the shop do not alter it.
class Invoice < ApplicationRecord
  belongs_to :order
  belongs_to :payment
  has_many :credit_notes, dependent: :restrict_with_error

  def readonly?
    persisted?
  end

  # Always rising, but with gaps: PostgreSQL does not take back the id of a rolled-back insert.
  def number
    format('INV-%06d', id)
  end
end
