require "digest"
require "net/http"
require "uri"

# The app's App Store Connect asset library: the screenshots and the header and
# search artwork of the version being prepared, and the leftovers of earlier ones.
#
# An image is uploaded once and *placed* in each store language that shows it, so
# languages sharing a file, and the next release with the same file, reuse it.
# Removing an image from a version removes only its placement: the file stays in
# the library, which has a limit, until `prune` deletes it.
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
  SCREENSHOT = "APP_SCREENSHOT".freeze
  # The App Store device each capture is shown for.
  DEVICES = {
    "iPhone" => %w[IPHONE_APP_STORE IPHONE_DYNAMIC_ISLAND_LARGE_DISPLAY],
    "iPad" => %w[IPAD_APP_STORE IPAD_13_DISPLAY],
    "Apple Watch" => %w[WATCH_APP_STORE WATCH_SERIES_10]
  }.freeze

  # The header and search artwork carry an English sentence, so the other store
  # languages get the universal one, which has no words and fits both places.
  def self.artwork(locale)
    return { HEADER => "header.png", SEARCH => "search.png" } if locale.start_with?("en")

    { HEADER => "universal.png", SEARCH => "universal.png" }
  end

  # The name an image is known by carries the file's digest, so the same file is
  # recognized in any language and any release, and an edited one is a new image.
  def self.reference(path)
    "kurn-#{Digest::SHA256.file(path).hexdigest[0, 16]}"
  end

  def self.size(path)
    File.binread(path, 8, 16).unpack("N2")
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

  # Apple refuses to delete an image a placement uses, so one placed since the
  # listing is kept; that refusal is counted, not raised. `keep` names files the
  # current upload is about to use.
  def prune(items = images, keep: [])
    wanted = keep.map { |path| self.class.reference(path) }
    leftovers = items.select { |item| leftover?(item) && !wanted.include?(item.dig("attributes", "referenceName")) }
    refused = 0
    leftovers.each do |item|
      @client.delete("v1/appAssetLibraryImages/#{item.fetch('id')}")
    rescue StandardError
      refused += 1
    end
    "Deleted #{leftovers.count - refused} leftover screenshots, #{refused} refused by App Store Connect"
  end

  # `localizations` maps a store language to its version localization ID. Every
  # file is uploaded and accepted before the first placement changes.
  def place_artwork(directory:, localizations:)
    plan = localizations.sort.flat_map do |locale, localization_id|
      self.class.artwork(locale).flat_map do |type, file|
        path = File.join(directory, file)
        artwork_groups(type, path).map { |group| [locale, localization_id, type, group, [path]] }
      end
    end
    apply(plan, CREATIVE)
  end

  # `directory` holds one folder per store language, as `deliver` reads them.
  def place_screenshots(directory:, localizations:)
    plan = Dir.children(directory).sort.select { |name| File.directory?(File.join(directory, name)) }.flat_map do |locale|
      localization_id = localizations.fetch(locale) { raise "The version has no #{locale} localization" }
      files = Dir[File.join(directory, locale, "*.png")].sort
      files.group_by { |path| device(path) }.map do |device, paths|
        [locale, localization_id, SCREENSHOT, screenshot_group(device, paths), paths]
      end
    end
    raise "No screenshots in #{directory}" if plan.empty?

    apply(plan, SCREENSHOTS)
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

  # Apple's list of sizes and places, read at run time as it asks clients to.
  def catalog
    @catalog ||= @client.get("v1/appAssetLibraryRefData", {}).body.fetch("data").first.fetch("attributes")
  end

  # The groups of one placement type that take a PNG of this size.
  def groups(type, size)
    specs = catalog.fetch("imageSpecs").select do |spec|
      dimensions = spec.fetch("dimensions")
      size[0].between?(dimensions["minWidth"], dimensions["maxWidth"]) &&
        size[1].between?(dimensions["minHeight"], dimensions["maxHeight"])
    end.map { |spec| spec["specId"] }
    mappings = catalog.fetch("placementTypes").find { |item| item["placementTypeId"] == type }&.fetch("specMappings", nil)
    (mappings || []).select { |mapping| (mapping["specs"] & specs).any? }.map { |mapping| mapping["placementGroupId"] }
  end

  def artwork_groups(type, path)
    found = groups(type, self.class.size(path))
    raise "#{File.basename(path)} has a size App Store Connect does not take for #{type}" if found.empty?

    found
  end

  def device(path)
    DEVICES.keys.find { |name| File.basename(path).start_with?(name) } || raise("Unknown device in #{path}")
  end

  def screenshot_group(device, paths)
    platform, display = DEVICES.fetch(device)
    group = catalog.fetch("placementProfileGroups")
                   .find { |item| item["platform"] == platform && item["displayClassId"] == display }&.fetch("placementProfileGroupId")
    paths.each do |path|
      next if group && groups(SCREENSHOT, self.class.size(path)).include?(group)

      raise "#{path} has a size App Store Connect does not take for #{device}"
    end
    group
  end

  def apply(plan, category)
    ids = upload_missing(plan.flat_map(&:last).uniq, category)
    current = Hash.new { |cache, id| cache[id] = placements(id) }
    plan.map do |locale, localization_id, type, group, paths|
      placed = current[localization_id].select { |item| item["attributes"].values_at("placementType", "placementGroup") == [type, group] }
      outcome = replace(placed, paths.map { |path| ids.fetch(path) }, localization_id, type, group)
      "#{locale} #{type} #{group}: #{outcome}"
    end
  end

  def placements(localization_id)
    pages = @client.get(
      "v1/appStoreVersionLocalizations/#{localization_id}/placements",
      { include: "image", sort: "placementGroupPosition", limit: 200 }
    ).all_pages
    pages.flat_map { |page| page.body.fetch("data", []) }
  end

  # A placement cannot be edited, so a group whose images changed is placed anew.
  def replace(placed, image_ids, localization_id, type, group)
    return "unchanged" if placed.map { |item| item.dig("relationships", "image", "data", "id") } == image_ids

    placed.each { |item| @client.delete("v1/appAssetLibraryPlacements/#{item.fetch('id')}") }
    localization = { data: { type: "appStoreVersionLocalizations", id: localization_id } }
    created = image_ids.map do |image_id|
      create("appAssetLibraryPlacements", { placementType: type, placementGroup: group },
             { image: { data: { type: "appAssetLibraryImages", id: image_id } }, appStoreVersionLocalization: localization }).fetch("id")
    end
    if created.count > 1
      ordered = created.map { |id| { type: "appAssetLibraryPlacements", id: id } }
      create("appAssetLibraryPlacementOrderingRequests", { placementGroup: group },
             { orderedPlacements: { data: ordered }, appStoreVersionLocalization: localization })
    end
    "placed #{created.count}"
  end

  # One image ID per path; files with the same bytes share one.
  def upload_missing(paths, category)
    known = images.select { |item| item.dig("attributes", "category") == category && PLACEABLE_STATES.include?(item.dig("attributes", "state")) }
                  .to_h { |item| [item.dig("attributes", "referenceName"), item.fetch("id")] }
    references = paths.to_h { |path| [path, self.class.reference(path)] }
    started = references.invert.reject { |reference, _| known.key?(reference) }
                        .to_h { |reference, path| [reference, upload(path, reference, category)] }
    started.each { |reference, id| wait_until_processed(id, references.key(reference)) }
    references.transform_values { |reference| known[reference] || started.fetch(reference) }
  end

  def upload(path, reference, category)
    bytes = File.binread(path)
    image = create("appAssetLibraryImages",
                   { fileName: File.basename(path), fileSize: bytes.bytesize, category: category, referenceName: reference },
                   { assetLibrary: { data: { type: "appAssetLibraries", id: library_id } } })
    id = image.fetch("id")
    image.fetch("attributes").fetch("uploadOperations").each do |operation|
      @transfer.call(operation, bytes.byteslice(operation.fetch("offset"), operation.fetch("length")))
    end
    @client.patch("v1/appAssetLibraryImages/#{id}", { data: { type: "appAssetLibraryImages", id: id, attributes: { uploaded: true } } })
    id
  end

  # Sent once: repeating a request Apple may have applied would leave a copy.
  def create(type, attributes, relationships)
    @client.post("v1/#{type}", { data: { type: type, attributes: attributes, relationships: relationships } }, tries: 1).body.fetch("data")
  end

  def wait_until_processed(id, path)
    60.times do
      attributes = @client.get("v1/appAssetLibraryImages/#{id}").body.fetch("data").fetch("attributes")
      return if PLACEABLE_STATES.include?(attributes["state"])
      raise "App Store Connect refused #{path}: #{attributes['stateDetails']}" if attributes["state"] == "FAILED"

      @pause.call(5)
    end
    raise "App Store Connect did not finish processing #{path}"
  end
end
