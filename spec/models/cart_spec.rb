require 'rails_helper'

RSpec.describe Cart do
  let(:cart) { create(:cart) }
  let(:product) { create(:product, price: 50.00, stock_quantity: 10) }
  let(:small) { create(:product_variant, product: product, price: 40.00) }
  let(:large) { create(:product_variant, product: product, price: 60.00) }

  describe '#add_product' do
    it 'keeps one line per variant, priced at the variant' do
      cart.add_product(product, 1, variant: small)
      cart.add_product(product, 2, variant: large)
      cart.add_product(product, 1, variant: small)

      lines = cart.cart_items.order(:id).pluck(:product_variant_id, :quantity, :unit_price)
      expect(lines).to eq([[small.id, 2, 40.00], [large.id, 2, 60.00]])
      expect(cart.reload.total_amount).to eq(200.00)
    end

    it 'keeps one line for the product without a variant, priced at the product' do
      2.times { cart.add_product(product, 1) }

      expect(cart.cart_items.reload.sole).to have_attributes(product_variant_id: nil, quantity: 2, unit_price: 50.00)
    end

    it 'adds to the line a concurrent request created first' do
      existing = create(:cart_item, cart: cart, product: product, product_variant: large, quantity: 1)
      # Both requests passed the lookup and the uniqueness validation before either committed,
      # so only the database index sees the duplicate; the retry then finds the line.
      allow(cart).to receive(:item_for).and_return(nil, existing)
      allow_any_instance_of(ActiveRecord::Validations::UniquenessValidator).to receive(:validate_each)

      cart.add_product(product, 2, variant: large)

      expect(existing.reload.quantity).to eq(3)
    end
  end

  describe 'the (cart, product, variant) unique index' do
    # Skips validations on purpose, to reach the database index.
    def insert_line(variant)
      row = { cart_id: cart.id, product_id: product.id, product_variant_id: variant&.id, quantity: 1, unit_price: 1 }
      CartItem.insert_all!([row]) # rubocop:disable Rails/SkipsModelValidations
    end

    it 'allows two variants of one product' do
      insert_line(small)

      expect { insert_line(large) }.not_to raise_error
    end

    it 'rejects a second line for the same variant' do
      insert_line(small)

      expect { insert_line(small) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it 'treats a missing variant as one value (NULLS NOT DISTINCT)' do
      insert_line(nil)

      expect { insert_line(nil) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  it 'removes cart lines when their variant is deleted' do
    cart.add_product(product, 1, variant: small)
    cart.add_product(product, 1)

    small.destroy!

    expect(cart.cart_items.reload.pluck(:product_variant_id)).to eq([nil])
  end
end
