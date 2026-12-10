# Trang đặt phòng của khách (#325): the guest's private link to one direct booking, and what follows the stay.
module Booking::GuestPortal
  extend ActiveSupport::Concern

  # Days after end_date the link still shows the stay.
  PORTAL_DAYS = 14
  # How far back "Có thay đổi" looks.
  PORTAL_CHANGES_FOR = 48.hours
  # Used while the homestay has no Giờ trả phòng.
  PORTAL_CHECK_OUT = "12:00"
  # Every 5th wrong try locks the unlock (#326), twice as long each time: 10,000 codes can't be walked through.
  PORTAL_TRIES = 5
  PORTAL_LOCK = 15.minutes

  included do
    # The link's key (#335): 24 random base58 characters kept in the row, so the URL carries nothing else. No expiry,
    # so a date change never kills the link: phase closes it. Tạo link mới gives a new one.
    has_secure_token :portal_key, length: 24
    # Links sent before #335 (a signed id + portal_version): they still open until Tạo link mới bumps the version.
    generates_token_for(:guest_portal) { portal_version }
    # Nơi đã lưu (#338). Tạo link mới changes the key only: the list stays.
    has_many :saved_places, -> { order(:created_at, :id) }, class_name: "BookingPlace", dependent: :delete_all
  end

  class_methods do
    # A portal key, or an older token: a signed one from before #335 (until Tạo link mới), or a hueni.me booking /
    # request signed_id (until the first Tạo link mới). Returns [ booking or unaccepted request, came by an older
    # token ], [ nil, false ] if neither.
    def find_by_portal_token(token)
      booking = find_by(portal_key: token.to_s)
      return [ booking, false ] if booking
      booking = find_by_token_for(:guest_portal, token)
      return [ booking, true ] if booking
      made = find_signed(token, purpose: :booking_site) || BookingRequest.find_signed(token, purpose: :booking_site)
      made = made.booking if made.is_a?(BookingRequest) && made.accepted?
      return [ nil, false ] if made.is_a?(Booking) && made.portal_version.positive?
      [ made, made.is_a?(Booking) ]
    end
  end

  def portal_token = (portal_key if manual? && guest_phone)
  # Saved with callbacks so Hoạt động logs Tạo link mới (#327); no validation, the booking itself doesn't change.
  # with_lock reloads: two resets at once both count. The new link is not sent or opened yet (#332).
  def reset_portal_token!
    with_lock do
      assign_attributes(portal_version: portal_version + 1, portal_key: self.class.generate_unique_secure_token(length: 24),
        portal_failed_count: 0, portal_locked_until: nil, portal_sent_at: nil, portal_opened_at: nil)
      save!(validate: false)
    end
  end

  def closes_on = end_date + PORTAL_DAYS

  # Nơi đã lưu (#338): shown until the link closes, changed until the guest leaves. Never on a cancelled booking.
  def portal_places_editable? = !cancelled? && phase.in?(%w[before during])
  def portal_places_json = saved_places.map { { id: it.place_id, added_at: it.created_at } }

  # :ok or :too_many. Saving a place twice keeps one. with_lock: two saves at 49 can't both pass the limit.
  def save_portal_place(place_id)
    with_lock do
      next :ok if saved_places.exists?(place_id:)
      next :too_many if saved_places.count >= BookingPlace::LIMIT
      saved_places.create!(place_id:)
      :ok
    end
  end

  # Đã gửi / Khách đã mở on Chi tiết đặt phòng (#332), the first time only, and only for the link of that version: a late
  # call racing Tạo link mới must not mark the new link. update_all: no paper_trail version, not in Hoạt động.
  # Sent is best effort: the desk tapped a way to send it, nobody knows the message went out.
  def portal_sent!(version) = portal_mark(:portal_sent_at, version)
  def portal_opened! = portal_mark(:portal_opened_at, portal_version)

  # The last 4 digits of the booking phone: :ok, :wrong or :locked. with_lock: parallel guesses count one by one.
  def try_portal_pin(last4)
    with_lock do
      next :locked if portal_locked_until&.future?
      digits = guest_phone.to_s.delete("^0-9").last(4)
      if digits.size == 4 && ActiveSupport::SecurityUtils.secure_compare(digits, last4.to_s)
        update_columns(portal_failed_count: 0, portal_locked_until: nil)
        next :ok
      end
      failed = portal_failed_count + 1
      locks, rest = failed.divmod(PORTAL_TRIES)
      update_columns(portal_failed_count: failed, portal_locked_until: ((PORTAL_LOCK * 2**(locks - 1)).from_now if rest.zero?))
      :wrong
    end
  end

  def portal_tries_left = portal_locked_until&.future? ? 0 : PORTAL_TRIES - portal_failed_count % PORTAL_TRIES

  # What keeps a device unlocked. Dies with Tạo link mới, a new guest phone, and when the page closes.
  def portal_unlock = portal_verifier.generate(portal_unlock_claim, expires_at: closes_on.in_time_zone)
  def portal_unlocked?(value) = value.present? && portal_verifier.verified(value) == portal_unlock_claim

  # Wi‑Fi and mã cửa: a confirmed guest, from the arrival day to check-out.
  def portal_door_open? = confirmed? && !held? && phase == "during"

  # before | during | after | closed. A guest arriving after midnight is during: the stay lasts until check-out time.
  def phase
    return "closed" if Date.current >= closes_on
    leaves_at = Time.zone.parse("#{end_date.iso8601} #{room.place.check_out_time || PORTAL_CHECK_OUT}")
    return "after" if checked_out_at || Time.current >= leaves_at
    checked_in_at || Date.current >= start_date ? "during" : "before"
  end

  def cancelled_at
    versions.where("json_extract(object_changes, '$.status[1]') = 'cancelled'").reorder(:id).last&.created_at if cancelled?
  end

  # Recent room moves and date edits, oldest first. Nhận phòng sớm moves start_date at the desk: not news to the guest.
  def portal_changes
    recent = versions.where(event: "update", created_at: PORTAL_CHANGES_FOR.ago..).reorder(:id)
      .reject { it.object_changes.key?("checked_in_at") }
    rooms = Room.where(id: recent.flat_map { Array(it.object_changes["room_id"]) }).pluck(:id, :name).to_h
    recent.flat_map do |version|
      changed, was, at = version.object_changes, version.object, version.created_at
      moved = changed["room_id"]&.then { |from, to| { field: "room", from: rooms[from], to: rooms[to], at: } }
      if changed.key?("start_date") || changed.key?("end_date")
        from = was.slice("start_date", "end_date")
        to = from.to_h { |key, value| [ key, changed[key]&.last || value ] }
        dated = { field: "dates", from:, to:, at: }
      end
      [ moved, dated ].compact
    end
  end

  private
    def portal_mark(column, version)
      self.class.where(id:, portal_version: version, column => nil).update_all(column => Time.current).positive?
    end

    def portal_verifier = Rails.application.message_verifier(:guest_unlock)

    # Signed, not encrypted: the phone goes in as a keyed digest.
    def portal_unlock_claim
      [ id, portal_version, OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, guest_phone.to_s) ]
    end
end
