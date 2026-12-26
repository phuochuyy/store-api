# frozen_string_literal: true

module Products
  # Updates a product or a variant. Customers go on buying while an administrator edits, so its stock is changed by a
  # difference (stock_change), or replaced (stock_quantity) only if it still is what they saw (stock_quantity_was).
  class UpdateService
    class Refused < StandardError; end
    class StockChanged < StandardError; end

    STOCK_PARAMS = %i[stock_change stock_quantity stock_quantity_was].freeze

    class << self
      # @param record [Product, ProductVariant]
      # @param by [User] For the stock movement
      # @return [Hash] { success: true } or { success: false, status:, errors: }
      def call(record, params, by:)
        fields = params.to_h.symbolize_keys
        stock = fields.extract!(*STOCK_PARAMS)

        record.with_lock do
          before = record.stock_quantity
          record.update!(**fields, stock_quantity: new_quantity(before, stock))
          record.log_stock_edit!(before, by) if record.stock_quantity != before
        end
        { success: true }
      rescue ActiveRecord::RecordInvalid
        { success: false, status: :unprocessable_content, errors: record.errors.full_messages }
      rescue Refused => e
        { success: false, status: :unprocessable_content, errors: [e.message] }
      rescue StockChanged => e
        { success: false, status: :conflict, errors: [e.message] }
      end

      private

      def new_quantity(current, stock)
        change, wanted, seen = STOCK_PARAMS.map { |name| whole_number(name, stock) }
        raise Refused, 'Send stock_change or stock_quantity, not both' if change && wanted
        return current + change if change

        wanted ? replacement(current, wanted, seen) : current
      end

      def replacement(current, wanted, seen)
        return current if wanted == current
        raise Refused, 'Send stock_quantity_was too: the stock you saw. Or send stock_change' unless seen
        raise StockChanged, "The stock changed from #{seen} to #{current} meanwhile" if seen != current

        wanted
      end

      # @return [Integer, nil] nil when it was not sent
      def whole_number(name, stock)
        return unless stock.key?(name)

        Integer(stock[name].to_s, 10, exception: false) || raise(Refused, "#{name} must be a whole number")
      end
    end
  end
end
