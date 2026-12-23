# What someone told us about themselves when they joined. Every question is
# optional, and it lives apart from Member so it doesn't turn up on the pages
# staff use every day. Having a response, even an empty one, means the person
# has been asked and won't be asked again.
class DemographicResponse < ApplicationRecord
  Question = Data.define(:key, :label, :options, :multiple) do
    def initialize(key:, label:, options:, multiple: false)
      super
    end
  end

  # PLACEHOLDER: stand-ins until the library settles on its own questions. The
  # answers are stored by key, so questions can change without a migration.
  QUESTIONS = [
    Question.new(
      key: "age_range",
      label: "How old are you?",
      options: ["18 to 24", "25 to 34", "35 to 44", "45 to 54", "55 to 64", "65 or older"]
    ),
    Question.new(
      key: "race_ethnicity",
      label: "How do you describe your race or ethnicity? Pick all that fit.",
      options: [
        "American Indian or Alaska Native", "Asian", "Black or African American", "Hispanic or Latino",
        "Middle Eastern or North African", "Native Hawaiian or Pacific Islander", "White", "Something else"
      ],
      multiple: true
    ),
    Question.new(
      key: "household_income",
      label: "What is your household's yearly income?",
      options: ["Under $25,000", "$25,000 to $49,999", "$50,000 to $74,999", "$75,000 to $99,999", "$100,000 or more"]
    ),
    Question.new(
      key: "heard_from",
      label: "How did you hear about us?",
      options: ["A friend or neighbor", "Social media", "An event", "The news", "I walked by", "Something else"]
    )
  ]

  belongs_to :member
  acts_as_tenant :library

  validates :member_id, uniqueness: true

  # Keeps only real answers to real questions
  def answers=(answers)
    answers = answers.to_h.stringify_keys

    super(QUESTIONS.each_with_object({}) { |question, kept|
      chosen = Array(answers[question.key]) & question.options
      next if chosen.empty?

      kept[question.key] = question.multiple ? chosen : chosen.first
    })
  end
end
