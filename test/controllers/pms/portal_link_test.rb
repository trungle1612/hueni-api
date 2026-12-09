require "test_helper"

# Wi‑Fi, mã cửa, Hướng dẫn đường đến and Gửi link cho khách in the PWA (#327); Đã gửi / Khách đã mở and the ⋯ sheet (#332).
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
    assert_select "#link-khach [data-controller=guest-link][data-guest-link-zalo-value='https://zalo.me/0905123456']" do
      assert_select "input[readonly][value=?]", link
      assert_select "button[data-action='guest-link#copy']", "Sao chép"
      assert_select "button[data-action='guest-link#zalo']", text: "Gửi qua Zalo cho Anh Minh"
    end
    assert_select "#gui-link form[action=?][data-turbo-confirm='Tạo link mới? Link cũ sẽ không mở được nữa.']", pms_stay_new_link_path(@booking)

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
    post pms_stay_sent_link_path(@booking, v: 0)
    assert_response :no_content
    assert_changes -> { @booking.reload.portal_version } do
      post pms_stay_new_link_path(@booking)
    end
  end

  test "status line (#332): Chưa gửi → Đã gửi → Khách đã mở lúc…, back to Chưa gửi after Tạo link mới; not in Lịch sử" do
    log_in users(:owner)
    get pms_booking_path(@booking)
    assert_select "#link-khach [data-guest-link-target=status]", "Chưa gửi cho khách"
    assert_select "[data-guest-link-sent-url-value=?]", pms_stay_sent_link_path(@booking, v: 0)

    assert_no_difference -> { @booking.versions.count } do
      post pms_stay_sent_link_path(@booking, v: 0)
      travel 1.hour
      post pms_stay_sent_link_path(@booking, v: 0)
    end
    assert_response :no_content
    assert_equal Time.zone.local(2026, 10, 1, 14), @booking.reload.portal_sent_at
    get pms_booking_path(@booking)
    assert_select "#link-khach p", "Đã gửi · khách chưa mở"
    assert_select "[data-guest-link-sent-url-value]", 0
    assert_select "[data-guest-link-target=status]", 0

    get v1_booking_site_status_path(@booking.portal_token)
    get pms_booking_path(@booking)
    assert_select "#link-khach p.text-pms-pos", "Khách đã mở lúc 01/10 15:00"

    post pms_stay_new_link_path(@booking)
    follow_redirect!
    assert_select "#link-khach [data-guest-link-target=status]", "Chưa gửi cho khách"
    assert_select "[data-guest-link-sent-url-value=?]", pms_stay_sent_link_path(@booking, v: 1)
    assert_select "#history", text: /Tạo link mới cho khách/
    assert_select "#history", text: /gửi|mở/i, count: 0
    # A late Đã gửi from the old link's page doesn't mark the new link.
    post pms_stay_sent_link_path(@booking, v: 0)
    assert_response :no_content
    assert_nil @booking.reload.portal_sent_at
  end

  test "a cancelled booking: the guest will see it cancelled" do
    @booking.update!(status: "cancelled", cancel_reason: "Khách huỷ", portal_opened_at: Time.current)
    log_in users(:owner)
    get pms_booking_path(@booking)
    assert_select "#link-khach p", "Khách mở link sẽ thấy đặt phòng đã huỷ"
  end

  test "⋯ sheet (#332): Lời nhắn kèm link, Tin nhắn, App khác, Mã QR of the link, Khách sẽ thấy, Tạo link mới" do
    places(:tomo).update!(check_in_time: "14:00")
    log_in users(:owner)
    get pms_booking_path(@booking)
    assert_select "#link-khach button[popovertarget=gui-link][aria-label='Cách gửi khác và cài đặt trang']"
    assert_select "#gui-link[popover][role=dialog]" do
      assert_select "h2", "Gửi trang thông tin cho khách"
      assert_select "textarea[data-guest-link-target=message]",
        "Chào Anh Minh, #{places(:tomo).name} gửi thông tin đặt phòng: giờ nhận phòng 14:00 ngày 01/10, đường đi, wifi và số liên hệ. Mở link này nhé: #{link}"
      assert_select "button[data-action='guest-link#copyMessage']", "Sao chép lời nhắn và link"
      assert_select "button[data-action='guest-link#zalo'][data-guest-link-message-param=true]", "Zalo"
      assert_select "a[href='sms:0905123456'][data-action='guest-link#sms']", "Tin nhắn"
      assert_select "button[data-action='guest-link#share']", "App khác"
      assert_select "button[aria-pressed=false][aria-controls=gui-link_qr]", "Mã QR"
      assert_select "#gui-link_qr[hidden] svg[role=img] path"
      assert_select "li", 3
      assert_select "form[action=?] button", pms_stay_new_link_path(@booking), text: "Tạo link mới, link cũ ngừng hoạt động"
    end

    get saved_pms_booking_path(@booking)
    assert_select "#gui-link, [data-guest-link-target=status], button[popovertarget=gui-link]", 0
  end

  test "Mã QR draws exactly the code's dark modules" do
    helper = ApplicationController.helpers
    modules = RQRCodeCore::QRCode.new(link, level: :m).modules
    svg = Nokogiri::HTML5.fragment(helper.pms_qr(link, label: "QR")).at("svg")
    size = modules.size + 8
    assert_equal "0 0 #{size} #{size}", svg["viewBox"]
    drawn = Array.new(modules.size) { Array.new(modules.size, false) }
    svg.at("path")["d"].scan(/M(\d+) (\d+)h(\d+)/) { |x, y, run| run.to_i.times { drawn[y.to_i - 4][x.to_i - 4 + it] = true } }
    assert_equal modules, drawn
  end

  test "no phone: the reason instead of the link; iCal: nothing; neither can be renewed" do
    @booking.update!(guest_phone: nil)
    log_in users(:owner)
    get pms_booking_path(@booking)
    assert_select "#link-khach", text: /Cần số điện thoại của khách/
    assert_select "#link-khach input, #link-khach form", 0
    post pms_stay_new_link_path(@booking)
    assert_response :not_found
    post pms_stay_sent_link_path(@booking, v: 0)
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
    assert_select "#link-khach [data-guest-link-sent-url-value=?]", pms_stay_sent_link_path(@booking, v: 0)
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
    post pms_stay_sent_link_path(stay, v: 0)
    assert_response :not_found
    assert_equal [ 0, nil ], stay.reload.values_at(:portal_version, :portal_sent_at)
  end
end
