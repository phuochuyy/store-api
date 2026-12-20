require 'rails_helper'

# Bullet (config/environments/test.rb) only notices an N+1 query when a list holds more than
# one record, and most specs create one. This spec fills every table with a few related records
# and calls every list endpoint, so an N+1 query or an unused eager load fails here.
RSpec.describe 'List endpoints load their associations in a fixed number of queries', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:customer) { create(:user) }

  before do
    brands = create_list(:brand, 3)
    categories = create_list(:category, 3)
    products = brands.zip(categories).map do |brand, category|
      create(:product, brand: brand, category: category, stock_quantity: 50).tap do |product|
        product.image.attach(io: Rails.root.join('spec/fixtures/files/test.jpg').open, filename: 'test.jpg')
        create_list(:product_variant, 2, product: product)
      end
    end

    [customer, create(:user)].each do |user|
      products.each do |product|
        create(:product_review, user: user, product: product)
        ProductWishlist.create!(user: user, product: product)
      end
      user.product_comparisons.build(name: 'Phones').tap { |c| c.product_ids_array = products.map(&:id) }.save!
      2.times do
        UserAddress.create!(user: user, full_name: user.full_name, address_line1: '1 Main St', city: 'Austin',
                            postal_code: '73301', country: 'US', address_type: 'shipping')
      end
      2.times do |i|
        Notification.create!(user: user, notification_type: 'order_update', title: "Update #{i}", message: 'Shipped')
      end

      cart = create(:cart, user: user)
      products.each { |product| cart.add_product(product, 1) }

      2.times do
        order = create(:order, :delivered, user: user)
        items = products.map { |product| create(:order_item, order: order, product: product, quantity: 2) }
        create(:payment, order: order)
        ReturnRequest.create!(order: order, user: user, reason: 'Arrived with a cracked screen').tap do |request|
          items.each do |item|
            ReturnItem.create!(return_request: request, order_item: item, quantity: 1, reason: 'Cracked',
                               condition: 'unopened')
          end
        end
      end
    end

    products.each do |product|
      StockAlert.create!(product: product, alert_type: 'low_stock', threshold: 10, current_stock: 5,
                         status: 'active', triggered_at: Time.current)
    end
    create_list(:discount, 3)
    3.times do |i|
      Promotion.create!(name: "Free shipping #{i}", promotion_type: 'shipping_discount', conditions: {},
                        benefits: { free_shipping: true })
    end
    create_list(:payment_method, 3)
    create_list(:shipping_method, 3)
    create_list(:tax_rate, 3)
  end

  def get_as(user, path)
    get path, headers: auth_headers(user)
    # On a detection Bullet raises and the error page carries its report.
    detail = response.body[/(USE|AVOID) eager loading[^<]*|Need Counter Cache[^<]*/] || response.body.first(300)
    expect(response).to have_http_status(:ok), "#{path} answered #{response.status}: #{detail}"
  end

  {
    customer: %w[
      /api/v1/products /api/v1/products/search?q=a /api/v1/brands /api/v1/categories
      /api/v1/products/reviews /api/v1/products/wishlists /api/v1/products/comparisons
      /api/v1/carts /api/v1/orders /api/v1/returns /api/v1/notifications /api/v1/users/addresses
      /api/v1/discounts /api/v1/promotions /api/v1/payments/methods /api/v1/shipping/methods
    ],
    admin: %w[
      /api/v1/orders /api/v1/payments /api/v1/stock_alerts /api/v1/shipping/zones /api/v1/tax/rates
      /api/v1/statistics/dashboard /api/v1/statistics/inventory /api/v1/statistics/sales
    ]
  }.each do |role, paths|
    paths.each do |path|
      it "GET #{path} as #{role}" do
        get_as(public_send(role), path)
      end
    end
  end

  it 'GET the nested lists of a product, a cart and an order' do
    product = Product.first
    cart = customer.carts.first
    order = customer.orders.first

    get_as(customer, "/api/v1/products/#{product.id}/reviews")
    get_as(customer, "/api/v1/products/#{product.id}/variants")
    get_as(customer, "/api/v1/carts/#{cart.id}/items")
    get_as(customer, "/api/v1/orders/#{order.id}/items")
    get_as(customer, "/api/v1/promotions/applicable?order_id=#{order.id}")
  end
end
