# Where someone stands with a program, for showing them what to do next.
class ProgramStatus
  attr_reader :program

  def initialize(user, program)
    @user = user
    @program = program.to_s
  end

  # Members who joined before enrollments existed only have memberships, so
  # those are what counts for tools.
  def state
    membership_state || enrollment_state
  end

  def joined?
    [:enrolled, :pending, :ended].include?(state)
  end

  private

  def membership_state
    return unless @program == "tools" && @user.member

    case @user.member.membership_status
    when "active" then :enrolled
    when "pending" then :pending
    when "ended" then :ended
    end
  end

  def enrollment_state
    enrollment = @user.enrollment_in(@program)

    if enrollment.nil?
      :not_started
    elsif enrollment.completed?
      :enrolled
    else
      :in_progress
    end
  end
end
