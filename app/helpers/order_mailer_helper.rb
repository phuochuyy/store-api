module OrderMailerHelper
  def order_item_name(item)
    [item.product.name, item.product_variant&.name].compact.join(' - ')
  end

  # What was added to or taken from the price of the items.
  def order_amounts(order)
    {
      'Discount' => -(order.discount_amount || 0),
      'Shipping' => order.shipping_cost || 0,
      'Tax' => order.tax_amount || 0
    }.reject { |_, amount| amount.zero? }
  end
end
