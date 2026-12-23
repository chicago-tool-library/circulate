FactoryBot.define do
  factory :enrollment do
    library { Library.first || create(:library) }
    user
    program { "tools" }

    trait :completed do
      orientation_completed_at { Time.current }
      completed_at { Time.current }
    end
  end
end
