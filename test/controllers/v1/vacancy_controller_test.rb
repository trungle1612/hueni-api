require "test_helper"

class V1::VacancyControllerTest < ActionDispatch::IntegrationTest
  setup { travel_to Time.zone.local(2026, 10, 1, 12) } # limdim booked, garden free

  test "returns today's vacancy per place" do
    get "/v1/vacancy"

    assert_response :success
    assert_equal({ "date" => "2026-10-01", "from" => "2026-10-01", "to" => "2026-10-02", "guests" => 1,
                   "places" => { "tomo-homestay" => { "left" => 1, "max_guests" => 2, "online" => false } } }, response.parsed_body)
    assert_equal "max-age=60, public", response.headers["Cache-Control"]
  end

  test "allows CORS from hueni origins only" do
    get "/v1/vacancy", headers: { "Origin" => "https://hueni.me" }
    assert_equal "https://hueni.me", response.headers["Access-Control-Allow-Origin"]
    assert_includes response.headers["Vary"], "Origin"

    get "/v1/vacancy", headers: { "Origin" => "http://localhost:5173" }
    assert_equal "http://localhost:5173", response.headers["Access-Control-Allow-Origin"]

    get "/v1/vacancy", headers: { "Origin" => "https://evil.example" }
    assert_nil response.headers["Access-Control-Allow-Origin"]
  end

  test "exposes no guest or feed data" do
    bookings(:limdim_confirmed).update!(guest_phone: "0905123456", note: "secret", uid: "abc@airbnb.com", number: 142)
    get "/v1/vacancy"

    [ "Anh Minh", "0905123456", "secret", "abc@airbnb.com", calendar_feeds(:limdim_airbnb).url, "DP-0142", "142" ].each { assert_not_includes response.body, it }
  end

  test "cache is busted when a booking is written" do
    original, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new

    get "/v1/vacancy"
    assert_equal 1, response.parsed_body.dig("places", "tomo-homestay", "left")

    Booking.create!(room: rooms(:garden), start_date: "2026-10-01", end_date: "2026-10-02")
    get "/v1/vacancy"
    assert_equal 0, response.parsed_body.dig("places", "tomo-homestay", "left")
  ensure
    Rails.cache = original
  end

  def free = response.parsed_body["places"]

  test "a stay (#311): rooms free every night that fit the guests, oldest feed sync" do
    calendar_feeds(:limdim_airbnb).update_columns(last_synced_at: Time.zone.local(2026, 10, 1, 11))
    get "/v1/vacancy", params: { from: "2026-10-02", to: "2026-10-04", guests: 2 }
    assert_equal [ "2026-10-02", "2026-10-02", "2026-10-04", 2 ], response.parsed_body.values_at("date", "from", "to", "guests")
    assert_equal "2026-10-01T11:00:00.000+07:00", response.parsed_body["updated_at"]
    assert_equal({ "left" => 1, "max_guests" => 2, "online" => false }, free["tomo-homestay"])
    get "/v1/vacancy", params: { from: "2026-10-03", to: "2026-10-05", guests: 3 }
    assert_equal({ "left" => 1, "max_guests" => 4, "online" => false }, free["tomo-homestay"])
  end

  test "an open booking site: the rooms hue-ni sells, as the booking page counts them, cheapest night, reply time, pickup" do
    place = places(:tomo)
    rooms(:garden).update!(price: 450_500)
    rooms(:limdim).update!(price: 600_000)
    site_ready(place)
    place.update!(site_open: true, site_reply_minutes: 15)
    get "/v1/vacancy", params: { from: "2026-10-03", to: "2026-10-05", guests: 2 }
    assert_equal({ "left" => 2, "max_guests" => 4, "online" => true, "price_from" => 451_000, "reply_minutes" => 15 }, free["tomo-homestay"])

    place.update!(site_hidden_room_ids: [ rooms(:limdim).id ], transfer_partner: true, transfer_price: 200_000)
    get v1_booking_site_path(place.slug, from: "2026-10-03", to: "2026-10-05")
    offered = response.parsed_body["rooms"].count { it["free"] && it["max_guests"] >= 2 }
    get "/v1/vacancy", params: { from: "2026-10-03", to: "2026-10-05", guests: 2 }
    assert_equal({ "left" => offered, "max_guests" => 2, "online" => true, "price_from" => 451_000, "reply_minutes" => 15, "transfer" => true }, free["tomo-homestay"])

    travel_to Time.zone.local(2026, 10, 3, 21) # past the 20:00 cutoff for tonight: ask the owner, every room counts
    get "/v1/vacancy", params: { from: "2026-10-03", to: "2026-10-05" }
    assert_equal({ "left" => 2, "max_guests" => 4, "online" => false }, free["tomo-homestay"])
    get "/v1/vacancy", params: { from: "2026-10-04", to: "2026-10-05" }
    assert free.dig("tomo-homestay", "online")
  end

  test "nothing free: the next stay as long within 7 nights, with how many places" do
    Booking.create!(room: rooms(:garden), start_date: "2026-10-01", end_date: "2026-10-03")
    get "/v1/vacancy", params: { from: "2026-10-01", to: "2026-10-02" }
    assert_equal({ "date" => "2026-10-03", "count" => 1 }, response.parsed_body["next"])
    get "/v1/vacancy", params: { from: "2026-10-03", to: "2026-10-04" }
    assert_nil response.parsed_body["next"]

    Booking.create!(room: rooms(:garden), start_date: "2026-10-03", end_date: "2026-10-20")
    Booking.create!(room: rooms(:limdim), start_date: "2026-10-03", end_date: "2026-10-20")
    get "/v1/vacancy", params: { from: "2026-10-01", to: "2026-10-02" }
    assert_nil response.parsed_body["next"], "none within 7 nights"
  end

  test "invalid dates fall back to tonight" do
    get "/v1/vacancy"
    tonight = response.parsed_body
    [ { from: "2026-10-03", to: "2026-10-03" }, { from: "2026-10-03", to: "2026-11-03" }, { from: "nope", to: "2026-10-03" },
      { from: "2026-09-30", to: "2026-10-01" }, { from: "2026-10-03" } ].each do |stay|
      get "/v1/vacancy", params: stay
      assert_equal tonight, response.parsed_body, stay.inspect
    end
  end
end
