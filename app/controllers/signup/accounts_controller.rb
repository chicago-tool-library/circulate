module Signup
  # Signs someone up for an account with nothing but an email and password.
  # Joining the tool library or renting camping gear happens afterwards, from
  # their account.
  class AccountsController < ApplicationController
    before_action :require_account_first_signup
    before_action :redirect_signed_in_user

    # Skip CSRF for the same reason Signup::MembersController does: it stopped
    # real people from signing up. Rate limiting is what keeps bots out.
    skip_before_action :verify_authenticity_token, only: :create
    rate_limit to: 20, within: 5.minutes, only: :create, with: :too_many_signups

    def new
      @form = AccountSignupForm.new
    end

    def create
      @form = AccountSignupForm.new(form_params)

      if @form.save
        sign_in @form.user
        redirect_to account_home_url, success: "Your account is ready!", status: :see_other
      else
        render :new, status: :unprocessable_content
      end
    end

    private

    def form_params
      params.require(:account_signup_form).permit(:email, :password, :password_confirmation)
    end

    def require_account_first_signup
      render_not_found unless FeatureFlags.account_first_signup_enabled? && current_library.allow_members?
    end

    def redirect_signed_in_user
      redirect_to account_home_url if user_signed_in?
    end

    def too_many_signups
      redirect_to new_signup_account_url, error: "Too many people are signing up right now. Please wait a few minutes and try again.", status: :see_other
    end
  end
end
