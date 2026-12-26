module OrderMailerHelper
  def order_item_name(item)
    [item.product.name, item.product_variant&.name].compact.join(' - ')
  end

  # @param order [Hash] The order of a DomainEvent
  def money(order, amount)
    number_to_currency(amount, format: "%n #{order[:currency]}")
  end

  # What was added to or taken from the price of the items.
  def order_amounts(order)
    {
      'Discount' => -order[:discount_amount].to_d,
      'Shipping' => order[:shipping_cost].to_d,
      'Tax' => order[:tax_amount].to_d
    }.reject { |_, amount| amount.zero? }
  end
end
