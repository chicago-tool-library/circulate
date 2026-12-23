class FeatureFlags
  def self.sms_reminders_enabled?
    ENV["FEATURE_SMS_REMINDERS"] == "on"
  end

  def self.reservable_items_enabled?
    ENV["FEATURE_RESERVABLE_ITEMS"] == "on"
  end

  def self.for_later_lists_enabled?
    ENV["FOR_LATER_LISTS"] == "on"
  end

  def self.stripe_payments_enabled?
    ENV["FEATURE_STRIPE_PAYMENTS"] == "on"
  end

  # People make an account with just an email and password, then enroll in the
  # tool library or in camping rentals from there. When this is off, /signup is
  # the original wizard that ends in a tool library membership.
  def self.account_first_signup_enabled?
    ENV["FEATURE_ACCOUNT_FIRST_SIGNUP"] == "on"
  end
end
