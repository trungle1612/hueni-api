module PmsHelper
  # "T4 21/10/2026", as in the design's top bar.
  def pms_day(date) = "#{%w[CN T2 T3 T4 T5 T6 T7][date.wday]} #{date.strftime("%d/%m/%Y")}"

  # A member's role in the PWA's words (Thêm, Nhân viên).
  def pms_role(role) = { "owner" => "Chủ cơ sở", "staff" => "Lễ tân" }[role]

  # "hôm nay 15:02", "hôm qua 23:10", "21/10 15:02": when someone last did something (Nhân viên, Nhật ký).
  def pms_when(time)
    day = { Date.current => "hôm nay", Date.yesterday => "hôm qua" }.fetch(time.to_date) { time.strftime("%d/%m") }
    "#{day} #{time.strftime("%H:%M")}"
  end

  # "600.000đ", as in the design.
  def pms_money(amount) = "#{number_with_delimiter(amount, delimiter: ".")}đ"

  # A form field the model refused: red input, the message under it (aria via ApplicationHelper#field_aria).
  def pms_input_class(model, attribute) = class_names("pms-input", "pms-input-error": model.errors.include?(attribute))

  def pms_field_error(model, attribute)
    return unless model.errors.include?(attribute)
    tag.p model.errors.full_messages_for(attribute).to_sentence, id: "#{attribute}_error", class: "text-[13px] font-semibold text-pms-danger"
  end

  # A VND text field: shows 500.000 and formats as you type (money_controller.js); after an error, what was typed.
  # value: overrides the model's (e.g. Thu tiền prefilled with what is due); data: action is added after money#format.
  def pms_money_field(form, attribute, value: :model, data: {}, aria: {}, **options)
    model = form.object
    value = model.errors.include?(attribute) ? model.public_send(:"#{attribute}_before_type_cast") : model.public_send(attribute) if value == :model
    value = number_with_delimiter(value, delimiter: ".") if value.is_a?(Integer)
    form.text_field attribute, value:, inputmode: "numeric", autocomplete: "off", class: pms_input_class(model, attribute), aria: field_aria(model, attribute).compact.merge(aria),
      data: { **data, controller: "money", action: [ "input->money#format", data[:action] ].compact.join(" ") }, **options
  end

  # "T4 21/10", as in Chi tiết đặt phòng.
  def pms_short_day(date) = "#{%w[CN T2 T3 T4 T5 T6 T7][date.wday]} #{date.strftime("%d/%m")}"

  # Chi tiết đặt phòng's chip: [tone, chip, note] as in the design.
  def pms_booking_state(booking)
    if booking.cancelled? then [ :danger, "Đã huỷ", booking.cancel_reason || "Phòng #{booking.room.name} đã trống lại" ]
    elsif booking.checked_out_at then [ :out, "Đã trả phòng", "Trả lúc #{booking.checked_out_at.strftime("%H:%M %d/%m")}" ]
    elsif booking.overdue? then [ :warn, "Quá hạn trả phòng", "Trả phòng #{pms_short_day(booking.end_date)}" ]
    elsif booking.checked_in_at then [ :in, "Đang ở", "Trả phòng #{pms_short_day(booking.end_date)}" ]
    elsif booking.start_date <= Booking.arrival_date then [ :ok, "Sắp đến", booking.start_date == Date.current ? "Đến hôm nay" : "Trễ từ #{pms_short_day(booking.start_date)}" ]
    else [ :ok, "Sắp đến", "Đến #{pms_short_day(booking.start_date)}" ]
    end
  end

  # Phòng's filter for a RoomDay (#233): co-khach / can-don / san-sang / bao-tri; nil for a room not taking guests.
  def pms_room_filter(day)
    case day.state
    when :off then nil
    when :occupied, :leaving then "co-khach"
    when :maintenance then "bao-tri"
    else day.room.dirty? ? "can-don" : "san-sang"
    end
  end

  # A Phòng row: [tone, badge, title, line] as in the design.
  def pms_room_row(day)
    room, booking, upcoming = day.room, day.booking, day.next_booking
    arrival = (booking if day.state == :arriving) || upcoming
    expected = arrival && "#{arrival.label} đến #{arrival.start_date == Date.current ? "hôm nay" : arrival.start_date.strftime("%d/%m")}"
    case pms_room_filter(day)
    when "co-khach"
      due = booking.due if booking.due&.positive?
      leave = booking.end_date <= Date.current ? "Trả phòng hôm nay" : "Đến #{booking.end_date.strftime("%d/%m")}"
      leave = "Quá hạn trả phòng" if booking.overdue?
      [ :ok, "Có khách", booking.label, [ leave, ("còn thu #{pms_money(due)}" if due) ].compact.join(" · ") ]
    when "bao-tri" then [ :maint, "Bảo trì", "Bảo trì", "#{room.maintenance_reason} · đến #{room.maintenance_until.strftime("%d/%m")}" ]
    when "can-don" then [ :warn, "Cần dọn", "Cần dọn", expected || "Chưa có khách đặt" ]
    when "san-sang" then [ :pos, "Sẵn sàng", "Trống", expected || "Chưa có khách đặt" ]
    else [ :out, "Tạm ngưng", "Tạm ngưng", "Không nhận đặt phòng mới" ]
    end
  end

  # "22 – 25/10", or "30/10 – 03/11" across months.
  def pms_range(from, to)
    "#{from.strftime(from.month == to.month ? "%d" : "%d/%m")} – #{to.strftime("%d/%m")}"
  end

  # Lịch phòng bar: [tone, status] as in the design. Tones: in / ok / warn / out (dashed) / maint.
  def pms_bar_state(booking)
    if booking.overdue? then [ :out, "Quá hạn trả phòng" ]
    elsif booking.departing_today? then [ :out, "Trả hôm nay" ]
    elsif booking.checked_in_at && !booking.checked_out_at then [ :in, "Đang ở" ]
    elsif booking.checked_out_at then [ :ok, "Đã trả phòng" ]
    elsif booking.awaiting_deposit? then [ :warn, "Chưa cọc" ]
    elsif booking.ical? || booking.due&.zero? then [ :ok, "Đã thanh toán" ]
    else [ :ok, "Đã cọc" ]
    end
  end

  # Grid placement of a Lịch phòng bar from `from` to the morning of `to` within days (a 7-day range): a stay starts
  # mid-cell (afternoon check-in) and ends mid-cell (morning check-out); cont = it began before the week or fills the day.
  def pms_bar_style(days, from, to, cont: false)
    start = [ (from - days.begin).to_i, 0 ].max
    finish = (to - days.begin).to_i
    cont ||= from < days.begin
    half = finish < days.count
    cover = half ? finish - start + 1 : days.count - start
    "grid-column: #{start + 2} / span #{cover}; margin-left: #{cont ? "1px" : "#{50.0 / cover}%"}; margin-right: #{half ? "#{50.0 / cover}%" : "1px"}"
  end

  # Báo cáo's chart values in triệu đồng: 2.650.000 → "2,65", 28.470.000 → "28,5".
  def pms_million(amount) = number_with_precision(amount / 1e6, precision: amount >= 10_000_000 ? 1 : 2, strip_insignificant_zeros: true, separator: ",")

  # "15 – 21/10/2026", or "28/9 – 4/10/2026" across months.
  def pms_report_range(report)
    "#{report.first.strftime(report.first.month == report.last.month ? "%-d" : "%-d/%-m")} – #{report.last.strftime("%-d/%-m/%Y")}"
  end

  # Second line of a Công nợ chưa thu row: [text, late] as in the design; late = the guest left (or should have) before today.
  def pms_debt_line(booking)
    out = booking.checked_out_at ? booking.occupied_until : booking.end_date
    late = (Date.current - out).to_i
    on = ->(date) { date == Date.current ? "hôm nay" : date.strftime("%d/%m") }
    return [ "Quá hạn #{late} ngày · trả phòng #{out.strftime("%d/%m")}", true ] if late.positive?
    return [ "Chưa thu · đã trả phòng hôm nay", false ] if booking.checked_out_at
    paid = (" · đã cọc #{pms_money(booking.paid)}" if booking.paid.positive?)
    [ booking.checked_in_at ? "Thu khi trả phòng #{on[booking.end_date]}#{paid}" : "Thu khi nhận phòng #{on[booking.start_date]}#{paid}", false ]
  end

  # Second line of a Hôm nay row: "2 đêm · 2 khách · Airbnb · chưa cọc".
  def pms_stay_meta(booking, departing: false)
    late = (Booking.arrival_date - booking.start_date).to_i
    [
      departing ? "Đến #{booking.start_date.strftime("%d/%m")}" : "#{(booking.end_date - booking.start_date).to_i} đêm",
      ("#{booking.guests} khách" if booking.guests),
      (booking.calendar_feed&.provider_label if booking.ical?),
      ("chưa cọc" if booking.awaiting_deposit?),
      ("trễ #{late} ngày" if !booking.checked_in_at && late.positive?),
      ("quá hạn #{(Date.current - booking.end_date).to_i} ngày" if booking.overdue?),
      ("OTA đã huỷ" if booking.removed_from_feed_at)
    ].compact.join(" · ")
  end

  # 0.527 → "53%"; nil → "—"
  def percent(value) = value ? "#{(value * 100).round}%" : "—"

  # 15.5 → "15,5", 15.0 → "15"; nil stays blank.
  def commission(value) = value && number_with_precision(value, precision: 1, strip_insignificant_zeros: true, separator: ",")

  # Lịch phòng: [[booking, lane], ...], each booking in the first lane free by its start date, so overlaps stack.
  def timeline_lanes(bookings)
    lane_ends = []
    bookings.sort_by(&:start_date).map do |booking|
      lane = lane_ends.index { it <= booking.start_date } || lane_ends.size
      lane_ends[lane] = booking_bar_end(booking)
      [ booking, lane ]
    end
  end

  # A checked-out bar keeps its booked dates; an overdue one grows through today.
  def booking_bar_end(booking) = booking.overdue? ? booking.occupied_until : booking.end_date

  # Mã QR (#332) as an SVG: one path of the dark runs per row, inside the 4-module quiet zone scanners need.
  def pms_qr(text, label:)
    modules = RQRCodeCore::QRCode.new(text, level: :m).modules
    runs = modules.each_with_index.flat_map do |row, y|
      row.each_index.slice_when { |a, b| row[a] != row[b] }.filter_map { "M#{it.first + 4} #{y + 4}h#{it.size}v1h-#{it.size}z" if row[it.first] }
    end
    size = modules.size + 8
    tag.svg(tag.path(d: runs.join), viewBox: "0 0 #{size} #{size}", role: "img", aria: { label: }, "shape-rendering": "crispEdges", class: "block size-40 shrink-0 bg-white")
  end
end
