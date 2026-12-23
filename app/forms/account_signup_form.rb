# Creates the User for someone signing up for an account. They don't get a
# Member record until they fill in a profile while enrolling in a program.
class AccountSignupForm
  include ActiveModel::Model

  attr_reader :user

  delegate :email, :password, :password_confirmation, to: :user

  validate :email_not_used_by_another_member
  validate :user_is_valid

  def initialize(attributes = {})
    @user = User.new(attributes)
  end

  def save
    valid? && user.save
  end

  private

  # A few older members have no login of their own, so there's a member record
  # but no user with this email.
  def email_not_used_by_another_member
    return if user.email.blank? || User.find_by_case_insensitive_email(user.email)

    if Member.where.not(status: :deactivated).exists?(email: user.email.downcase)
      errors.add(:email, "already belongs to a member. Please contact the library so we can set up your login.")
    end
  end

  def user_is_valid
    errors.merge!(user.errors) if user.invalid?
  end
end
