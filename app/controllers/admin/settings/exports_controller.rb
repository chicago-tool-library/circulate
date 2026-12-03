class Admin::Settings::ExportsController < Admin::BaseController
  include ActionController::Live

  before_action :require_admin

  # ActionController::Live runs the before_actions on a separate thread. There,
  # Devise's `throw :warden` for a signed-out visitor never reaches Warden and
  # turns into a 500. Check sign-in on the request thread first so they get the
  # usual redirect to sign in.
  def process(name)
    authenticate_user!
    super
  end

  def index
  end

  def items
    now = Time.current.rfc3339
    filename = "all-items-#{now}.csv"
    exporter = ItemExporter.new(Item.all)
    export(filename, exporter)
  end

  def members
    now = Time.current.rfc3339
    filename = "all-members-and-memberships-#{now}.csv"
    exporter = MemberExporter.new
    export(filename, exporter)
  end

  private

  def export(filename, exporter)
    send_file_headers!(
      type: "text/csv",
      disposition: "attachment",
      filename: filename
    )
    response.headers["Last-Modified"] = Time.current.httpdate
    exporter.export(response.stream)
  ensure
    response.stream.close
  end
end
