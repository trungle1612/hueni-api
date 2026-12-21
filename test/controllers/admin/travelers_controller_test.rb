require "test_helper"

# Khách hueni.me (#359): admins see hueni.me travellers, their counts, and delete one on request.
class Admin::TravelersControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 10, 1, 12)
    @lan = Traveler.create!(zalo_id: "zalo-secret-lan", name: "Ánh Lan", created_at: 3.days.ago, last_seen_at: 1.day.ago,
      data: { "trip" => "portal-token-secret" }, data_version: 2)
    @minh = Traveler.create!(zalo_id: "zalo-secret-minh", name: "Minh", created_at: 40.days.ago, last_seen_at: 20.days.ago)
    @noname = Traveler.create!(zalo_id: "zalo-secret-x", created_at: 60.days.ago, last_seen_at: 59.days.ago)
    2.times { @lan.tokens.create! }
    @lan.tokens.create!.update_columns(expires_at: 1.minute.ago)
    log_in users(:admin)
  end

  test "counts and the list, newest first, never data or the Zalo id" do
    get admin_travelers_path
    assert_response :success
    assert_select "a.menu-active[href=?]", admin_travelers_path
    assert_select "#traveler_counts", text: /Tổng\s*3.*Mới 7 ngày\s*1.*Hoạt động 7 ngày\s*1.*Hoạt động 30 ngày\s*2.*Đã lưu dữ liệu\s*1/m
    assert_select "#travelers li", 3
    assert_select "#travelers li:first-child", text: /Ánh Lan.*Đã lưu.*28\/09\/2026.*30\/09 12:00.*2 thiết bị/m
    assert_select "#traveler_#{@minh.id}", text: /Minh.*0 thiết bị/m
    assert_select "#traveler_#{@minh.id}", text: /Đã lưu/, count: 0
    assert_select "#traveler_#{@noname.id}", text: /Chưa có tên/
    assert_no_match(/zalo-secret|portal-token-secret/, response.body)
  end

  test "search by name folds Vietnamese letters" do
    get admin_travelers_path(q: " anh ")
    assert_select "#travelers li", 1
    assert_select "#traveler_#{@lan.id}"
    get admin_travelers_path(q: "nobody")
    assert_select "#travelers", count: 0
    assert_select "main", text: /Không có khách tên “nobody”/
  end

  test "Xoá deletes the traveller and their tokens" do
    get admin_travelers_path
    assert_select "#traveler_#{@lan.id} form[data-turbo-confirm*=?]", "Ánh Lan"
    delete admin_traveler_path(@lan)
    assert_redirected_to admin_travelers_path
    assert_equal "Đã xoá tài khoản Ánh Lan.", flash[:notice]
    assert_not Traveler.exists?(@lan.id)
    assert_empty TravelerToken.where(traveler_id: @lan.id)
    assert_equal 2, Traveler.count
  end

  test "unknown id is a 404" do
    delete admin_traveler_path(id: 0)
    assert_response :not_found
  end
end
