require "test_helper"

class MyturnTest < ActiveSupport::TestCase
  # WebMock 3.26 can't build responses for http 6, so stub the client's request method and
  # hand back real HTTP::Response objects instead.
  BASE_URL = "https://example.myturn.com"

  setup do
    @client = Myturn::Client.new(base_url: BASE_URL, username: "user", password: "secret")
    @client.instance_variable_set(:@cookies, {"JSESSIONID" => "abc123"})
  end

  def response(body:, content_type:, status: 200)
    HTTP::Response.new(
      status:,
      version: "1.1",
      headers: {"Content-Type" => content_type},
      body:,
      request: HTTP::Request.new(verb: :post, uri: "#{BASE_URL}/library/orgInventory/report")
    )
  end

  test "inventory_csv downloads the export with every attribute, leaving out disabled items" do
    csv = "\"Item ID\",\"Name\"\n\"101\",\"Tent\"\n"
    requests = []
    fake = ->(path, **options) {
      requests << [path, options]
      response(body: csv, content_type: "text/csv")
    }

    result = @client.stub(:make_request, fake) { @client.inventory_csv }

    assert_equal csv, result
    assert_equal 1, requests.size
    path, options = requests.first
    assert_equal "/library/orgInventory/report", path
    assert_equal "application/x-www-form-urlencoded", options[:headers]["Content-Type"]

    params = URI.decode_www_form(options[:body])
    assert_equal Myturn::Client::INVENTORY_ATTRIBUTE_IDS.map(&:to_s),
      params.filter_map { |name, value| value if name == "selectedAttributes" }
    assert_includes params, ["format", "csv"]
    assert_includes params, ["exportStatuses", "on"]
    assert_includes params, ["statusExclude", "true"]
    assert_equal ["3275"], params.filter_map { |name, value| value if name == "statuses" }
  end

  test "inventory_csv strips MyTurn's byte order mark so the CSV parses" do
    csv = "\uFEFF\"Item ID\",\"Name\"\n\"B-101\",\"Tent\"\n".b
    fake = ->(path, **options) { response(body: csv, content_type: "text/csv") }

    result = @client.stub(:make_request, fake) { @client.inventory_csv }

    assert_equal Encoding::UTF_8, result.encoding
    assert_equal ["Item ID", "Name"], CSV.parse(result, headers: true).headers
  end

  test "inventory_csv raises when MyTurn doesn't return a CSV" do
    fake = ->(path, **options) { response(body: "<html>Log in</html>", content_type: "text/html") }

    error = assert_raises(Myturn::Client::Error) do
      @client.stub(:make_request, fake) { @client.inventory_csv }
    end
    assert_includes error.message, "text/html"
  end

  test "inventory_csv includes the redirect location when MyTurn redirects" do
    redirect = HTTP::Response.new(
      status: 307,
      version: "1.1",
      headers: {"Location" => "#{BASE_URL}/library/login/auth"},
      body: "",
      request: HTTP::Request.new(verb: :post, uri: "#{BASE_URL}/library/orgInventory/report")
    )
    @client.define_singleton_method(:authenticate!) {}

    error = assert_raises(Myturn::Client::Error) do
      @client.stub(:make_request, ->(path, **options) { redirect }) { @client.inventory_csv }
    end
    assert_includes error.message, "redirected to #{BASE_URL}/library/login/auth"
  end
end
