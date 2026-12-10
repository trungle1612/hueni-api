require "test_helper"

class V1::GuestPortalTest < ActionDispatch::IntegrationTest
  KEYS = %w[arrival_note bank cancel_policy cancel_reason cancelled_at changes check_in check_out closes_on code
    door_code_available end_date guests hold_expires_at homestay phase phone places room room_type rules slug
    start_date status transfers].freeze

  setup do
    travel_to Time.zone.local(2026, 10, 1, 12)
    @room = rooms(:garden)
    @room.update!(price: 400_000)
    @place = @room.place
    @place.update!(check_in_time: "14:00", check_out_time: "12:00", arrival_note: "Ô tô dừng đầu kiệt")
    @booking = @room.bookings.create!(start_date: "2026-10-10", end_date: "2026-10-12", guests: 2,
      guest_name: "Chị Hoa", guest_phone: "0905111333", note: "ghi chú riêng")
  end

  def body = response.parsed_body
  def open_link(token) = get(v1_booking_site_status_path(token))
  def at(day, hour, min = 0) = travel_to(Time.zone.local(2026, 10, day, hour, min))
  def legacy(record) = record.signed_id(purpose: :booking_site, expires_in: 90.days)

  test "a direct booking with a phone has a link; iCal or phoneless ones have none" do
    open_link @booking.portal_token
    assert_response :success
    assert_equal KEYS, body.keys.sort
    assert_equal [ @place.slug, "before", "2026-10-26", "14:00", "Ô tô dừng đầu kiệt", "Linh hoạt", false, [] ],
      body.values_at("slug", "phase", "closes_on", "check_in", "arrival_note", "cancel_policy", "door_code_available", "changes")
    [ "Chị Hoa", "0905111333", "ghi chú riêng" ].each { assert_no_match it, response.body }

    assert_nil bookings(:limdim_confirmed).portal_token
    @booking.source = "ical"
    assert_nil @booking.portal_token
  end

  test "the phase follows the stay, in Huế time" do
    token = @booking.portal_token
    phase = -> { open_link(token); body["phase"] }
    at 9, 23, 59
    assert_equal "before", phase.()
    at 10, 0, 30
    assert_equal "during", phase.()
    at 12, 1 # a late arrival, after midnight
    assert_equal "during", phase.()
    at 12, 11, 59
    assert_equal "during", phase.()
    at 12, 12
    assert_equal "after", phase.()
    at 9, 15
    @booking.update_columns(checked_in_at: Time.current)
    assert_equal "during", phase.()
    at 11, 8
    @booking.update_columns(checked_out_at: Time.current)
    assert_equal "after", phase.()
    at 25, 23
    assert_equal "after", phase.()
    at 26, 0
    open_link token
    assert_equal({ "homestay" => @place.name, "start_date" => "2026-10-10", "end_date" => "2026-10-12", "phase" => "closed" }, body)
  end

  test "an older token works and is upgraded, until Tạo link mới revokes every earlier link" do
    request = BookingRequest.create!(place: @place, booking: @booking, status: "accepted", deposit_percent: 50, reply_by: 1.hour.from_now,
      start_date: @booking.start_date, end_date: @booking.end_date, guests: 2, guest_name: "Chị Hoa", guest_phone: "0905111333")
    old = [ @booking.portal_token, @booking.generate_token_for(:guest_portal), legacy(@booking), legacy(request) ]
    old.drop(1).each do |token|
      open_link token
      assert_equal request.code, body["request"]
      assert_equal @booking.portal_token, body["portal_token"]
      open_link body["portal_token"]
      assert_response :success
      assert_not body.key?("portal_token")
    end

    @booking.reset_portal_token!
    old.each do |token|
      open_link token
      assert_response :not_found
    end
    open_link @booking.portal_token
    assert_response :success
  end

  test "Khách đã mở (#332): the first open by the current link, not an older or a wrong one; Tạo link mới clears it" do
    open_link legacy(@booking)
    open_link "sai"
    assert_nil @booking.reload.portal_opened_at

    open_link @booking.portal_token
    assert_equal Time.current, @booking.reload.portal_opened_at
    at 2, 9
    assert_no_difference -> { @booking.versions.count } do
      open_link @booking.portal_token
    end
    assert_equal Time.zone.local(2026, 10, 1, 12), @booking.reload.portal_opened_at

    old = @booking.portal_token
    @booking.update_columns(portal_sent_at: Time.current)
    @booking.reset_portal_token!
    assert_equal [ nil, nil ], @booking.reload.values_at(:portal_sent_at, :portal_opened_at)
    assert_equal %w[portal_version], @booking.versions.last.object_changes.keys
    open_link old
    assert_nil @booking.reload.portal_opened_at
  end

  test "recent room and date changes, then the cancellation without the homestay's own words" do
    token = @booking.portal_token
    other = @place.rooms.create!(name: "Sen", max_guests: 2)
    @booking.update!(room: other, end_date: "2026-10-13")
    open_link token
    assert_equal [ [ "room", "Garden", "Sen" ],
      [ "dates", { "start_date" => "2026-10-10", "end_date" => "2026-10-12" }, { "start_date" => "2026-10-10", "end_date" => "2026-10-13" } ] ],
      body["changes"].map { it.values_at("field", "from", "to") }

    travel 49.hours
    @booking.update_with_status(status: "cancelled", cancel_reason: "other", cancel_reason_other: "chị Hoa nợ tiền")
    open_link token
    assert_equal [ "cancelled", "Khác", [] ], body.values_at("status", "cancel_reason", "changes")
    assert_not body.key?("total")
    assert body["cancelled_at"]
    assert_no_match "nợ tiền", response.body
  end

  test "the token is hidden from the request log" do
    request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/v1/bookings/s3cret--abc?x=1"))
    assert_equal "/v1/bookings/[FILTERED]?x=1", request.filtered_path
  end

  test "the link is a short random key (#335): new on Tạo link mới, never in the history" do
    key = @booking.portal_token
    assert_match(/\A[1-9A-HJ-NP-Za-km-z]{24}\z/, key)
    assert_equal "https://hueni.me/dat-phong/#{key}".size, 51
    @booking.update!(note: "đổi ghi chú")
    @booking.reset_portal_token!
    assert_not_equal key, @booking.reload.portal_token
    assert_match(/\A[1-9A-HJ-NP-Za-km-z]{24}\z/, @booking.portal_token)
    assert @booking.versions.none? { [ it.object, it.object_changes ].join.include?(key) || it.object.to_s.include?("portal_key") }
    open_link key
    assert_response :not_found
  end
end
