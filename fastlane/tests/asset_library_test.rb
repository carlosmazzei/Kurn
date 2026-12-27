# Runs with any Ruby and no gem: `ruby fastlane/tests/asset_library_test.rb`.
# Tools/tests/test_asset_library.py runs it in CI.
require "tmpdir"
require_relative "../asset_library"

def check(what, condition)
  raise "FAILED: #{what}" unless condition

  puts "ok: #{what}"
end

def spec(id, width, height)
  { "specId" => id, "dimensions" => { "minWidth" => width, "maxWidth" => width, "minHeight" => height, "maxHeight" => height } }
end

def type(id, groups)
  { "placementTypeId" => id, "specMappings" => groups.map { |group, specs| { "placementGroupId" => group, "specs" => specs } } }
end

CATALOG = {
  "imageSpecs" => [spec("phone", 1320, 2868), spec("pad", 2048, 2732), spec("watch", 416, 496),
                   spec("header", 3840, 1646), spec("search", 3840, 2560), spec("universal", 5244, 2950)],
  "placementProfileGroups" => [
    { "placementProfileGroupId" => "IMESSAGE", "platform" => "IMESSAGE_APP_STORE", "displayClassId" => "IPHONE_DYNAMIC_ISLAND_LARGE_DISPLAY" },
    { "placementProfileGroupId" => "PHONE", "platform" => "IPHONE_APP_STORE", "displayClassId" => "IPHONE_DYNAMIC_ISLAND_LARGE_DISPLAY" },
    { "placementProfileGroupId" => "PAD129", "platform" => "IPAD_APP_STORE", "displayClassId" => "IPAD_129_DISPLAY" },
    { "placementProfileGroupId" => "PAD13", "platform" => "IPAD_APP_STORE", "displayClassId" => "IPAD_13_DISPLAY" },
    { "placementProfileGroupId" => "WATCH", "platform" => "WATCH_APP_STORE", "displayClassId" => "WATCH_SERIES_10" }
  ],
  "placementTypes" => [
    type("APP_SCREENSHOT", { "PHONE" => ["phone"], "PAD129" => ["pad"], "PAD13" => ["pad"], "WATCH" => ["watch"] }),
    type("PRODUCT_PAGE_HEADER_ASSET", { "ART" => %w[header universal] }),
    type("APP_STORE_SEARCH_RESULTS_ASSET", { "ART" => %w[search universal] })
  ]
}.freeze

# The start of a PNG, which is all the size is read from.
def png(path, width, height, content)
  Dir.mkdir(File.dirname(path)) unless Dir.exist?(File.dirname(path))
  File.binwrite(path, "\x89PNG\r\n\x1a\n".b + [13].pack("N") + "IHDR" + [width, height].pack("N2") + content)
end

class FakeStore
  Page = Struct.new(:body) do
    def all_pages = [self]
  end

  attr_reader :calls, :images, :placements

  def initialize(images: [], placements: {}, refuse: [])
    @images = images
    @placements = placements
    @refuse = refuse
    @calls = []
  end

  def get(path, params = nil)
    case path
    when "v1/apps/app/assetLibrary" then page({ "id" => "library" })
    when "v1/appAssetLibraries/library/images"
      page(@images)
    when "v1/appAssetLibraryRefData" then page([{ "attributes" => CATALOG }])
    when %r{\Av1/appStoreVersionLocalizations/(.+)/placements\z} then page(@placements.fetch($1, []))
    when %r{\Av1/appAssetLibraryImages/(.+)\z} then page(@images.find { |item| item["id"] == $1 })
    else raise "unexpected GET #{path}"
    end
  end

  def post(path, body, tries: 5)
    @calls << [:post, path, body[:data]]
    return page({ "id" => "placement#{@calls.count}" }) unless path.end_with?("Images")

    size = body[:data][:attributes][:fileSize]
    half = size / 2
    item = { "id" => "new#{@images.count}", "attributes" => {
      "state" => "AWAITING_UPLOAD", "category" => body[:data][:attributes][:category],
      "fileName" => body[:data][:attributes][:fileName], "referenceName" => body[:data][:attributes][:referenceName],
      "uploadOperations" => [{ "offset" => 0, "length" => half }, { "offset" => half, "length" => size - half }]
    } }
    @images << item
    page(item)
  end

  def patch(path, body)
    @calls << [:patch, path, body[:data]]
    @images.find { |item| path.end_with?(item["id"]) }["attributes"]["state"] = "PREPARE_FOR_SUBMISSION"
  end

  def delete(path)
    raise "409" if @refuse.any? { |id| path.end_with?(id) }

    @calls << [:delete, path]
    nil
  end

  def count(verb, part) = @calls.count { |call| call[0] == verb && call[1].include?(part) }

  private

  def page(data) = Page.new({ "data" => data })
end

def image(id, name: "iPhone 17 Pro Max-01Meetings.png", state: "PREPARE_FOR_SUBMISSION", category: AssetLibrary::SCREENSHOTS, placements: [])
  item = { "id" => id, "attributes" => { "fileName" => name, "state" => state, "category" => category } }
  item["relationships"] = { "placements" => { "data" => placements } } unless placements.nil?
  item
end

def library(store, sent = [])
  AssetLibrary.new(client: store, app_id: "app", transfer: ->(_, bytes) { sent << bytes }, pause: ->(_) {})
end

store = FakeStore.new(refuse: ["refused"], images: [
  image("old"),
  image("watch", name: "Apple Watch Series 11 (46mm)-01Recording.png"),
  image("failed", state: "FAILED"),
  image("refused"),
  image("used", placements: [{ "id" => "p" }]),
  image("unknown", placements: nil),
  image("approved", state: "APPROVED"),
  image("review", state: "IN_REVIEW"),
  image("mine", name: "my photo.png"),
  image("art", name: "iPhone-01Art.png", category: AssetLibrary::CREATIVE)
])
report = library(store).report.join("\n")
check "the report counts everything", report.include?("10 images, 8 not used") && report.include?("4 are leftover")
check "a report changes nothing", store.calls.empty?
check "a refusal is counted, not raised", library(store).prune.include?("Deleted 3 leftover screenshots, 1 refused")
deleted = store.calls.map { |call| call[1].split("/").last }
check "only unused pipeline screenshots are deleted", deleted == %w[old watch failed]

def placed(id, type, group, image_id)
  { "id" => id, "attributes" => { "placementType" => type, "placementGroup" => group },
    "relationships" => { "image" => { "data" => { "id" => image_id } } } }
end

Dir.mktmpdir do |directory|
  png("#{directory}/header.png", 3840, 1646, "h")
  png("#{directory}/search.png", 3840, 2560, "s")
  png("#{directory}/universal.png", 5244, 2950, "u")
  store = FakeStore.new
  sent = []
  lines = library(store, sent).place_artwork(directory: directory, localizations: { "pt-BR" => "loc-pt", "it" => "loc-it", "en-US" => "loc-en" })
  check "each artwork is uploaded once", store.count(:post, "Images") == 3 && store.count(:patch, "Images") == 3
  check "every byte is sent in parts", sent.each_slice(2).map(&:join).sort == Dir["#{directory}/*.png"].map { |path| File.binread(path) }.sort
  check "both places are filled in every language", lines.count { |line| line.end_with?("ART: placed 1") } == 6
  by_file = store.images.to_h { |item| item["attributes"].values_at("fileName").push(item["id"]) }
  shown = lambda do |localization|
    store.calls.select { |call| call[1].end_with?("Placements") && call[2][:relationships][:appStoreVersionLocalization][:data][:id] == localization }
         .to_h { |call| [call[2][:attributes][:placementType], call[2][:relationships][:image][:data][:id]] }
  end
  check "English gets the worded artwork", shown.call("loc-en") == { AssetLibrary::HEADER => by_file["header.png"], AssetLibrary::SEARCH => by_file["search.png"] }
  check "other languages get the universal one", shown.call("loc-pt").values.uniq == [by_file["universal.png"]]

  again = FakeStore.new(images: store.images, placements: {
    "loc-en" => [placed("p1", AssetLibrary::HEADER, "ART", by_file["header.png"]), placed("p2", AssetLibrary::SEARCH, "ART", "other"),
                 placed("p3", "APP_SCREENSHOT", "PHONE", "shot")]
  })
  lines = library(again).place_artwork(directory: directory, localizations: { "en-US" => "loc-en" })
  check "a second run uploads nothing", again.count(:post, "Images").zero?
  check "the same artwork is left alone", lines.first.end_with?("unchanged")
  check "only the other image is replaced", again.calls.map { |call| call[0, 2] } ==
    [[:delete, "v1/appAssetLibraryPlacements/p2"], [:post, "v1/appAssetLibraryPlacements"]]

  png("#{directory}/header.png", 100, 100, "h")
  wrong = FakeStore.new
  refused = begin
    library(wrong).place_artwork(directory: directory, localizations: { "en-US" => "loc-en" })
  rescue RuntimeError => error
    error.message
  end
  check "a wrong size stops before anything changes", refused.include?("header.png has a size") && wrong.calls.empty?
end

Dir.mktmpdir do |directory|
  phone, pad, watch = "iPhone 17 Pro Max", "iPad Pro 13-inch (M5)", "Apple Watch Series 11 (46mm)"
  { "en-US" => "same", "en-CA" => "same", "pt-BR" => "other" }.each do |locale, text|
    png("#{directory}/#{locale}/#{phone}-01Meetings.png", 1320, 2868, "#{text}1")
    png("#{directory}/#{locale}/#{phone}-02Transcript.png", 1320, 2868, "#{text}2")
    png("#{directory}/#{locale}/#{pad}-01Meetings.png", 2048, 2732, "#{text}3")
    png("#{directory}/#{locale}/#{watch}-01Recording.png", 416, 496, "watch")
  end
  locales = { "en-US" => "loc-us", "en-CA" => "loc-ca", "pt-BR" => "loc-pt" }
  store = FakeStore.new
  lines = library(store).place_screenshots(directory: directory, localizations: locales)
  check "a file shared by languages is uploaded once", store.count(:post, "Images") == 7
  check "every language and device is placed", lines.count == 9 && store.count(:post, "appAssetLibraryPlacements") == 12
  check "each device goes to its own App Store group", lines.map { |line| line[/ (PHONE|PAD13|WATCH):/, 1] }.tally == { "PHONE" => 3, "PAD13" => 3, "WATCH" => 3 }
  order = store.calls.find { |call| call[1].end_with?("OrderingRequests") }[2]
  check "the order of a device's screens is set", order[:relationships][:orderedPlacements][:data].count == 2 && store.count(:post, "OrderingRequests") == 3
  names = store.images.to_h { |item| [item["id"], item["attributes"]["fileName"]] }
  english = store.calls.select { |call| call[1].end_with?("LibraryPlacements") && call[2][:relationships][:appStoreVersionLocalization][:data][:id] == "loc-us" }
  check "screens keep their numbered order", english.map { |call| names[call[2][:relationships][:image][:data][:id]] }.select { |name| name.start_with?("iPhone") } ==
    ["#{phone}-01Meetings.png", "#{phone}-02Transcript.png"]

  files = Dir["#{directory}/*/*.png"]
  store.images.each { |item| item["relationships"] = { "placements" => { "data" => [] } } }
  check "files about to be used are not deleted", library(store).prune(keep: files).include?("Deleted 0")
  check "once unused they are", library(store).prune.include?("Deleted 7")

  missing = begin
    library(FakeStore.new).place_screenshots(directory: directory, localizations: { "en-US" => "loc-us" })
  rescue RuntimeError => error
    error.message
  end
  check "a language the version lacks is an error", missing.include?("has no en-CA localization")
end
