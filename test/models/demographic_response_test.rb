require "test_helper"

class DemographicResponseTest < ActiveSupport::TestCase
  test "keeps only answers that were offered" do
    response = DemographicResponse.new(member: create(:member), answers: {
      "age_range" => "35 to 44", "household_income" => "plenty", "shoe_size" => "9", "race_ethnicity" => ["White", "Asian", "Martian"]
    })

    assert response.save
    assert_equal({"age_range" => "35 to 44", "race_ethnicity" => ["White", "Asian"]}, response.answers)
  end

  test "someone is only asked once" do
    member = create(:member)
    DemographicResponse.create!(member:)

    refute DemographicResponse.new(member:).valid?
  end
end
