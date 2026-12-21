# Khách hueni.me (#359), admins only: travellers who logged in to hueni.me with Zalo (#350), their counts, and Xoá when
# one asks (Decree 13). Never shows `data` (it holds guest portal links), the Zalo id or tokens.
class Admin::TravelersController < Admin::BaseController
  def index
    week = 7.days.ago
    @counts = {
      "Tổng" => Traveler.count,
      "Mới 7 ngày" => Traveler.where(created_at: week..).count,
      "Hoạt động 7 ngày" => Traveler.active_since(week).count,
      "Hoạt động 30 ngày" => Traveler.active_since(30.days.ago).count,
      "Đã lưu dữ liệu" => Traveler.where(data_version: 1..).count
    }
    @query = params[:q].is_a?(String) ? params[:q].squish : ""
    @travelers = Traveler.select(:id, :name, :created_at, :last_seen_at, :data_version).order(created_at: :desc, id: :desc).to_a
    if @query.present? # in Ruby: SQLite can't fold Vietnamese letters
      text = Booking.search_fold(@query)
      @travelers.select! { Booking.search_fold(it.name).include?(text) }
    end
    @devices = TravelerToken.where(expires_at: Time.current.., traveler_id: @travelers.map(&:id)).group(:traveler_id).count
  end

  def destroy
    traveler = Traveler.find(params[:id])
    traveler.destroy! # like DELETE /v1/me: tokens go too
    redirect_to admin_travelers_path, notice: "Đã xoá tài khoản #{traveler.name.presence || "khách"}."
  end
end
