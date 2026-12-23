require "test_helper"

class ProgramStatusTest < ActiveSupport::TestCase
  def state(user)
    ProgramStatus.new(user, :tools).state
  end

  test "follows an enrollment until there's a membership" do
    user = create(:user)
    assert_equal :not_started, state(user)

    create(:enrollment, user:)
    assert_equal :in_progress, state(user)

    member = create(:member, user:)
    user.reload
    assert_equal :in_progress, state(user)

    membership = create(:pending_membership, member:)
    user.reload
    assert_equal :pending, state(user)

    membership.start!
    user.reload
    assert_equal :enrolled, state(user)
  end

  test "members from before enrollments go by their membership" do
    assert_equal :enrolled, state(create(:verified_member_with_membership).user)

    past_member = create(:complete_member)
    create(:membership, member: past_member, started_at: 2.years.ago, ended_at: 1.year.ago)
    assert_equal :ended, state(past_member.reload.user)
  end
end
