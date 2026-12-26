# The shop that the load test visits: a catalog and a history large enough for a missing index to show.
# bin/load-test runs this file in a database of its own.
abort 'Only for bin/load-test' unless ActiveRecord::Base.connection.current_database.start_with?('store_api_load')

PASSWORD = 'password'.freeze

def sql(text) = ActiveRecord::Base.connection.execute(text)

load Rails.root.join('db/schema.rb')

brands = %w[Apple Samsung Xiaomi Google Sony Nokia Motorola Honor Oppo Vivo Asus Nothing].map do |name|
  Brand.create!(name: name, description: "Phones made by #{name}").name
end
%w[Phones Tablets Audio Wearables Accessories].each do |name|
  parent = Category.create!(name: name, description: "All the #{name}")
  %w[Budget Classic Premium].each do |level|
    Category.create!(name: "#{level} #{name}", description: "The #{level} #{name}", parent: parent)
  end
end

ShippingMethod.create!(name: 'Standard', base_cost: 5, handling_fee: 1, estimated_days: 3)
ShippingZone.create!(name: 'United States', country_code: 'US', base_cost: 4, cost_per_kg: 1)
TaxRate.create!(name: 'Sales tax', country_code: 'US', tax_rate: 10)
PaymentMethod.create!(name: 'Cash on delivery', gateway_type: 'cash_on_delivery')

# The rest is written in SQL, which takes seconds instead of minutes. The numbers only look random, so that
# every run finds the same shop. Enough stock that nothing sells out.
sql <<~SQL.squish
  INSERT INTO products (name, slug, description, price, stock_quantity, brand_id, category_id, created_at, updated_at)
  SELECT b.name || ' ' || (ARRAY['Pro', 'Max', 'Lite', 'Ultra', 'Mini'])[1 + n % 5] || ' ' || n,
         'product-' || n, b.name || ' phone number ' || n || '. ' || repeat('A longer text about it. ', 12), 20 + n * 37 % 1500, 9999,
         b.id, 1 + n * 7 % 20, now() - n * interval '1 hour', now()
  FROM generate_series(1, 10000) n
  JOIN brands b ON b.id = 1 + n % #{brands.size}
SQL
sql <<~SQL.squish
  INSERT INTO product_variants (product_id, name, sku, price, stock_quantity, position, created_at, updated_at)
  SELECT p.id, (ARRAY['128 GB', '256 GB', '512 GB'])[v], 'SKU-' || p.id || '-' || v, p.price + v * 50, 9999, v,
         now(), now()
  FROM products p, generate_series(1, 3) v WHERE p.id % 3 = 0
SQL
sql <<~SQL.squish
  INSERT INTO users (name, first_name, last_name, email, password_digest, role, email_verified_at, created_at,
                     updated_at)
  SELECT 'Customer ' || n, 'Customer', n::text, 'customer' || n || '@example.com',
         '#{BCrypt::Password.create(PASSWORD)}', 'customer', now(), now(), now()
  FROM generate_series(1, 20000) n
SQL
sql <<~SQL.squish
  INSERT INTO user_addresses (user_id, full_name, phone, address_line1, city, state, postal_code, country, is_default,
                              created_at, updated_at)
  SELECT id, name, '5550100', '1 Main Street', 'San Francisco', 'CA', '94105', 'US', true, now(), now() FROM users
SQL
sql <<~SQL.squish
  INSERT INTO product_reviews (product_id, user_id, rating, title, content, status, created_at, updated_at)
  SELECT 1 + n * 13 % 10000, 1 + n % 20000, 1 + n % 5, 'A review', repeat('Works well. ', 10), 'approved',
         now() - n * interval '5 minutes', now()
  FROM generate_series(1, 50000) n ON CONFLICT DO NOTHING
SQL
sql <<~SQL.squish
  INSERT INTO orders (user_id, customer_name, customer_email, customer_phone, total_amount, status, payment_status,
                      created_at, updated_at)
  SELECT u.id, u.name, u.email, '5550100', 100 + n % 900, 'delivered', 'paid', now() - n * interval '5 minutes', now()
  FROM generate_series(1, 100000) n JOIN users u ON u.id = 1 + n % 20000
SQL
sql <<~SQL.squish
  INSERT INTO order_items (order_id, product_id, quantity, unit_price, created_at, updated_at)
  SELECT o.id, 1 + (o.id * 31 + i) % 10000, i, 50, o.created_at, now() FROM orders o, generate_series(1, 2) i
SQL
sql 'VACUUM ANALYZE'
