require 'rails_helper'

# KI-051 and KI-052: deleting something from the catalog never takes other records with it.
RSpec.describe 'Deleting from the catalog', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:product) { create(:product, price: 50, stock_quantity: 5) }

  def delete_as_admin(path)
    delete "/api/v1#{path}", headers: auth_headers(admin)
  end

  def place_order(variant: nil)
    Orders::OrderCreationService.create_order(
      { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000' },
      [{ product_id: product.id, product_variant_id: variant&.id, quantity: 2 }]
    ).fetch(:order)
  end

  { 'brand' => :brand, 'category' => :category }.each do |name, association|
    it "keeps a #{name} that has products, and the orders of those products" do
      order = place_order
      delete_as_admin("/#{name.pluralize}/#{product.public_send(association).id}")

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['errors']).to eq(['Cannot delete record because dependent products exist'])
      expect(Product.exists?(product.id)).to be(true)
      expect(Order.find(order.id)).to have_attributes(total_amount: 100, total_items: 2)
    end
  end

  it 'keeps a category that has its own tax rate' do
    category = create(:category)
    create(:tax_rate, category: category)
    delete_as_admin("/categories/#{category.id}")

    expect(response).to have_http_status(:unprocessable_content)
    expect(Category.exists?(category.id)).to be(true)
  end

  it 'keeps a variant that was ordered, so that cancelling the order restocks it' do
    variant = create(:product_variant, product: product, price: 60, stock_quantity: 5)
    order = place_order(variant: variant)
    delete_as_admin("/products/#{product.id}/variants/#{variant.id}")

    expect(response).to have_http_status(:unprocessable_content)
    Orders::OrderCancellationService.cancel_order(Order.find(order.id), admin)
    expect(variant.reload.stock_quantity).to eq(5)
    expect(product.reload.stock_quantity).to eq(5)
  end
end
