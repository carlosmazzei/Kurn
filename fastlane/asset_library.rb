require "digest"
require "net/http"
require "uri"

# The app's App Store Connect asset library: how many images it holds, the
# leftover screenshots of earlier uploads, and the header and search artwork.
#
# `deliver` still uploads screenshots through the older API. Each upload becomes
# a library image, and removing it from a version removes only its placement, so
# every release leaves a whole set behind until the library is full.
class AssetLibrary
  SCREENSHOTS = "APP_SCREENSHOTS_AND_PREVIEWS".freeze
  CREATIVE = "CREATIVE_ASSETS".freeze
  # The names `fastlane screenshots` and render.js give their files. Anything
  # else in the library was put there by a person and is never deleted.
  PIPELINE_SCREENSHOT = /\A(?:iPhone|iPad|Apple Watch)\b.*-\d{2}[A-Za-z]+\.png\z/
  # What Apple lets an app delete; an image in review or approved is kept.
  DELETABLE_STATES = %w[AWAITING_UPLOAD UPLOAD_COMPLETE FAILED COMPLETE PREPARE_FOR_SUBMISSION].freeze
  PLACEABLE_STATES = %w[COMPLETE PREPARE_FOR_SUBMISSION READY_FOR_REVIEW WAITING_FOR_REVIEW IN_REVIEW ACCEPTED APPROVED].freeze
  HEADER = "PRODUCT_PAGE_HEADER_ASSET".freeze
  SEARCH = "APP_STORE_SEARCH_RESULTS_ASSET".freeze

  # The header and search artwork carry an English sentence, so the other store
  # languages get the universal one, which has no words and fits both places.
  def self.artwork(locale)
    return { HEADER => "header.png", SEARCH => "search.png" } if locale.start_with?("en")

    { HEADER => "universal.png", SEARCH => "universal.png" }
  end

  def self.put(operation, bytes)
    uri = URI(operation.fetch("url"))
    request = Net::HTTPGenericRequest.new(operation.fetch("method"), true, true, uri.request_uri)
    operation.fetch("requestHeaders", []).each { |header| request[header.fetch("name")] = header.fetch("value") }
    request.body = bytes
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(request) }
    raise "Upload of an artwork part failed with status #{response.code}" unless response.is_a?(Net::HTTPSuccess)
  end

  def initialize(client:, app_id:, transfer: self.class.method(:put), pause: ->(seconds) { sleep(seconds) })
    @client = client
    @app_id = app_id
    @transfer = transfer
    @pause = pause
  end

  def images
    pages = @client.get("v1/appAssetLibraries/#{library_id}/images", { include: "placements", limit: 200 }).all_pages
    pages.flat_map { |page| page.body.fetch("data", []) }
  end

  def report(items = images)
    lines = ["Asset library: #{items.count} images, #{items.count { |item| unplaced?(item) }} not used anywhere"]
    items.group_by { |item| item["attributes"].values_at("category", "state") }.sort_by { |key, _| key.map(&:to_s) }.each do |(category, state), group|
      lines << "  #{category} #{state}: #{group.count} (#{group.count { |item| unplaced?(item) }} not used)"
    end
    lines << "  #{items.count { |item| leftover?(item) }} are leftover screenshots of earlier uploads"
  end

  # Apple refuses to delete an image a placement uses, so a page that gained one
  # since the listing keeps it; that refusal is counted, not raised.
  def prune(items = images)
    leftovers = items.select { |item| leftover?(item) }
    refused = 0
    leftovers.each do |item|
      @client.delete("v1/appAssetLibraryImages/#{item.fetch('id')}")
    rescue StandardError
      refused += 1
    end
    "Deleted #{leftovers.count - refused} leftover screenshots, #{refused} refused by App Store Connect"
  end

  # `localizations` maps a store language to its version localization ID.
  def place(directory:, localizations:)
    uploaded = {}
    localizations.sort.flat_map do |locale, localization_id|
      current = placements(localization_id)
      self.class.artwork(locale).map do |type, file|
        image_id = uploaded[file] ||= image(File.join(directory, file))
        place_image(image_id, type, localization_id, current.select { |item| item.dig("attributes", "placementType") == type })
          .then { |outcome| "#{locale} #{type}: #{file} #{outcome}" }
      end
    end
  end

  private

  def library_id
    @library_id ||= @client.get("v1/apps/#{@app_id}/assetLibrary").body.fetch("data").fetch("id")
  end

  # An image whose placements were not listed counts as used.
  def unplaced?(item)
    item.dig("relationships", "placements", "data") == []
  end

  def leftover?(item)
    attributes = item.fetch("attributes")
    unplaced?(item) && attributes["category"] == SCREENSHOTS &&
      DELETABLE_STATES.include?(attributes["state"]) && PIPELINE_SCREENSHOT.match?(attributes["fileName"].to_s)
  end

  def placements(localization_id)
    pages = @client.get("v1/appStoreVersionLocalizations/#{localization_id}/placements", { include: "image", limit: 200 }).all_pages
    pages.flat_map { |page| page.body.fetch("data", []) }
  end

  def place_image(image_id, type, localization_id, current)
    return "unchanged" if current.count == 1 && current.first.dig("relationships", "image", "data", "id") == image_id

    current.each { |item| @client.delete("v1/appAssetLibraryPlacements/#{item.fetch('id')}") }
    @client.post(
      "v1/appAssetLibraryPlacements",
      {
        data: {
          type: "appAssetLibraryPlacements",
          attributes: { placementType: type },
          relationships: {
            image: { data: { type: "appAssetLibraryImages", id: image_id } },
            appStoreVersionLocalization: { data: { type: "appStoreVersionLocalizations", id: localization_id } }
          }
        }
      },
      tries: 1
    )
    current.empty? ? "placed" : "replaced"
  end

  # The name carries the file's digest, so the same artwork is uploaded once and
  # an edited one is a new image.
  def image(path)
    bytes = File.binread(path)
    name = "kurn-#{File.basename(path, '.png')}-#{Digest::SHA256.hexdigest(bytes)[0, 12]}"
    known = @client.get(
      "v1/appAssetLibraries/#{library_id}/images",
      { filter: { referenceName: name, category: CREATIVE }, limit: 200 }
    ).body.fetch("data")
    usable = known.find { |item| PLACEABLE_STATES.include?(item.dig("attributes", "state")) }
    usable ? usable.fetch("id") : upload(name, bytes)
  end

  def upload(name, bytes)
    created = @client.post(
      "v1/appAssetLibraryImages",
      {
        data: {
          type: "appAssetLibraryImages",
          attributes: { fileName: "#{name}.png", fileSize: bytes.bytesize, category: CREATIVE, referenceName: name },
          relationships: { assetLibrary: { data: { type: "appAssetLibraries", id: library_id } } }
        }
      },
      tries: 1
    ).body.fetch("data")
    id = created.fetch("id")
    created.fetch("attributes").fetch("uploadOperations").each do |operation|
      @transfer.call(operation, bytes.byteslice(operation.fetch("offset"), operation.fetch("length")))
    end
    @client.patch(
      "v1/appAssetLibraryImages/#{id}",
      { data: { type: "appAssetLibraryImages", id: id, attributes: { uploaded: true } } }
    )
    wait_until_processed(id, name)
  end

  def wait_until_processed(id, name)
    60.times do
      attributes = @client.get("v1/appAssetLibraryImages/#{id}").body.fetch("data").fetch("attributes")
      return id if PLACEABLE_STATES.include?(attributes["state"])
      raise "App Store Connect refused #{name}: #{attributes['stateDetails']}" if attributes["state"] == "FAILED"

      @pause.call(5)
    end
    raise "App Store Connect did not finish processing #{name}"
  end
end
