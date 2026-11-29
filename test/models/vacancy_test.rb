require "test_helper"

# Fixtures: tomo has limdim (4 guests, confirmed 2026-10-01..03) and garden (2 guests); hiuhill has no rooms.
class VacancyTest < ActiveSupport::TestCase
  def book(room, start_date, end_date, status: "confirmed")
    Booking.create!(room: rooms(room), start_date:, end_date:, status:)
  end

  test "booking starting today makes the room booked" do
    assert_equal({ "tomo-homestay" => { left: 1, max_guests: 2, online: false } }, Vacancy.on(Date.new(2026, 10, 1)))
  end

  test "a room under Bảo trì is not free through its last day" do
    travel_to Time.zone.local(2026, 10, 5, 12)
    rooms(:garden).update!(housekeeping: "maintenance", maintenance_reason: "Sơn lại", maintenance_until: "2026-10-06")
    assert_equal({ left: 1, max_guests: 4, online: false }, Vacancy.on(Date.new(2026, 10, 6))["tomo-homestay"])
    assert_equal({ left: 2, max_guests: 4, online: false }, Vacancy.on(Date.new(2026, 10, 7))["tomo-homestay"])
  end

  test "booking ending today leaves the room free" do
    assert_equal({ left: 2, max_guests: 4, online: false }, Vacancy.on(Date.new(2026, 10, 3))["tomo-homestay"])
  end

  test "a booking makes the room booked" do
    book(:garden, "2026-10-01", "2026-10-02")
    assert_equal({ left: 0, max_guests: 0, online: false }, Vacancy.on(Date.new(2026, 10, 1))["tomo-homestay"])
  end

  test "cancelled booking leaves the room free" do
    book(:garden, "2026-10-01", "2026-10-02", status: "cancelled")
    assert_equal({ left: 1, max_guests: 2, online: false }, Vacancy.on(Date.new(2026, 10, 1))["tomo-homestay"])
  end

  test "inactive rooms are excluded" do
    rooms(:limdim).update!(active: false)
    assert_equal({ left: 1, max_guests: 2, online: false }, Vacancy.on(Date.new(2026, 10, 5))["tomo-homestay"])
  end

  test "places without active rooms are omitted" do
    Room.create!(place: places(:hiuhill), name: "Old", max_guests: 2, active: false)
    assert_not Vacancy.on(Date.new(2026, 10, 5)).key?("hiuhill-homestay")
  end

  test "defaults to today in Huế, which starts at 17:00 UTC" do
    travel_to Time.utc(2026, 10, 2, 16, 59) do # 23:59 on Oct 2 in Huế
      assert_equal 1, Vacancy.on["tomo-homestay"][:left]
    end
    travel_to Time.utc(2026, 10, 2, 17, 0) do # 00:00 on Oct 3 in Huế, limdim checkout day
      assert_equal 2, Vacancy.on["tomo-homestay"][:left]
    end
  end

  test "a guest who checked out frees the room for the rest of the stay" do
    booking = bookings(:limdim_confirmed) # 1/10–3/10
    travel_to(Time.zone.local(2026, 10, 1, 14)) { booking.check_in(guests: 1) }
    travel_to(Time.zone.local(2026, 10, 2, 9)) { booking.check_out }
    assert_equal({ left: 2, max_guests: 4, online: false }, Vacancy.on(Date.new(2026, 10, 2))["tomo-homestay"])
  end

  test "an overdue guest keeps the room busy" do
    bookings(:limdim_confirmed).update_columns(checked_in_at: Time.zone.local(2026, 10, 1, 14)) # due out 3/10
    travel_to(Time.zone.local(2026, 10, 4, 9)) { assert_equal({ left: 1, max_guests: 2, online: false }, Vacancy.on["tomo-homestay"]) }
  end

  test "a stay counts only rooms free on every night that fit the guests" do
    assert_equal({ left: 1, max_guests: 2, online: false }, Vacancy.on(Date.new(2026, 10, 2), Date.new(2026, 10, 4))["tomo-homestay"], "limdim is booked on the 2nd")
    assert_equal({ left: 2, max_guests: 4, online: false }, Vacancy.on(Date.new(2026, 10, 3), Date.new(2026, 10, 5))["tomo-homestay"])
    assert_equal({ left: 1, max_guests: 4, online: false }, Vacancy.on(Date.new(2026, 10, 3), Date.new(2026, 10, 5), guests: 3)["tomo-homestay"])
    book(:garden, "2026-10-04", "2026-10-05")
    assert_equal({ left: 1, max_guests: 4, online: false }, Vacancy.on(Date.new(2026, 10, 3), Date.new(2026, 10, 5))["tomo-homestay"], "garden is booked on the last night")
  end
end
