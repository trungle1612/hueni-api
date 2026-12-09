class Booking < ApplicationRecord
  include VndPrice
  include GuestPortal

  belongs_to :room
  belongs_to :calendar_feed, optional: true
  belongs_to :group, optional: true
  # Saved on their own (Payment checks the balance), never along with the booking.
  has_many :payments, dependent: :destroy, autosave: false, validate: false
  has_many :charges, class_name: "BookingCharge", dependent: :destroy
  has_many :refund_requests, dependent: :destroy
  has_many :transfers, dependent: :delete_all
  has_paper_trail on: %i[create update destroy], only: %i[room_id start_date end_date status guests guest_name guest_phone note price weekend_price discount discount_reason cancel_reason checked_in_at checked_out_at removed_from_feed_at declared_at group_id pays_own portal_version],
    skip: %i[portal_key], meta: { place_id: ->(booking) { booking.room.place_id }, room_id: :room_id }

  after_commit { Vacancy.bust }
  # Thông báo (#216), saved with the change.
  after_create { Notification.booking("booking", self) }
  after_update { Notification.booking("cancel", self, [ guest_name.presence, Notification.dates(self) ].compact.join(" "), cancel_reason) if saved_change_to_status?(to: "cancelled") }
  # Đưa đón sân bay (#306): cancelled with the booking, back with Khôi phục. The departure follows the check-out day; an
  # arrival whose day moves is cancelled (its flight and time no longer fit; the homestay re-books it by hand).
  after_update { transfers.pending.update_all(status: "cancelled", updated_at: Time.current) if saved_change_to_status?(to: "cancelled") }
  after_update { transfers.cancelled.update_all(status: "pending", updated_at: Time.current) if saved_change_to_status?(from: "cancelled", to: "confirmed") }
  after_update { transfers.pending.arrival.update_all(status: "cancelled", updated_at: Time.current) if saved_change_to_start_date? }
  after_update { transfers.pending.departure.update_all(date: end_date, updated_at: Time.current) if saved_change_to_end_date? }
  after_update { Notification.booking("ota_removed", self, guest_name.presence || "Khách #{Notification.dates(self)}") if saved_change_to_removed_from_feed_at? && removed_from_feed_at }
  after_destroy { Notification.booking("ota_delete", self) }

  # The quote: the room's prices when the booking was made. A later room price change (or a room move) keeps it.
  vnd_price :price, :weekend_price
  # Đã cọc on the new-booking form: saved as the first payment (#139).
  attribute :deposit, :integer
  attribute :deposit_method, :string, default: "cash"
  vnd_price :deposit
  validates :deposit_method, inclusion: { in: Payment::METHODS.keys }, if: :deposit
  validate -> { errors.add(:deposit, "không được lớn hơn tiền phòng (#{VndPrice.format(room_total)})") if deposit && room_total && deposit > room_total }, on: :create
  after_create { payments.create!(amount: deposit, payment_method: deposit_method, note: "Cọc", user: Current.user) if deposit&.positive? }
  before_create { self.price, self.weekend_price = room.price, room.weekend_price if price.nil? && room }
  # Booking code DP-0142 (#124): next number of the homestay, manual and iCal alike. Kept on a room move (same homestay).
  before_create { self.number = room.place.next_booking_number! if room }
  # Giá theo mùa (#163): each night keeps the season % it was booked at; Ở dài ngày is the homestay's setting at booking time.
  before_save :snapshot_season_percents, if: -> { start_date && end_date && (new_record? || will_save_change_to_start_date? || will_save_change_to_end_date?) }
  before_create { self.long_stay = room.place.long_stay if room }
  LONG_STAY_NIGHTS = 7
  LONG_STAY_PERCENT = 10

  # Blank form fields stay nil, so saving the form unchanged logs no "— → —" change.
  normalizes :guest_name, :guest_phone, :note, with: ->(value) { value.strip.presence }

  # Guests arriving after midnight still count as the previous day's arrivals until this hour (Huế time),
  # like a hotel's night audit: they can be checked in and stay in Hôm nay.
  LATE_ARRIVAL_UNTIL = 6

  # No Giữ chỗ (#127): a booking is confirmed or cancelled; payments say whether money came in.
  enum :status, { confirmed: "confirmed", cancelled: "cancelled" }, validate: true
  enum :source, { manual: "manual", ical: "ical" }, validate: true
  # Status changes go through these events, so side effects (notifications, tracking) hang off them.
  # The iCal sync writes status directly: its bookings are created confirmed and never change status.
  include AASM
  aasm column: :status, enum: true, whiny_transitions: false, whiny_persistence: false do
    state :confirmed, initial: true
    state :cancelled

    event(:cancel) { transitions from: :confirmed, to: :cancelled }
    event(:reopen) { transitions from: :cancelled, to: :confirmed }
  end

  # Huỷ đặt phòng asks why (#123): a preset, or the text typed under Khác (cancel_reason "other").
  CANCEL_REASONS = [ "Khách huỷ", "Không đến", "Đặt nhầm" ].freeze
  attr_accessor :cancel_reason_other
  normalizes :cancel_reason, with: ->(value) { value.strip.presence }
  before_validation { self.cancel_reason = cancel_reason_other if cancel_reason == "other" }
  before_save { self.cancel_reason = nil if confirmed? }
  validates :cancel_reason, presence: true, length: { maximum: 200 }, if: -> { persisted? && manual? && cancelled? && will_save_change_to_status? }

  validates :start_date, presence: true
  validates :end_date, presence: true, comparison: { greater_than: :start_date, message: "phải sau ngày nhận phòng (ít nhất 1 đêm)" }, if: :start_date
  # iCal bookings skip this: the OTA already sold those nights, so an overlap is shown as a conflict instead.
  validate :room_is_free, if: -> { manual? && confirmed? && room && start_date && end_date }
  # Only when the stay is new or moves: an existing booking caught by a later Bảo trì shows as a calendar conflict instead.
  validate :room_not_in_maintenance, if: -> { manual? && confirmed? && room && start_date && end_date &&
    (new_record? || will_save_change_to_start_date? || will_save_change_to_end_date? || will_save_change_to_room_id? || will_save_change_to_status?) }
  validate :guests_fit_room, if: -> { guests && room }
  # Giảm giá (#140): an amount off the room, with a reason; set by Booking#apply_discount.
  vnd_price :discount
  normalizes :discount_reason, with: ->(value) { value.squish.presence }
  validates :discount_reason, presence: true, length: { maximum: 200 }, if: -> { discount&.positive? }
  validate :discount_within_room, if: -> { discount.is_a?(Integer) && discount.positive? && will_save_change_to_discount? }
  before_save { self.discount, self.discount_reason = nil, nil unless discount&.positive? }
  # Staff may take at most this share off the room (owners: up to the whole room).
  STAFF_DISCOUNT_PERCENT = 10
  attr_accessor :discount_cap
  validates :guest_name, length: { maximum: 100 }
  # Đặt phòng mới in the PWA (#232) needs who to call; the Mini App still allows neither. save(context: %i[create desk]).
  validates :guest_name, :guest_phone, presence: true, on: :desk
  # Kept as typed (foreign guests: "+82 10 1234 5678"), but it must be dialable for the Gọi button.
  validate -> { errors.add(:guest_phone, "không hợp lệ: cần 8–15 chữ số") unless guest_phone.match?(/\A\+?[\d\s.\-()]+\z/) && guest_phone.count("0-9").between?(8, 15) },
    if: :guest_phone
  validate :not_cancelled_after_check_in, if: -> { cancelled? && checked_in_at }

  # Confirmed stays occupy the room from start_date up to, not including, end_date —
  # or, once checked out, up to the check-out day: the remaining nights are free to sell.
  # A guest still in the room after the departure day (Quá hạn, not checked out) keeps occupying it through today;
  # on the departure day itself the room stays sellable for tonight.
  scope :blocking, -> { confirmed }
  scope :blocking_on, ->(date) { occupying(date, date.next_day) }
  # Bookings whose dates touch any night in from...to (to exclusive), checked out or not.
  scope :overlapping, ->(from, to) { where(start_date: ...to, end_date: from.next_day..) }
  scope :in_house, -> { where.not(checked_in_at: nil).where(checked_out_at: nil) }
  # Blocking bookings still holding a night in from...to (see occupied_until).
  scope :occupying, ->(from, to) {
    stays = blocking.where(start_date: ...to).where("checked_out_at IS NULL OR checked_out_at >= ?", from.next_day.beginning_of_day)
    dated = stays.where(end_date: from.next_day..)
    from <= Date.current ? dated.or(stays.in_house.where(end_date: ...Date.current)) : dated
  }
  scope :not_checked_in, -> { where(checked_in_at: nil) }

  # Trang đặt phòng riêng (#172): an online booking with a deposit to pay is held until hold_expires_at. It blocks the
  # room like any booking; money in (Payment) or a check-in ends the hold, otherwise expire_holds cancels it.
  HOLD_EXPIRED_REASON = "Hết hạn giữ chỗ"
  scope :held, -> { confirmed.where.not(hold_expires_at: nil) }

  def self.expire_holds
    held.where(hold_expires_at: ..Time.current).includes(:payments).find_each do |booking|
      next booking.update_columns(hold_expires_at: nil) if booking.payments.any?(&:payment?) || booking.checked_in_at
      booking.cancel_reason = HOLD_EXPIRED_REASON
      booking.cancel!
    end
  end

  def held? = confirmed? && hold_expires_at.present?

  # The deposit an online guest is asked for: the homestay's Cọc trước % (or the one picked on accept, #282) of the bill,
  # rounded up to 1.000 ₫.
  def site_deposit(percent = room.place.site_deposit_percent)
    total && percent.positive? ? (total * percent / 100r).ceil(-3) : 0
  end

  # The last night this booking holds is the one before this date.
  def occupied_until
    if checked_out_at then [ end_date, checked_out_at.to_date ].min
    elsif checked_in_at && end_date < Date.current then Date.current.next_day
    else end_date
    end
  end
  # How the calendar, Hôm nay and messages name a booking.
  def guest_phone_dial = guest_phone&.gsub(/[^\d+]/, "")
  def code = number && format("DP-%04d", number)
  def label = guest_name.presence || note.presence || (ical? ? calendar_feed&.provider_label || "iCal" : "Khách")
  def overlaps?(other) = start_date < other.occupied_until && other.start_date < occupied_until
  # One night's price: Friday and Saturday nights use the weekend price, plus the night's season % and minus Ở dài ngày
  # (#163), rounded to 1.000 ₫. Unquoted bookings (the room had no price then) use the room's current prices; nil = unpriced.
  def price_on(date)
    weekday, weekend = price ? [ price, weekend_price ] : [ room.price, room.weekend_price ]
    base = (weekend if date.friday? || date.saturday?) || weekday
    season, long_stay = season_percent_on(date), long_stay_applies? ? LONG_STAY_PERCENT : 0
    return base if base.nil? || (season.zero? && long_stay.zero?)
    Rational(base * (100 + season) * (100 - long_stay), 10_000).round(-3)
  end

  # A night's season % is fixed when the night is first booked (season_percents keeps the non-zero ones), so a season
  # added or changed later leaves booked nights alone; nights booked before any season stay at 0.
  def season_percent_on(date)
    season_percents.to_h[date.iso8601] || (booked_before?(date) ? 0 : room&.place&.season_percent_on(date).to_i)
  end

  def long_stay_applies? = (new_record? ? room&.place&.long_stay : long_stay) && start_date && end_date && end_date - start_date >= LONG_STAY_NIGHTS
  # Thanh toán (#139): every booked night at its price; nil while a night has no price.
  def room_total
    return unless room && start_date && end_date
    prices = (start_date...end_date).map { price_on(it) }
    prices.sum unless prices.include?(nil)
  end

  # The bill (#140): room + services − Giảm giá.
  def total = room_total && room_total + charges.sum(&:amount) - discount.to_i

  # Giảm giá typed as an amount ("50k") or a share of the room ("10%").
  def discount_input=(value)
    value = value.to_s.strip
    percent = value[/\A(\d+(?:[.,]\d+)?)\s*%\z/, 1]
    self.discount = percent && room_total ? (room_total * BigDecimal(percent.tr(",", ".")) / 100).round : value.presence
  end

  # Saved payments minus refunds. OTA bookings are paid on the OTA: nothing is due here.
  def paid = payments.reject(&:new_record?).sum(&:signed_amount)
  def due = (total - paid if manual? && total)

  # Lịch sử on the booking page: its own changes plus its payments and services (create / destroy only, so
  # booking_id is in object_changes on create and in object on destroy).
  def history
    PaperTrail::Version.where(place_id: room.place_id).where(<<~SQL, id:).order(id: :desc)
      (item_type = 'Booking' AND item_id = :id) OR (item_type IN ('Payment', 'BookingCharge')
        AND COALESCE(json_extract(object_changes, '$.booking_id[1]'), json_extract(object, '$.booking_id')) = :id)
    SQL
  end

  # Chưa cọc: a direct booking not yet checked in with nothing paid (the calendar's amber bar, like the Zalo app).
  def awaiting_deposit? = manual? && !checked_in_at && !paid.positive?
  # Holds a night the room is under Bảo trì (today through maintenance_until).
  def in_maintenance? = room.maintenance? && start_date <= room.maintenance_until && occupied_until > Date.current
  def early_check_in? = !checked_in_at && start_date > Date.current

  # What the booking form's availability line shows: the date and overlap messages this stay would get in its
  # room, from the same validations as saving. [] = free.
  def date_problems
    probe = Booking.new(room:, start_date:, end_date:, id:)
    probe.validate
    %i[start_date end_date].flat_map { probe.errors.full_messages_for(it) } + probe.errors[:base]
  end

  # The day whose arrivals are still expected: yesterday until LATE_ARRIVAL_UNTIL, then today.
  # Tìm đặt phòng (#143): the name with or without diacritics ("mai" finds "Chị Mái"), the phone in any format,
  # or the code ("DP-0004", "dp4", "0004"). Matched in Ruby: SQLite can't fold Vietnamese letters.
  def self.search(query)
    text = search_fold(query)
    digits = search_digits(query)
    number = query[/\A\s*(?:dp)?[\s-]*(\d{1,6})\s*\z/i, 1]&.to_i
    ids = pluck(:id, :guest_name, :guest_phone, :number).filter_map do |id, name, phone, code|
      id if (text.size >= 2 && name && search_fold(name).include?(text)) ||
        (digits.size >= 3 && phone && search_digits(phone).include?(digits)) || (number && code == number)
    end
    where(id: ids)
  end

  SEARCH_LIMIT = 30

  # What Tìm đặt phòng searches for: the typed text squished, at most 50 characters.
  def self.search_query(text) = text.to_s.squish.first(50)

  # Tìm đặt phòng's sections (#143): guests in, bookings still to come, and the rest newest first (at most `limit`).
  # A blank query finds nothing.
  def self.search_sections(query, limit: SEARCH_LIMIT)
    query = search_query(query)
    return { in_house: [], upcoming: [], past: [] } if query.empty?
    results = search(query).to_a
    in_house = results.select(&:can_check_out?).sort_by(&:end_date)
    upcoming = results.select { it.confirmed? && !it.checked_in_at && it.end_date > Date.current }.sort_by(&:start_date)
    past = (results - in_house - upcoming).sort_by { [ -it.start_date.jd, -it.id ] }.first(limit)
    { in_house:, upcoming:, past: }
  end

  def self.search_fold(text) = I18n.transliterate(text.to_s).downcase.squish
  # "+84 905 123 456" → "0905123456"
  def self.search_digits(text) = text.to_s.gsub(/\D/, "").sub(/\A84(?=\d{9}\z)/, "0")

  def self.arrival_date = (Time.current - LATE_ARRIVAL_UNTIL.hours).to_date

  def can_check_in? = check_in_refusal.nil?
  def can_check_out? = checked_in_at.present? && checked_out_at.nil?
  def can_no_show? = no_show_refusal.nil?
  def can_move_to?(other_room) = move_refusal(other_room).nil?
  def can_undo_check_in? = undo_check_in_refusal.nil?
  def can_undo_check_out? = undo_check_out_refusal.nil?

  # Saves attributes, moving to attributes[:status] through its event. Returns false with the reason in errors[:base].
  def update_with_status(attributes)
    attributes = attributes.to_h.symbolize_keys
    to = attributes.delete(:status).presence&.to_sym
    assign_attributes(attributes)
    return save if to.nil? || to == aasm.current_state
    event = aasm.events(permitted: true).find { it.transitions_to_state?(to) }
    event ? aasm.fire!(event.name, to) : refuse("Không chuyển được sang trạng thái này")
  end

  # The booking form's save (#139): cancelling with money paid refunds all of it as #refund when refund_method is
  # given (owners only, the controller decides); without, it is kept. A checked-out stay is history: refused (the
  # iCal sync writes directly, so it still updates one).
  def update_and_refund(attributes, refund_method)
    return refuse("Khách đã trả phòng, không sửa được đặt phòng.") if checked_out_at
    transaction do
      next false unless update_with_status(attributes)
      @refund = payments.create!(kind: "refund", amount: paid, payment_method: refund_method, note: "Hoàn cọc", user: Current.user) if refund_method && cancelled? && paid.positive?
      true
    end
  end

  attr_reader :refund, :collected, :owed

  # Thu X và nhận phòng (#149): with collect, what is due is paid in cash in the same transaction as the check-in /
  # check-out in the block (#collected); without, it stays owed (#owed). Returns the block's result.
  def collecting_due(collect)
    amount = due if due&.positive?
    @collected, @owed = collect ? [ amount, nil ] : [ nil, amount ]
    transaction do
      payments.create!(amount: collected, payment_method: "cash", user: Current.user) if collected
      yield || raise(ActiveRecord::Rollback)
    end || false
  end

  # Giảm giá (#140): only these two fields are checked, so a stay already in conflict can still get a discount.
  # cap: STAFF_DISCOUNT_PERCENT for staff. Returns false with the reasons in errors[:discount] / errors[:discount_reason].
  def apply_discount(input, reason, cap: nil)
    self.discount_input = input
    self.discount_reason = reason
    self.discount_cap = cap
    validate
    (errors.attribute_names - %i[discount discount_reason]).each { errors.delete(it) }
    errors.empty? && save!(validate: false)
  end

  # The guest arrived. Returns false with the reason in errors[:base].
  # Records a fact, so it skips validations: a guest at the desk is checked in even if the booking conflicts
  # with an OTA booking or exceeds a lowered max_guests (the calendar shows the conflict).
  # Arriving before start_date (Nhận phòng sớm) moves start_date to today, so the extra nights are booked;
  # that changes dates, so it is validated.
  # guests: the head count taken at the desk, required when the booking has none.
  def check_in(guests: nil)
    with_lock do
      next refuse(check_in_refusal) unless can_check_in?
      unless guests || self.guests
        errors.add(:guests, "cần nhập khi nhận phòng")
        next false
      end
      if guests
        next refuse("Số khách phải từ 1 đến #{room.max_guests}") unless guests.in?(1..room.max_guests)
        self.guests = guests
      end
      early = early_check_in?
      self.checked_in_at = Time.current
      self.hold_expires_at = nil # the guest is here: no longer held (#172)
      if early
        self.start_date = Date.current
        save
      else
        save!(validate: false)
      end
    end
  end

  # The guest left: the room needs cleaning. The remaining nights stop blocking (see occupied_until);
  # the dates stay as booked.
  # Records a fact, so it skips validations: a guest who has left must be checked out even if the booking
  # now conflicts with an OTA booking or exceeds a lowered max_guests.
  def check_out
    with_lock do
      next refuse(checked_in_at ? "Khách đã trả phòng rồi" : "Khách chưa nhận phòng") unless can_check_out?
      self.checked_out_at = Time.current
      save!(validate: false)
      room.dirty!
      true
    end
  end

  # Hoàn tác: a wrong tap on Nhận phòng / Trả phòng, put right the same day. Logged like any change.
  # An early check-in keeps its moved start_date (edit the dates if needed).
  def undo_check_in
    with_lock do
      next refuse(undo_check_in_refusal) unless can_undo_check_in?
      self.checked_in_at = nil
      save!(validate: false)
    end
  end

  # The room's housekeeping state is left alone.
  def undo_check_out
    with_lock do
      next refuse(undo_check_out_refusal) unless can_undo_check_out?
      self.checked_out_at = nil
      save!(validate: false)
    end
  end

  # Đổi phòng: an in-house guest moves to another free room of the same homestay. The whole booking moves
  # (no split stays); the old room needs cleaning.
  def move_to(other_room)
    with_lock do
      next refuse(move_refusal(other_room)) unless can_move_to?(other_room)
      old_room = room
      self.room = other_room
      save!(validate: false)
      old_room.dirty!
      true
    end
  end

  # Khai báo lưu trú done for this stay: only a reminder, it blocks nothing.
  def declare
    with_lock do
      next refuse("Khách chưa nhận phòng") unless checked_in_at
      next refuse("Đã khai báo lưu trú rồi") if declared_at
      self.declared_at = Time.current
      save!(validate: false)
    end
  end

  def needs_declaration? = can_check_out? && !declared_at
  # Still in the room after the departure day (Quá hạn): occupies it through today, see occupied_until.
  def overdue? = can_check_out? && end_date < Date.current
  # Due out today and not checked out yet.
  def departing_today? = can_check_out? && end_date == Date.current

  # The guest never came: cancel with reason Không đến. Returns false with the reason in errors[:base].
  def no_show
    with_lock do
      next refuse(no_show_refusal) unless can_no_show?
      self.cancel_reason = "Không đến"
      cancel!
    end
  end

  private
    def booked_before?(date) = persisted? && start_date_in_database && (start_date_in_database...end_date_in_database).cover?(date)

    def snapshot_season_percents
      self.season_percents = (start_date...end_date).to_h { [ it.iso8601, season_percent_on(it) ] }.reject { |_, percent| percent.zero? }.presence
    end

    # Names the first booking in the way and the nights both want, so the owner knows what to fix.
    def room_is_free
      return if occupied_until <= start_date
      taken = room.bookings.occupying(start_date, occupied_until).where.not(id: id).includes(:calendar_feed).order(:start_date, :id).to_a
      return if taken.empty?
      other = taken.first
      first, last = [ start_date, other.start_date ].max, [ occupied_until, other.occupied_until ].min.prev_day
      nights = [ first, last ].uniq.map { it.strftime("%d/%m") }.join("–")
      more = " và #{taken.size - 1} đặt phòng khác" if taken.size > 1
      errors.add(:base, "Trùng lịch đêm #{nights} với #{other.label} (#{other.start_date.strftime("%d/%m")}–#{other.end_date.strftime("%d/%m")})#{more}. " \
        "Đổi ngày hoặc huỷ đặt phòng bị trùng.")
    end

    def room_not_in_maintenance
      return unless in_maintenance?
      errors.add(:base, "Phòng bảo trì đến #{room.maintenance_until.strftime("%d/%m")} (#{room.maintenance_reason}). " \
        "Chọn ngày từ #{room.maintenance_until.next_day.strftime("%d/%m")} hoặc phòng khác.")
    end

    def discount_within_room
      return errors.add(:discount, "cần có giá phòng trước") unless room_total
      limit = discount_cap ? room_total * discount_cap / 100 : room_total
      return if discount <= limit
      errors.add(:discount, discount_cap ? "nhân viên giảm tối đa #{discount_cap}% tiền phòng (#{VndPrice.format(limit)})" :
        "không được lớn hơn tiền phòng (#{VndPrice.format(limit)})")
    end

    def guests_fit_room
      errors.add(:guests, "phải từ 1 đến #{room.max_guests}") unless guests.in?(1..room.max_guests)
    end

    def not_cancelled_after_check_in
      errors.add(:base, "Khách đã nhận phòng, không huỷ được")
    end

    def check_in_refusal
      if cancelled? then "Đặt phòng đã huỷ"
      elsif checked_in_at then "Khách đã nhận phòng rồi"
      elsif Booking.arrival_date >= end_date then "Đặt phòng đã kết thúc"
      elsif room.bookings.in_house.where.not(id: id).exists? then "Phòng đang có khách chưa trả phòng"
      elsif room.maintenance_on?(Date.current) then "Phòng đang bảo trì"
      elsif early_check_in? && ical? then "Đặt phòng OTA: đổi ngày trên Airbnb / Booking.com"
      elsif early_check_in? && room.bookings.occupying(Date.current, start_date).where.not(id: id).exists?
        "Phòng chưa trống từ hôm nay"
      end
    end

    def move_refusal(other_room)
      if ical? then "Đặt phòng OTA: đổi phòng trên Airbnb / Booking.com"
      elsif !can_check_out? then "Chỉ đổi phòng khi khách đang ở"
      elsif other_room == room then "Khách đang ở phòng này"
      elsif other_room.place_id != room.place_id then "Chỉ đổi được sang phòng cùng homestay"
      elsif !other_room.active? then "Phòng #{other_room.name} đang tắt"
      elsif other_room.maintenance_on?(Date.current) then "Phòng #{other_room.name} đang bảo trì"
      elsif guests && guests > other_room.max_guests then "Phòng #{other_room.name} tối đa #{other_room.max_guests} khách"
      elsif other_room.bookings.in_house.exists? || other_room.bookings.occupying(Date.current, occupied_until).exists?
        "Phòng #{other_room.name} không trống tới ngày trả phòng"
      end
    end

    def undo_check_in_refusal
      if !checked_in_at then "Khách chưa nhận phòng"
      elsif checked_out_at then "Khách đã trả phòng, hoàn tác trả phòng trước"
      elsif checked_in_at.to_date != Date.current then "Chỉ hoàn tác được trong ngày nhận phòng"
      end
    end

    # Back in the room means holding the nights it freed again, so they must still be free.
    def undo_check_out_refusal
      if !checked_out_at then "Khách chưa trả phòng"
      elsif checked_out_at.to_date != Date.current then "Chỉ hoàn tác được trong ngày trả phòng"
      elsif room.bookings.in_house.where.not(id: id).exists? then "Phòng đang có khách khác"
      elsif (upto = end_date < Date.current ? Date.current.next_day : end_date) > Date.current &&
          room.bookings.occupying(Date.current, upto).where.not(id: id).exists?
        "Đêm còn lại đã có khách khác"
      end
    end

    # iCal bookings are excluded: the sync would confirm them again, the OTA owns them.
    def no_show_refusal
      if cancelled? then "Đặt phòng đã huỷ"
      elsif checked_in_at then "Khách đã nhận phòng rồi"
      elsif ical? then "Đặt phòng OTA: huỷ trên Airbnb / Booking.com"
      elsif Booking.arrival_date <= start_date then "Chưa qua ngày nhận phòng"
      end
    end

    def refuse(reason)
      errors.add(:base, reason)
      false
    end
end
