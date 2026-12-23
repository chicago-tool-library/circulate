module ProgramsHelper
  # The link that moves someone along in a program, or nil when there's nothing
  # for them to do.
  def program_link(program, state, **options)
    case state
    when :not_started then link_to("Get Started", enrollment_program_path(program), **options)
    when :in_progress then link_to("Pick Up Where You Left Off", enrollment_program_path(program), **options)
    when :ended then link_to("Renew Membership", renewal_path, **options)
    end
  end

  def tools_status_text(state)
    case state
    when :enrolled then "member until #{current_member.active_membership.ended_at.to_fs(:long_date)}"
    when :pending then "bring your proof of address and photo ID to the library to start your membership"
    when :ended then "your membership has ended"
    else "not a member yet"
    end
  end
end
