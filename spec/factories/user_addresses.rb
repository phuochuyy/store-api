FactoryBot.define do
  factory :user_address do
    user
    full_name { 'Jane Doe' }
    phone { '5550100' }
    address_line1 { '1 Main Street' }
    city { 'San Francisco' }
    state { 'CA' }
    postal_code { '94105' }
    country { 'US' }
  end
end
