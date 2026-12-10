# Trang đặt phòng riêng (#172), the API behind hueni.me's booking page: the homestay's offer, a guest's request, and
# the guest's status link. Never another guest's data; the request answers with the booking code, amounts and bank only.
# Approve mode (#282): the request is a BookingRequest (pending until the homestay answers); its link follows it to the booking.
class V1::BookingSiteController < V1::BaseController
  # The guest's page can carry the Wi‑Fi password and mã cửa (#326): no cache keeps it.
  before_action :no_store, only: %i[status unlock]
  rate_limit to: 60, within: 1.minute, only: %i[show status]
  # name: keeps each limit's own counter; unnamed ones in a controller share it.
  rate_limit to: 5, within: 10.minutes, only: :create, name: "book",
    with: -> { render json: { error: "rate_limited", message: "Thử lại sau ít phút." }, status: :too_many_requests }
  rate_limit to: 20, within: 10.minutes, only: :unlock, name: "unlock",
    with: -> { render json: { error: "rate_limited", message: "Thử lại sau ít phút." }, status: :too_many_requests }
  # Per link, not IP (#340): 4G and homestay Wi‑Fi share IPs. Room for hue-ni re-sending a full list (50) on open.
  rate_limit to: 150, within: 10.minutes, only: %i[add_place remove_place], name: "places", by: -> { params[:token] },
    with: -> { render json: { error: "rate_limited", message: "Thử lại sau ít phút." }, status: :too_many_requests }

  # ?from=&to= (YYYY-MM-DD): rooms (#290, #302): each shown room, free on hue-ni and its stay for those nights. room_types
  # (older hue-ni): rooms left and the cheapest stay per type, only from typed rooms.
  def show
    place = Place.find_by!(slug: params[:slug])
    return render(json: { name: place.name, open: false }) unless place.site_open
    from, to = date_param(:from), date_param(:to)
    from = to = nil unless from && to&.after?(from) && to - from <= Place::SITE_MAX_NIGHTS
    rooms = place.site_rooms.order(:name).to_a
    free = (place.site_free_rooms(rooms, from, to) if from)
    by_type = rooms.group_by(&:room_type).except(nil)
    render json: {
      name: place.name, open: true,
      deposit_percent: place.site_deposit_percent, hold_minutes: place.site_hold_minutes, cutoff_hour: place.site_cutoff_hour,
      mode: place.site_mode, reply_minutes: place.site_reply_minutes,
      check_in: place.check_in_time, check_out: place.check_out_time, rules: place.house_rules,
      room_types: by_type.map do |type, typed|
        { key: type, label: Room::ROOM_TYPES[type], max_guests: typed.map(&:max_guests).max,
          left: (place.site_rooms_left(typed, from, to) if from),
          total: free&.select { it.room_type == type }&.filter_map { Booking.new(room: it, start_date: from, end_date: to).room_total }&.min }
      end,
      transfer: ({ available: true, airport: Place::TRANSFER_AIRPORT, price: place.transfer_price } if place.transfer_partner),
      rooms: rooms.map do |room|
        { id: room.id, name: room.name, room_type: room.room_type, max_guests: room.max_guests,
          free: (free.include?(room) if from),
          total: (Booking.new(room:, start_date: from, end_date: to).room_total if from) }
      end
    }
  end

  # { booking: { room_id, start_date, end_date, guests, guest_name, guest_phone, note, transfer: { arrival: { time, flight }, departure } } }; neither room_id nor room_type
  # (#302) = any free room. room_type (older hue-ni) limits it to that type. website is a honeypot.
  def create
    place = Place.find_by!(slug: params[:slug])
    transfer = params.dig(:booking, :transfer)
    return render(json: { error: "invalid", message: "Thông tin đưa đón không hợp lệ.", errors: {} }, status: :unprocessable_entity) if transfer.present? && !transfer.respond_to?(:permitted?)
    attrs = params.expect(booking: [ *%i[room_type room_id start_date end_date guests guest_name guest_phone note website], { transfer: [ :departure, { arrival: %i[time flight] } ] } ])
    return render(json: { error: "invalid", message: "Không gửi được.", errors: {} }, status: :unprocessable_entity) if attrs[:website].present?
    made = PaperTrail.request(whodunnit: Activity::SITE) { place.book_online(**attrs.except(:website).to_h.symbolize_keys) }
    if made.persisted?
      render json: status_json(made, money: true).merge(token: made.signed_id(purpose: :booking_site, expires_in: 90.days)), status: :created
    else
      render json: { error: "invalid", message: made.errors.full_messages.to_sentence, errors: made.errors.to_hash(true) }, status: :unprocessable_entity
    end
  end

  # The guest's link: pending / declined / expired (a request), held (with the bank to pay) / confirmed / cancelled.
  # Booking links (#325) add the stay's phase; an older token also gets the portal_token to keep instead.
  def status
    made, legacy = Booking.find_by_portal_token(params[:token])
    raise ActiveRecord::RecordNotFound unless made
    # Khách đã mở (#332): the first open by the current link, not an older one. Can't tell the guest from the desk
    # opening it or scanning its own QR. One write, then reads only.
    made.portal_opened! if made.is_a?(Booking) && !legacy
    json = status_json(made)
    json[:portal_token] = made.portal_token if legacy && json[:phase] != "closed" && made.portal_token
    json[:private] = private_json(made) if made.is_a?(Booking) && json[:phase] != "closed" && made.portal_unlocked?(request.headers["X-Booking-Unlock"])
    render json:
  end

  # { last4 } of the booking phone opens the name, money, Wi‑Fi and mã cửa (#326).
  def unlock
    made, = Booking.find_by_portal_token(params[:token])
    raise ActiveRecord::RecordNotFound unless made.is_a?(Booking) && made.guest_phone && made.phase != "closed"
    # Not counted as a try: junk must not lock the real guest out.
    return render(json: { error: "invalid", message: "Nhập 4 số cuối điện thoại." }, status: :unprocessable_entity) unless params[:last4].to_s.match?(/\A\d{4}\z/)
    case made.try_portal_pin(params[:last4])
    when :ok then render json: { unlock: made.portal_unlock, expires_at: made.closes_on.in_time_zone, private: private_json(made) }
    when :wrong then render json: { error: "wrong_pin", left: made.portal_tries_left }, status: :unprocessable_entity
    else render json: { error: "locked", until: made.portal_locked_until }, status: :too_many_requests
    end
  end

  # Nơi đã lưu (#338): { place_id } adds a hue-ni place, DELETE …/places/:place_id removes it; both answer the list.
  # The link alone is enough, older links too (like unlock): place ids are not personal data.
  def add_place
    unless params[:place_id].is_a?(String) && params[:place_id].match?(BookingPlace::ID)
      return render(json: { error: "invalid_place", message: "Địa điểm không hợp lệ." }, status: :unprocessable_entity)
    end
    change_places { it.save_portal_place(params[:place_id]) }
  end

  # Any saved id can go, even one a later rule would refuse.
  def remove_place = change_places { it.saved_places.where(place_id: params[:place_id]).delete_all }

  private
    def change_places
      made, = Booking.find_by_portal_token(params[:token])
      raise ActiveRecord::RecordNotFound unless made
      unless made.is_a?(Booking) && made.portal_places_editable?
        return render(json: { error: "not_editable", message: "Không còn sửa được danh sách này." }, status: :unprocessable_entity)
      end
      if yield(made) == :too_many
        return render(json: { error: "too_many", message: "Lưu tối đa #{BookingPlace::LIMIT} địa điểm." }, status: :unprocessable_entity)
      end
      render json: { places: made.portal_places_json }
    end

    # money: the request's own answer keeps its amounts (the guest just saw them). Otherwise the link alone shows money
    # only while held (#330): once confirmed or cancelled it is the unlocked block's.
    def status_json(made, money: false)
      return request_json(made) if made.is_a?(BookingRequest)
      booking, place = made, made.room.place
      phase = booking.phase
      return { homestay: place.name, start_date: booking.start_date, end_date: booking.end_date, phase: } if phase == "closed"
      # Accepted from a request (#282): its code, and the deposit at the % picked on accept.
      request = BookingRequest.find_by(booking_id: booking.id)
      json = {
        code: booking.code, status: booking.cancelled? ? "cancelled" : booking.held? ? "held" : "confirmed",
        hold_expires_at: booking.hold_expires_at, homestay: place.name,
        start_date: booking.start_date, end_date: booking.end_date, room_type: booking.room.room_type_label, room: booking.room.name, guests: booking.guests,
        total: booking.total, deposit: request ? booking.site_deposit(request.deposit_percent) : booking.site_deposit, paid: booking.paid,
        bank: (bank_json(booking) if booking.held?),
        phone: (place.phone if place.site_show_phone), transfers: transfers_json(booking.transfers),
        slug: place.slug, phase:, closes_on: booking.closes_on,
        check_in: place.check_in_time, check_out: place.check_out_time, rules: place.house_rules, arrival_note: place.arrival_note,
        cancelled_at: booking.cancelled_at, cancel_reason: cancel_label(booking), cancel_policy: Place::CANCEL_POLICIES[place.cancel_policy].first,
        changes: booking.portal_changes,
        # Never the value: that is private_json's.
        door_code_available: booking.room.door_code.present?
      }.merge(request ? { request: request.code } : {}, booking.cancelled? ? {} : { places: booking.portal_places_json })
      return json if money || booking.held?
      json.except(:total, :deposit, :paid).merge(transfers: json[:transfers].map { it.except(:price) })
    end

    def private_json(booking)
      room = booking.room
      due = (booking.due unless booking.cancelled?)
      json = { guest_name: booking.guest_name, total: booking.total, paid: booking.paid, due:,
        bank: (bank_json(booking) if due&.positive?), transfers: transfers_json(booking.transfers) }
      return json unless booking.portal_door_open?
      json.merge(wifi: ({ name: room.wifi_name, password: room.wifi_password } if room.wifi_name || room.wifi_password), door_code: room.door_code)
    end

    def bank_json(booking)
      place = booking.room.place
      { name: place.bank_name, account: place.bank_account, holder: place.bank_holder, content: booking.code.delete("-") } if place.bank?
    end

    # Text typed under Khác is the homestay's own note (it may name people): the guest reads only the preset reasons.
    def cancel_label(booking)
      return unless booking.cancelled? && booking.cancel_reason
      booking.cancel_reason.in?([ *Booking::CANCEL_REASONS, Booking::HOLD_EXPIRED_REASON ]) ? booking.cancel_reason : "Khác"
    end

    # What the guest sees of a leg: never the driver.
    def transfers_json(transfers)
      transfers.order(:kind, :id).map { { kind: it.kind, date: it.date, time: it.pickup_time, flight: it.flight, price: it.price, status: it.status } }
    end

    def request_json(request)
      return status_json(request.booking) if request.accepted?
      {
        code: request.code, status: request.site_status, reply_by: request.reply_by, homestay: request.place.name,
        start_date: request.start_date, end_date: request.end_date, room_type: Room::ROOM_TYPES[request.room_type || request.room&.room_type], room: request.room&.name, guests: request.guests,
        reason: (BookingRequest::DECLINE_REASONS[request.decline_reason] if request.declined?),
        suggested: ({ start_date: request.suggested_start_date, end_date: request.suggested_end_date } if request.suggested_start_date),
        transfers: transfers_json(request.transfers)
      }
    end

    def date_param(name) = Date.iso8601(params[name].to_s) rescue nil
end
