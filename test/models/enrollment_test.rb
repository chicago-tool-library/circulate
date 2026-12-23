require "test_helper"

class EnrollmentTest < ActiveSupport::TestCase
  setup do
    @user = create(:user)
    @enrollment = create(:enrollment, user: @user)
  end

  test "someone can only enroll in a program once" do
    refute Enrollment.new(user: @user, program: "tools").valid?
  end

  test "moves through the steps in order" do
    assert_equal :orientation, @enrollment.next_step
    refute @enrollment.reached?(:profile)

    @enrollment.update!(orientation_completed_at: Time.current)
    assert_equal :profile, @enrollment.next_step

    member = create(:member, user: @user)
    @user.association(:member).target = member
    assert_equal :demographics, @enrollment.next_step

    DemographicResponse.create!(member:)
    member.reload
    assert_equal :agreement, @enrollment.next_step

    member.acceptances.create!(terms: "1")
    assert_equal :payment, @enrollment.next_step
    assert @enrollment.reached?(:profile)
  end

  test "skips paying when the library doesn't take payments" do
    @enrollment.library.stub :allow_payments?, false do
      assert_equal [:orientation, :profile, :demographics, :agreement], @enrollment.steps
    end
  end

  test "only completes once" do
    calls = 0

    assert @enrollment.complete! { calls += 1 }
    refute Enrollment.find(@enrollment.id).complete! { calls += 1 }
    assert_equal 1, calls
  end

  test "stays open when completing fails" do
    assert_raises(RuntimeError) { @enrollment.complete! { raise "no membership" } }
    refute @enrollment.reload.completed?
  end
end
