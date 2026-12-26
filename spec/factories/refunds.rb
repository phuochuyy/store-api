FactoryBot.define do
  factory :refund do
    payment
    amount { 10.00 }
    status { 'succeeded' }
    sequence(:idempotency_key) { |n| "refund-#{n}" }
    processed_at { Time.current }
  end
end
