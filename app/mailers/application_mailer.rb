class ApplicationMailer < ActionMailer::Base
  default from: "Chicago Tool Library <team@chicagotoollibrary.org>"
  layout "mailer"

  # Mail is usually sent from a background job, where the time zone ApplicationController sets for
  # requests doesn't apply, so times would otherwise be shown in UTC
  around_action :use_library_time_zone

  private

  def use_library_time_zone(&block)
    Time.use_zone("America/Chicago", &block)
  end
end
