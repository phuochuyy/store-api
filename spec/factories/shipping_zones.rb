FactoryBot.define do
  factory :shipping_zone do
    name { 'United States' }
    country_code { 'US' }
    base_cost { 4.00 }
    cost_per_kg { 1.00 }
  end
end
