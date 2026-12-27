# Runs with any Ruby and no gem: `ruby fastlane/tests/asset_library_test.rb`.
# Tools/tests/test_asset_library.py runs it in CI.
require "tmpdir"
require_relative "../asset_library"

def check(what, condition)
  raise "FAILED: #{what}" unless condition

  puts "ok: #{what}"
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
      name = params.dig(:filter, :referenceName)
      page(name ? @images.select { |item| item["attributes"]["referenceName"] == name } : @images)
    when %r{\Av1/appStoreVersionLocalizations/(.+)/placements\z} then page(@placements.fetch($1, []))
    when %r{\Av1/appAssetLibraryImages/(.+)\z} then page(@images.find { |item| item["id"] == $1 })
    else raise "unexpected GET #{path}"
    end
  end

  def post(path, body, tries: 5)
    @calls << [:post, path, body[:data]]
    return page({ "id" => "placement" }) if path.end_with?("Placements")

    size = body[:data][:attributes][:fileSize]
    half = size / 2
    item = { "id" => "new#{@images.count}", "attributes" => {
      "state" => "AWAITING_UPLOAD", "referenceName" => body[:data][:attributes][:referenceName],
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

Dir.mktmpdir do |directory|
  %w[header search universal].each { |name| File.binwrite(File.join(directory, "#{name}.png"), "#{name}-bytes") }
  store = FakeStore.new
  sent = []
  locales = { "pt-BR" => "loc-pt", "it" => "loc-it", "en-US" => "loc-en" }
  lines = library(store, sent).place(directory: directory, localizations: locales)
  check "each artwork is uploaded once", store.count(:post, "Images") == 3 && store.count(:patch, "Images") == 3
  check "every byte is sent in parts", sent.each_slice(2).map(&:join).sort == %w[header-bytes search-bytes universal-bytes]
  check "both places are filled in every language", store.count(:post, "Placements") == 6
  check "English gets the worded artwork", lines.include?("en-US #{AssetLibrary::HEADER}: header.png placed") &&
                                           lines.include?("en-US #{AssetLibrary::SEARCH}: search.png placed")
  check "other languages get the universal one", lines.count { |line| line.include?("universal.png placed") } == 4

  header = store.images.find { |item| item["attributes"]["referenceName"].start_with?("kurn-header") }["id"]
  search = store.images.find { |item| item["attributes"]["referenceName"].start_with?("kurn-search") }["id"]
  placed = lambda do |id, type, image_id|
    { "id" => id, "attributes" => { "placementType" => type }, "relationships" => { "image" => { "data" => { "id" => image_id } } } }
  end
  again = FakeStore.new(images: store.images, placements: {
    "loc-en" => [placed.call("p1", AssetLibrary::HEADER, header), placed.call("p2", AssetLibrary::SEARCH, "other"),
                 placed.call("p3", "APP_SCREENSHOT", "shot")]
  })
  lines = library(again).place(directory: directory, localizations: { "en-US" => "loc-en" })
  check "a second run uploads nothing", again.count(:post, "Images").zero?
  check "the same artwork is left alone", lines.any? { |line| line.end_with?("header.png unchanged") }
  check "another image in the place is replaced", again.calls.map { |call| call[0, 2] } ==
    [[:delete, "v1/appAssetLibraryPlacements/p2"], [:post, "v1/appAssetLibraryPlacements"]]
  check "the placement names the image", again.calls.last[2][:relationships][:image][:data][:id] == search
end
