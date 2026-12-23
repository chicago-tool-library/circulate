module Signup
  class HomeController < BaseController
    before_action :is_membership_enabled?
    before_action :redirect_to_account_signup, if: -> { FeatureFlags.account_first_signup_enabled? }

    def index
      @hide_steps = true
    end

    private

    def redirect_to_account_signup
      redirect_to new_signup_account_url
    end
  end
end
