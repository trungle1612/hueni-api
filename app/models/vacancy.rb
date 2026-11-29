# Free rooms per place for a stay (#311): rooms free on every night from...to (Huế calendar days) that fit the guests,
# { "place-slug" => { left:, max_guests:, online:, price_from:, reply_minutes:, transfer: } }. online = the booking site
# is open and still takes this stay (tonight past its cutoff hour → not): then only the rooms hue-ni sells count, as the
# booking page counts them (Place#site_free_rooms, pending requests included). Places with no active rooms are omitted.
module Vacancy
  NEXT_DAYS = 7

  # Today's vacancy for the public API. Busted by Place/Room/Booking commits; bulk writes must call bust.
  def self.cached
    Rails.cache.fetch(cache_key, expires_in: 5.minutes) { response(Date.current, Date.tomorrow, 1) }
  end

  def self.bust
    Rails.cache.delete(cache_key)
  end

  def self.cache_key = [ "vacancy", Date.current ]

  # The /v1/vacancy body. next: when nothing is free, the first stay as long, starting within NEXT_DAYS after from,
  # with a free place, and how many.
  def self.response(from, to, guests)
    places = on(from, to, guests:)
    synced = CalendarFeed.joins(room: :place).where(rooms: { active: true }, places: { slug: places.keys }).minimum(:last_synced_at)
    if places.values.none? { it[:left].positive? }
      found = (1..NEXT_DAYS).lazy.map { from + it }.map { [ it, on(it, it + (to - from), guests:, prices: false).count { _2[:left].positive? } ] }.find { _2.positive? }
    end
    { date: from, from:, to:, guests:, updated_at: synced, places:, next: ({ date: found[0], count: found[1] } if found) }.compact
  end

  def self.on(from = Date.current, to = from.next_day, guests: 1, prices: true)
    busy = Booking.occupying(from, to).pluck(:room_id).to_set
    Room.where(active: true).where("housekeeping != 'maintenance' OR maintenance_until < ?", from).includes(:place).group_by(&:place)
      .to_h do |place, rooms|
        online = place.site_open && !(from == Date.current && Time.current.hour >= place.site_cutoff_hour)
        free = online ? place.site_free_rooms(place.site_rooms.order(:name).to_a, from, to, guests:) : rooms.reject { busy.include?(it.id) || it.max_guests < guests }
        vacancy = { left: free.size, max_guests: free.map(&:max_guests).max || 0, online: }
        if online
          totals = (free.filter_map { Booking.new(room: it, start_date: from, end_date: to).room_total } if prices)
          vacancy.merge!(price_from: totals&.min&.then { Rational(it, to - from).round(-3) }, reply_minutes: place.site_reply_minutes, transfer: (true if place.transfer_partner)).compact!
        end
        [ place.slug, vacancy ]
      end
  end
end
