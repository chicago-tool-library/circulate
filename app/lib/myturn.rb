module Myturn
  BASE_URL = ENV.fetch("MYTURN_BASE_URL", "https://chicagotoollibrary.myturn.com")

  def self.configured?
    ENV["MYTURN_USERNAME"].present? && ENV["MYTURN_PASSWORD"].present?
  end

  class Client
    class Error < StandardError; end

    class AuthenticationError < Error; end

    # MyTurn's ID for the "Disabled" status, which the export excludes by default
    DISABLED_STATUS_ID = 3275

    # Every attribute MyTurn offers, in the order its export form sends them. The IDs come from
    # the export form in MyTurn's admin; the matching column names are listed in
    # lib/tasks/myturn_import.rake.
    INVENTORY_ATTRIBUTE_IDS = [
      1, 15, 68, 67, 11, 40, 8, 69, 14, 58, 13, 31, 4, 71, 65, 12, 29, 28, 2, 38, 52, 53, 54, 64,
      47, 55, 56, 46, 25, 70, 6, 7, 16, 60, 21, 35, 36, 37, 30, 33, 34, 22, 23, 59, 10, 26, 24,
      32, 3, 27, 39
    ].freeze

    # The form posted by MyTurn's export page, as [name, value] pairs because some names repeat.
    # Fields starting with "_" are checkbox markers expected by MyTurn's form handling.
    INVENTORY_REPORT_FORM = [
      ["resolveValues", "true"],
      *%w[ItemType DateCreated DateLastEdited DateLastUpdated Statuses HomeLocation CurrentLocation].flat_map { |field|
        [["export#{field}", "on"], ["_export#{field}", "true"]]
      },
      *INVENTORY_ATTRIBUTE_IDS.flat_map { |id| [["selectedAttributes", id.to_s], ["_selectedAttributes", ""]] },
      ["itemType.id", ""],
      ["itemTypeName", ""],
      # Leave out disabled items, which Circulate doesn't import
      ["statusExclude", "true"],
      ["statuses", DISABLED_STATUS_ID.to_s],
      ["homeLocation", ""],
      ["currentLocation", ""],
      *%w[dateCreatedAfter dateCreatedBefore datePurchasedAfter datePurchasedBefore].flat_map { |field|
        [["#{field}_date", ""], [field, "struct"], ["#{field}_tz", "America/Chicago"], ["#{field}_time", "00:00"]]
      },
      ["filterField", ""],
      ["filterOperator", "contains"],
      ["filterValue", ""],
      ["format", "csv"],
      ["extension", "csv"]
    ].freeze

    def initialize(base_url: BASE_URL, username: ENV["MYTURN_USERNAME"], password: ENV["MYTURN_PASSWORD"])
      @base_url = base_url
      @username = username
      @password = password
      @cookies = {}
    end

    def reservations(from_date:, to_date:, status: "approved")
      response = authenticated_post(
        "/library/orgInventory/reservationReportData",
        form: {
          "status" => status,
          "from_date" => from_date.strftime("%-m/%-d/%Y"),
          "to_date" => to_date.strftime("%-m/%-d/%Y")
        }
      )

      JSON.parse(response.body.to_s).fetch("data", [])
    end

    # Download the full inventory export as CSV, the same file produced by the
    # "Export" button in MyTurn's admin. Disabled items are left out, as they are by default
    # on MyTurn's export page.
    def inventory_csv
      response = authenticated_post(
        "/library/orgInventory/report",
        body: URI.encode_www_form(INVENTORY_REPORT_FORM),
        headers: {"Accept" => "text/csv", "Content-Type" => "application/x-www-form-urlencoded"}
      )

      unless response.status.success? && response.content_type.mime_type == "text/csv"
        details = ["status #{response.status}"]
        details << "redirected to #{response.headers["Location"]}" if response.headers["Location"]
        details << "content type #{response.content_type.mime_type}" if response.content_type.mime_type
        raise Error, "MyTurn inventory export failed (#{details.join(", ")})"
      end

      # MyTurn's export is UTF-8 with a byte order mark, which CSV.parse rejects
      response.body.to_s.dup.force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF")
    end

    private

    def authenticate!
      response = HTTP.post(
        "#{@base_url}/library/j_spring_security_check",
        form: {
          j_username: @username,
          j_password: @password,
          _spring_security_remember_me: "on"
        }
      )

      unless response.status.redirect?
        raise AuthenticationError, "MyTurn login failed (status #{response.status})"
      end

      # Spring Security redirects after a failed login too, just to a different page.
      if response.headers["Location"].to_s.match?(/authfail|login_error/i)
        raise AuthenticationError, "MyTurn login failed (redirected to #{response.headers["Location"]}); check MYTURN_USERNAME and MYTURN_PASSWORD"
      end

      @cookies = extract_cookies(response)

      if @cookies.empty?
        raise AuthenticationError, "MyTurn login returned no session cookies"
      end
    end

    def authenticated_post(path, **options)
      authenticate! if @cookies.empty?

      response = make_request(path, **options)

      if response.status.redirect? || response.status == 401 || response.status == 403
        authenticate!
        response = make_request(path, **options)
      end

      response
    end

    def make_request(path, headers: {}, **options)
      HTTP.cookies(@cookies)
        .headers({
          "Accept" => "application/json",
          "X-Requested-With" => "XMLHttpRequest"
        }.merge(headers))
        .post("#{@base_url}#{path}", **options)
    end

    def extract_cookies(response)
      cookies = {}
      Array(response.headers.get("Set-Cookie")).each do |cookie_str|
        name, value = cookie_str.split(";").first.split("=", 2)
        cookies[name.strip] = value.strip
      end
      cookies
    end
  end

  # Downloads item images from MyTurn into Active Storage blobs. Each URL is downloaded once, so
  # items (and their item pool) that share a photo share a single blob.
  class ImageDownloader
    class Error < StandardError; end

    MAX_SIZE = 20.megabytes

    def self.fetch(url)
      response = HTTP.timeout(30).follow(max_hops: 3).get(url)
      raise Error, "status #{response.status}" unless response.status.success?

      content_type = response.content_type.mime_type.to_s
      raise Error, "not an image (#{content_type.presence || "no content type"})" unless content_type.start_with?("image/")

      body = response.body.to_s
      raise Error, "larger than #{MAX_SIZE / 1.megabyte}MB" if body.bytesize > MAX_SIZE

      [body, content_type]
    end

    def initialize
      @blobs = {}
    end

    def download_count
      @blobs.size
    end

    def blob_for(url)
      @blobs[url] ||= begin
        uri = URI.parse(url)
        raise Error, "not an https URL" unless uri.is_a?(URI::HTTPS)

        body, content_type = self.class.fetch(url)
        ActiveStorage::Blob.create_and_upload!(
          io: StringIO.new(body),
          filename: File.basename(URI.decode_www_form_component(uri.path)),
          content_type:
        )
      end
    rescue URI::InvalidURIError, HTTP::Error => e
      raise Error, e.message
    end
  end
end
