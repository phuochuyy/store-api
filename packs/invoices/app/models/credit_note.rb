# frozen_string_literal: true

# Takes a refund off an invoice (Invoices::CreditNoteService). It is void when the refund failed after all.
class CreditNote < ApplicationRecord
  belongs_to :invoice
  belongs_to :refund

  scope :valid_ones, -> { where(voided_at: nil) }

  def number
    format('CN-%06d', id)
  end

  def void?
    voided_at.present?
  end
end
