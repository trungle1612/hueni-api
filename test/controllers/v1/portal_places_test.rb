require "test_helper"

class V1::PortalPlacesTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 10, 1, 12)
    @room = rooms(:garden)
    @room.place.update!(check_out_time: "12:00")
    @booking = @room.bookings.create!(start_date: "2026-10-10", end_date: "2026-10-12", guests: 2,
      guest_name: "Chị Hoa", guest_phone: "0905111333")
    @token = @booking.portal_token
  end

  def body = response.parsed_body
  def add(id, token = @token, headers: {}) = post(v1_booking_site_places_path(token), params: { place_id: id }, headers:, as: :json)
  def remove(id, token = @token, headers: {}) = delete(v1_booking_site_place_path(token, id), headers:)
  def ids = body["places"]&.pluck("id")
  def at(day, hour) = travel_to(Time.zone.local(2026, 10, day, hour))

  test "adding twice keeps one, removing is idempotent, the link shows the list oldest first" do
    add "heritage_chua_thien_mu"
    assert_response :success
    add "ChIJ-abc_1"
    add "heritage_chua_thien_mu"
    assert_equal %w[heritage_chua_thien_mu ChIJ-abc_1], ids
    assert_equal Time.current, Time.zone.parse(body["places"].first["added_at"])

    remove "heritage_chua_thien_mu"
    remove "heritage_chua_thien_mu"
    assert_response :success
    assert_equal %w[ChIJ-abc_1], ids

    get v1_booking_site_status_path(@token)
    assert_equal %w[ChIJ-abc_1], ids
    assert_equal 0, PaperTrail::Version.where(item_type: "BookingPlace").count
  end

  test "editable before and during the stay; shown after; gone once closed or cancelled" do
    add "a"
    at 10, 15
    add "b"
    assert_equal %w[a b], ids

    at 12, 12
    add "c"
    assert_response :unprocessable_entity
    assert_equal "not_editable", body["error"]
    remove "a"
    assert_response :unprocessable_entity
    get v1_booking_site_status_path(@token)
    assert_equal [ "after", %w[a b] ], [ body["phase"], ids ]

    at 26, 0
    get v1_booking_site_status_path(@token)
    assert_equal "closed", body["phase"]
    assert_not body.key?("places")
    add "c"
    assert_equal "not_editable", body["error"]

    at 5, 12
    @booking.update_with_status(status: "cancelled", cancel_reason: "Khách huỷ")
    get v1_booking_site_status_path(@token)
    assert_not body.key?("places")
    add "c"
    assert_equal "not_editable", body["error"]
    assert_equal %w[a b], @booking.saved_places.pluck(:place_id)
  end

  test "Tạo link mới keeps the list for the new link; old, bad and request tokens can't touch it" do
    add "a"
    old = @token
    legacy = @booking.signed_id(purpose: :booking_site, expires_in: 90.days)
    add "b", legacy
    assert_equal %w[a b], ids

    @booking.reset_portal_token!
    @token = @booking.portal_token
    get v1_booking_site_status_path(@token)
    assert_equal %w[a b], ids
    [ old, legacy, "nope" ].each do
      add "c", it
      assert_response :not_found
    end

    request = BookingRequest.create!(place: @room.place, room: @room, reply_by: 1.hour.from_now, start_date: "2026-11-01",
      end_date: "2026-11-02", guests: 2, guest_name: "Chị Hoa", guest_phone: "0905111333")
    add "c", request.signed_id(purpose: :booking_site)
    assert_equal "not_editable", body["error"]
  end

  test "another booking's places are never returned" do
    other = @room.bookings.create!(start_date: "2026-10-20", end_date: "2026-10-21", guest_name: "Anh Nam", guest_phone: "0905000999")
    other.saved_places.create!(place_id: "theirs")
    add "mine"
    assert_equal %w[mine], ids
    get v1_booking_site_status_path(@token)
    assert_equal %w[mine], ids
  end

  test "invalid ids and the 51st place are refused" do
    [ "", "a b", "x" * 121, "../a" ].each do
      add it
      assert_equal [ 422, "invalid_place" ], [ response.status, body["error"] ]
    end
    post v1_booking_site_places_path(@token), params: { place_id: [ "a" ] }, as: :json
    assert_equal "invalid_place", body["error"]

    50.times { @booking.saved_places.create!(place_id: "p#{it}") }
    add "p0"
    assert_response :success
    add "one_more"
    assert_equal [ 422, "too_many" ], [ response.status, body["error"] ]
    remove "p0"
    add "one_more"
    assert_response :success

    @booking.saved_places.create!(place_id: "old.rule id")
    remove "old.rule id"
    assert_response :success
    assert_not_includes ids, "old.rule id"
  end

  test "150 writes per 10 minutes per link, whatever the IP" do
    store = V1::BookingSiteController.cache_store
    memory = ActiveSupport::Cache::MemoryStore.new
    store.define_singleton_method(:increment) { |*args, **opts| memory.increment(*args, **opts) }
    149.times { add "a" }
    remove "a", headers: { "REMOTE_ADDR" => "10.0.0.2" }
    assert_response :success
    add "a", headers: { "REMOTE_ADDR" => "10.0.0.3" }
    assert_equal [ 429, "rate_limited" ], [ response.status, body["error"] ]
    other = @room.bookings.create!(start_date: "2026-10-20", end_date: "2026-10-21", guest_name: "Anh Nam", guest_phone: "0905000999")
    add "a", other.portal_token
    assert_response :success
    travel 11.minutes
    add "a"
    assert_response :success
  ensure
    store.singleton_class.remove_method(:increment)
  end

  test "hueni.me may send DELETE; the token stays out of the logs" do
    process :options, v1_booking_site_place_path(@token, "a"), headers: { "Origin" => "https://hueni.me", "Access-Control-Request-Method" => "DELETE" }
    assert_equal "https://hueni.me", response.headers["Access-Control-Allow-Origin"]
    assert_includes response.headers["Access-Control-Allow-Methods"], "DELETE"
    request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/v1/bookings/s3cret/places/a"))
    assert_equal "/v1/bookings/[FILTERED]/places/a", request.filtered_path
  end

  test "deleting the booking deletes its places" do
    add "a"
    Booking.where(id: @booking.id).delete_all
    assert_equal 0, BookingPlace.count
  end
end
