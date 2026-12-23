module Account
  class HomeController < BaseController
    skip_before_action :require_member, if: -> { FeatureFlags.account_first_signup_enabled? }

    def index
      return render(:get_started) if current_user.needs_tool_enrollment? && !joined_anything?

      @library_updates = LibraryUpdate.published.newest_first
      @loans = current_member.loans.checked_out
      @ready_holds_count = current_member.holds.active.started.count
      @waiting_holds_count = current_member.holds.active.waiting.count
      @recent_approvals = current_member.borrow_policy_approvals.approved.where(updated_at: 2.weeks.ago..)
    end

    private

    def joined_anything?
      Enrollment.programs.keys.any? { |program| ProgramStatus.new(current_user, program).joined? }
    end
  end
end
