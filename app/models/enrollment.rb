# One person joining one program, from the first click to the last step. It
# keeps their place so they can leave and come back, and it's the lasting
# record that they joined. For tools, what they can borrow and until when is
# still decided by their Membership, which gets created by the last step.
#
# Most steps leave behind a record of their own (a Member, an
# AgreementAcceptance), so a step counts as done when that record exists. That
# way nobody repeats a step when they join a second program.
class Enrollment < ApplicationRecord
  STEPS = {
    "tools" => [:orientation, :profile, :demographics, :agreement, :payment],
    "camping" => [:profile, :demographics, :agreement, :card]
  }

  belongs_to :user
  acts_as_tenant :library

  enum :program, {tools: "tools", camping: "camping"}, validate: true

  validates :program, uniqueness: {scope: :user_id}

  delegate :member, to: :user

  def steps
    STEPS.fetch(program).select { |step|
      case step
      when :payment then library.allow_payments?
      when :card then FeatureFlags.stripe_payments_enabled?
      else true
      end
    }
  end

  def step_done?(step)
    case step
    when :orientation then orientation_completed_at.present?
    when :profile then member.present?
    when :demographics then member&.demographic_response.present?
    when :agreement then member.present? && member.acceptances.exists?
    when :card then completed?
    when :payment then completed? || (member.present? && member.memberships.exists?)
    end
  end

  # nil once there's nothing left to do
  def next_step
    steps.find { |step| !step_done?(step) }
  end

  def reached?(step)
    steps.include?(step) && steps.take(steps.index(step)).all? { |earlier| step_done?(earlier) }
  end

  def completed?
    completed_at.present?
  end

  # Runs the block and marks the enrollment as completed, exactly once, even if
  # the same payment callback arrives twice. Returns whether this call did it.
  def complete!
    with_lock do
      next false if completed?

      yield if block_given?
      update!(completed_at: Time.current)
    end
  end
end
