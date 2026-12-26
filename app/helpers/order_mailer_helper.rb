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

  # Lines of the address the order was placed with. An order taken by hand has none.
  def order_address(order)
    address = order.shipping_address_snapshot || {}
    [
      address['full_name'], address['address_line1'], address['address_line2'],
      address.values_at('city', 'state', 'postal_code').compact_blank.join(', '), address['country']
    ].compact_blank
  end
end
