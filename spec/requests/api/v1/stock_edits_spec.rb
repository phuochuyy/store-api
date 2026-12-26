require 'rails_helper'

# KI-061: customers go on buying while an administrator edits the stock.
RSpec.describe 'Editing the stock', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:product) { create(:product, stock_quantity: 10) }

  def edit(fields)
    patch "/api/v1/products/#{product.id}", params: { product: fields }.to_json, headers: auth_headers(admin)
    response.parsed_body
  end

  shared_examples 'stock that is edited' do
    before { record.reduce_stock(3) } # after the administrator saw 10

    def stock = record.reload.stock_quantity

    it 'adds and removes units, whatever was sold meanwhile' do
      edit(stock_change: 5)
      expect(response).to have_http_status(:ok)
      expect(stock).to eq(12)

      edit(stock_change: -2)
      expect(stock).to eq(10)
    end

    it 'replaces a quantity only while it is the one they saw' do
      expect(edit(stock_quantity: 15, stock_quantity_was: 10, price: 1).to_s)
        .to include('The stock changed from 10 to 7 meanwhile')
      expect(response).to have_http_status(:conflict)
      expect(stock).to eq(7)
      expect(record.price).not_to eq(1)

      edit(stock_quantity: 12, stock_quantity_was: 7)
      expect(response).to have_http_status(:ok)
      expect(stock).to eq(12)
    end

    it 'refuses what it cannot know the meaning of' do
      [{ stock_quantity: 15 }, { stock_change: 1, stock_quantity: 8 }, { stock_change: 'five' }, { stock_change: 1.5 },
       { stock_quantity: nil }, { stock_quantity: 8, stock_quantity_was: 'x' }, { stock_change: -8 }].each do |fields|
        edit(fields)
        expect(response).to have_http_status(:unprocessable_content), fields.to_s
      end
      expect(stock).to eq(7)
    end

    it 'leaves the stock alone when it is sent back unchanged, or not at all' do
      edit(name: 'Another name', stock_quantity: 7)
      expect(response).to have_http_status(:ok)
      edit(price: 42)
      expect(response).to have_http_status(:ok)

      expect(record.reload).to have_attributes(name: 'Another name', price: 42, stock_quantity: 7)
    end
  end

  describe 'of a product' do
    let(:record) { product }

    it_behaves_like 'stock that is edited'

    it 'is a stock movement, with who did it' do
      edit(stock_change: 5)
      edit(price: 42)

      expect(product.stock_movements.sole).to have_attributes(movement_type: 'adjusted', quantity: 5, user: admin,
                                                              previous_quantity: 10, new_quantity: 15)
    end
  end

  describe 'of a variant' do
    let(:record) { create(:product_variant, product: product, stock_quantity: 10) }

    def edit(fields)
      patch "/api/v1/products/#{product.id}/variants/#{record.id}", params: { variant: fields }.to_json,
                                                                    headers: auth_headers(admin)
      response.parsed_body
    end

    it_behaves_like 'stock that is edited'
  end

  it 'counts every sale and every delivery that happen at once', :concurrency do
    barrier = Concurrent::CyclicBarrier.new(4)
    Array.new(4) do |number|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          record = Product.find(product.id)
          barrier.wait
          number.even? ? record.reduce_stock(1) : Products::UpdateService.call(record, { stock_change: 5 }, by: nil)
        end
      end
    end.each(&:join)

    expect(product.reload.stock_quantity).to eq(10 - 2 + 10)
    expect(product.stock_movements.sum(:quantity)).to eq(8)
  end
end
