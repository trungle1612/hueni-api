require "test_helper"

class V1::GuestUnlockTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 10, 1, 12)
    @room = rooms(:garden)
    @room.update!(price: 400_000, wifi_name: "Hue Ni", wifi_password: "matkhau123", door_code: "8642#")
    @place = @room.place
    @place.update!(check_in_time: "14:00", check_out_time: "12:00", transfer_partner: true, transfer_price: 200_000,
      driver_phone: "0905000111", bank_name: "VCB", bank_account: "0123456789", bank_holder: "TRAN A")
    @booking = @room.bookings.create!(start_date: "2026-10-10", end_date: "2026-10-12", guests: 2,
      guest_name: "Chị Hoa", guest_phone: "0905111333")
    @booking.transfers.create!(place: @place, kind: "arrival", date: @booking.start_date, pickup_time: "10:00", price: 200_000)
    @token = @booking.portal_token
  end

  def body = response.parsed_body
  def unlock(last4, token = @token) = post(v1_booking_site_unlock_path(token), params: { last4: }, as: :json)
  def open_link(value = nil) = get(v1_booking_site_status_path(@token), headers: { "X-Booking-Unlock" => value }.compact)
  def at(day, hour, min = 0) = travel_to(Time.zone.local(2026, 10, day, hour, min))

  test "right digits give the private block and keep the device unlocked; the link alone shows no secrets" do
    open_link
    assert_not body.key?("private")
    assert_equal "no-store", response.headers["Cache-Control"]
    assert body["door_code_available"]
    assert_no_match(/8642|matkhau123/, response.body)
    assert_empty body.keys & %w[total deposit paid]
    assert_not body["transfers"].first.key?("price")

    unlock "1333"
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal Time.zone.local(2026, 10, 26), Time.zone.parse(body["expires_at"])
    block = body["private"]
    assert_equal [ "Chị Hoa", 800_000, 0, 800_000, "VCB", @booking.code.delete("-") ],
      [ *block.values_at("guest_name", "total", "paid", "due"), block.dig("bank", "name"), block.dig("bank", "content") ]
    assert_equal 200_000, block["transfers"].first["price"]
    value = body["unlock"]

    open_link value
    assert_equal block, body["private"]
    open_link "forged"
    assert_not body.key?("private")

    @booking.payments.create!(amount: 800_000, payment_method: "cash", kind: "payment")
    open_link value
    assert_equal [ 0, nil ], body["private"].values_at("due", "bank")

    @booking.update!(guest_phone: "0905222333")
    open_link value
    assert_not body.key?("private")
    @booking.update!(guest_phone: "0905111333")

    @booking.reset_portal_token!
    @token = @booking.portal_token
    open_link value
    assert_not body.key?("private")
  end

  test "Wi‑Fi and mã cửa only during the stay, never once checked out or cancelled" do
    unlock "1333"
    value = body["unlock"]
    secrets = -> { open_link(value); body["private"].slice("wifi", "door_code") }
    during = { "wifi" => { "name" => "Hue Ni", "password" => "matkhau123" }, "door_code" => "8642#" }
    at 9, 23, 59
    assert_equal({}, secrets.())
    at 10, 0
    assert_equal during, secrets.()
    at 12, 12
    assert_equal({}, secrets.())
    at 11, 8
    @booking.update_columns(checked_in_at: 1.hour.ago, checked_out_at: Time.current)
    assert_equal({}, secrets.())
    @booking.update_columns(checked_in_at: nil, checked_out_at: nil)
    @booking.update_with_status(status: "cancelled", cancel_reason: "Khách huỷ")
    assert_equal({}, secrets.())
    assert_equal [ nil, nil ], body["private"].values_at("due", "bank")
    at 26, 0
    open_link value
    assert_not body.key?("private")
    unlock "1333"
    assert_response :not_found
  end

  test "5 wrong tries lock the booking for 15 minutes, then twice as long each time" do
    [ "", "333", "13330", "abcd" ].each do |junk|
      unlock junk
      assert_response :unprocessable_entity
      assert_equal "invalid", body["error"]
    end
    wrong = -> { unlock("0000"); body["left"] }
    assert_equal [ 4, 3, 2, 1, 0 ], Array.new(5) { wrong.() }
    unlock "1333"
    assert_response :too_many_requests
    assert_equal [ "locked", 15.minutes.from_now.as_json ], body.values_at("error", "until")

    travel 16.minutes
    assert_equal [ 4, 3, 2, 1, 0 ], Array.new(5) { wrong.() }
    unlock "1333"
    assert_equal 30.minutes.from_now.as_json, body["until"]

    travel 31.minutes
    unlock "1333"
    assert_response :success
    assert_equal 4, wrong.()
  end

  test "blank Wi‑Fi and mã cửa count as unset" do
    @room.update!(wifi_name: " ", wifi_password: "", door_code: "  ")
    assert_equal [ nil, nil, nil ], [ @room.wifi_name, @room.wifi_password, @room.door_code ]
  end

  test "a held booking shows its bank; a pending request cannot be unlocked" do
    @booking.update_columns(online: true, hold_expires_at: 1.hour.from_now)
    open_link
    assert_equal [ "held", 800_000, "0123456789" ], [ body["status"], body["total"], body.dig("bank", "account") ]
    assert_equal 200_000, body["transfers"].first["price"]

    request = BookingRequest.create!(place: @place, room: @room, reply_by: 1.hour.from_now, start_date: "2026-11-01",
      end_date: "2026-11-02", guests: 2, guest_name: "Chị Hoa", guest_phone: "0905111333")
    unlock "1333", request.signed_id(purpose: :booking_site)
    assert_response :not_found
  end

  test "hueni.me may send X-Booking-Unlock; last4 and the token stay out of the logs" do
    process :options, v1_booking_site_unlock_path(@token), headers: { "Origin" => "https://hueni.me" }
    assert_equal "https://hueni.me", response.headers["Access-Control-Allow-Origin"]
    assert_includes response.headers["Access-Control-Allow-Headers"], "X-Booking-Unlock"
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "last4" => "[FILTERED]", "door_code" => "[FILTERED]", "wifi_password" => "[FILTERED]" },
      filter.filter("last4" => "1333", "door_code" => "8642", "wifi_password" => "x"))
    request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/v1/bookings/s3cret--abc/unlock"))
    assert_equal "/v1/bookings/[FILTERED]/unlock", request.filtered_path
  end
end
