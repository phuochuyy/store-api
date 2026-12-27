FactoryBot.define do
  factory :two_factor do
    user
    enabled_at { Time.current }

    trait :pending do
      enabled_at { nil }
    end
  end
end
