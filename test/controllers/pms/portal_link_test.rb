require "test_helper"

# Wi‑Fi, mã cửa, Hướng dẫn đường đến and Gửi link cho khách in the PWA (#327).
class Pms::PortalLinkTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 10, 1, 14)
    @booking = bookings(:limdim_confirmed) # Limdim 1/10–3/10, Anh Minh
    @booking.update!(guest_phone: "0905 123 456")
  end

  def staff!
    places(:tomo).place_memberships.create!(user: users(:admin), role: "staff")
    log_in users(:admin)
  end

  def link = "https://hueni.me/dat-phong/#{@booking.reload.portal_token}"

  test "owner sets Wi‑Fi and mã cửa on a room: never in the rooms list or its history" do
    room = rooms(:garden)
    log_in users(:owner)
    get edit_pms_room_path(room)
    assert_select "#door_code_help", "Đổi mã sau mỗi lượt khách."

    patch pms_room_path(room), params: { room: { wifi_name: "x" * 101 } }
    assert_response :unprocessable_entity
    assert_select "#wifi_name_error", text: /Tên Wi‑Fi/

    assert_no_difference -> { room.versions.count } do
      patch pms_room_path(room), params: { room: { wifi_name: " Hue Ni ", wifi_password: "matkhau123", door_code: "8642#" } }
    end
    assert_redirected_to pms_rooms_path
    assert_equal [ "Hue Ni", "matkhau123", "8642#" ], room.reload.values_at(:wifi_name, :wifi_password, :door_code)
    follow_redirect!
    assert_no_match(/matkhau123|8642#/, response.body)
  end

  test "owner sets Hướng dẫn đường đến in Quy định; the portal answers with it" do
    log_in users(:owner)
    patch pms_listing_rules_path, params: { place: { arrival_note: "x" * 1001 } }
    assert_response :unprocessable_entity
    assert_select "#rules_sheet[data-controller=open] #arrival_note_error", text: /Hướng dẫn đường đến/

    patch pms_listing_rules_path, params: { place: { arrival_note: " Kiệt nhỏ, ô tô dừng ở đầu kiệt " } }
    assert_redirected_to pms_listing_path
    get v1_booking_site_status_path(@booking.portal_token)
    assert_equal "Kiệt nhỏ, ô tô dừng ở đầu kiệt", response.parsed_body["arrival_note"]
  end

  test "staff get 403 on Wi‑Fi, mã cửa and Quy định" do
    staff!
    patch pms_room_path(rooms(:garden)), params: { room: { door_code: "1111" } }
    assert_response :forbidden
    patch pms_listing_rules_path, params: { place: { arrival_note: "X" } }
    assert_response :forbidden
    assert_equal [ nil, nil ], [ rooms(:garden).reload.door_code, places(:tomo).reload.arrival_note ]
  end

  test "Chi tiết đặt phòng: the link with Sao chép and Gửi qua Zalo; Tạo link mới kills the old one and is logged" do
    log_in users(:owner)
    get pms_booking_path(@booking)
    assert_select "#link-khach [data-controller=share][data-share-zalo-value='https://zalo.me/0905123456']" do
      assert_select "input[readonly][value=?]", link
      assert_select "button[data-action='share#copy']", "Sao chép"
      assert_select "button[data-action='share#share']", text: "Gửi qua Zalo cho Anh Minh"
    end
    assert_select "#link-khach form[action=?][data-turbo-confirm='Tạo link mới? Link cũ sẽ không mở được nữa.']", pms_stay_new_link_path(@booking)

    old = @booking.portal_token
    post pms_stay_new_link_path(@booking)
    assert_redirected_to pms_booking_path(@booking, anchor: "link-khach")
    follow_redirect!
    assert_select ".pms-toast", text: "Đã tạo link mới. Link cũ không mở được nữa."
    assert_select "#link-khach input[value=?]", link
    assert_select "#history", text: /Tạo link mới cho khách · Anh Minh/
    get v1_booking_site_status_path(old)
    assert_response :not_found
    get v1_booking_site_status_path(@booking.portal_token)
    assert_response :success
  end

  test "staff send and renew the link too" do
    staff!
    get pms_booking_path(@booking)
    assert_select "#link-khach input[value=?]", link
    assert_changes -> { @booking.reload.portal_version } do
      post pms_stay_new_link_path(@booking)
    end
  end

  test "no phone: the reason instead of the link; iCal: nothing; neither can be renewed" do
    @booking.update!(guest_phone: nil)
    log_in users(:owner)
    get pms_booking_path(@booking)
    assert_select "#link-khach", text: /Cần số điện thoại của khách/
    assert_select "#link-khach input, #link-khach form", 0
    post pms_stay_new_link_path(@booking)
    assert_response :not_found

    ical = Booking.create!(room: rooms(:garden), start_date: "2026-10-05", end_date: "2026-10-07", source: "ical",
      calendar_feed: calendar_feeds(:limdim_airbnb), uid: "x", guest_phone: "0905111222")
    get pms_booking_path(ical)
    assert_select "#link-khach", 0
    post pms_stay_new_link_path(ical)
    assert_response :not_found
  end

  test "a cancelled or checked-out guest keeps the link until the page closes" do
    log_in users(:owner)
    @booking.update!(status: "cancelled", cancel_reason: "Khách huỷ")
    get pms_booking_path(@booking)
    assert_select "#link-khach input[value=?]", link

    travel_to Time.zone.local(2026, 10, 17, 9) # closes_on = 3/10 + 14
    get pms_booking_path(@booking)
    assert_select "#link-khach", text: /Trang thông tin đã đóng, 14 ngày sau ngày trả phòng/
    assert_select "#link-khach input, #link-khach form", 0
  end

  test "Đã lưu shows the link above Xem trên lịch, or the reason without a phone" do
    log_in users(:owner)
    get saved_pms_booking_path(@booking)
    assert_select "#link-khach", text: /Gửi trang thông tin cho khách.*không cần cài app/m
    assert_select "#link-khach input[value=?]", link
    assert_select "#link-khach button", text: "Gửi qua Zalo cho Anh Minh"
    assert_select "#link-khach form", 0
    assert_select "#link-khach + a", "Xem trên lịch"

    @booking.update!(guest_phone: nil)
    get saved_pms_booking_path(@booking)
    assert_select "#link-khach", text: /Cần số điện thoại của khách/
  end

  test "another owner's booking is not found" do
    room = Room.create!(place: places(:hiuhill), name: "Đồi", max_guests: 2)
    stay = room.bookings.create!(start_date: "2026-10-02", end_date: "2026-10-03", guest_name: "Khách khác", guest_phone: "0905000111")
    log_in users(:owner)
    post pms_stay_new_link_path(stay)
    assert_response :not_found
    assert_equal 0, stay.reload.portal_version
  end
end
