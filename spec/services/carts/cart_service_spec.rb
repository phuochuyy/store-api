require 'rails_helper'

RSpec.describe Carts::CartService do
  describe '.merge_carts' do
    let(:product) { create(:product, price: 50.00, stock_quantity: 10) }
    let(:small) { create(:product_variant, product: product, price: 40.00, stock_quantity: 3) }
    let(:large) { create(:product_variant, product: product, price: 60.00, stock_quantity: 10) }
    let(:guest_cart) { create(:cart, :guest) }
    let(:user_cart) { create(:cart) }

    it 'merges guest lines into the user cart variant by variant' do
      user_cart.add_product(product, 2, variant: small)
      guest_cart.add_product(product, 2, variant: small)
      guest_cart.add_product(product, 1, variant: large)

      result = described_class.merge_carts(guest_cart, user_cart)

      expect(result[:success]).to be(true)
      lines = user_cart.cart_items.order(:id).pluck(:product_variant_id, :quantity, :unit_price)
      # Two plus two small shirts are capped at the variant's stock of three.
      expect(lines).to eq([[small.id, 3, 40.00], [large.id, 1, 60.00]])
      expect(user_cart.reload.total_amount).to eq(180.00)
      expect(guest_cart.reload).to be_abandoned
    end
  end
end
