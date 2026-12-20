# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_20_130000) do
  create_table "announcements", force: :cascade do |t|
    t.string "kind", default: "feature", null: false
    t.string "title", null: false
    t.string "summary", null: false
    t.text "intro"
    t.text "content"
    t.text "note"
    t.string "cta"
    t.string "cta_path"
    t.datetime "published_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "pushed_at"
    t.index ["published_at"], name: "index_announcements_on_published_at"
    t.check_constraint "kind IN ('feature', 'maintenance')", name: "announcements_kind_values"
  end

  create_table "api_tokens", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "last_used_at"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_digest"], name: "index_api_tokens_on_token_digest", unique: true
    t.index ["user_id"], name: "index_api_tokens_on_user_id"
  end

  create_table "booking_charges", force: :cascade do |t|
    t.integer "booking_id", null: false
    t.integer "user_id"
    t.string "name", null: false
    t.integer "unit_price", null: false
    t.string "unit"
    t.integer "quantity", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_booking_charges_on_booking_id"
    t.index ["user_id"], name: "index_booking_charges_on_user_id"
    t.check_constraint "unit_price >= 0 AND quantity > 0", name: "booking_charges_amounts"
  end

  create_table "booking_places", force: :cascade do |t|
    t.integer "booking_id", null: false
    t.string "place_id", null: false
    t.datetime "created_at", null: false
    t.index ["booking_id", "place_id"], name: "index_booking_places_on_booking_id_and_place_id", unique: true
  end

  create_table "booking_requests", force: :cascade do |t|
    t.integer "place_id", null: false
    t.integer "booking_id"
    t.string "status", default: "pending", null: false
    t.datetime "reply_by", null: false
    t.string "room_type"
    t.date "start_date", null: false
    t.date "end_date", null: false
    t.integer "guests", null: false
    t.string "guest_name", null: false
    t.string "guest_phone", null: false
    t.text "note"
    t.integer "deposit_percent"
    t.string "decline_reason"
    t.date "suggested_start_date"
    t.date "suggested_end_date"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "room_id"
    t.index ["booking_id"], name: "index_booking_requests_on_booking_id"
    t.index ["place_id"], name: "index_booking_requests_on_place_id"
    t.index ["room_id"], name: "index_booking_requests_on_room_id"
    t.index ["status", "reply_by"], name: "index_booking_requests_on_status_and_reply_by"
    t.check_constraint "decline_reason IS NULL OR decline_reason IN ('full', 'dates', 'rules')", name: "booking_requests_decline_reason"
    t.check_constraint "status IN ('pending', 'accepted', 'declined', 'expired')", name: "booking_requests_status"
  end

  create_table "bookings", force: :cascade do |t|
    t.integer "room_id", null: false
    t.date "start_date", null: false
    t.date "end_date", null: false
    t.string "status", default: "confirmed", null: false
    t.string "source", default: "manual", null: false
    t.string "guest_name"
    t.string "guest_phone"
    t.text "note"
    t.integer "calendar_feed_id"
    t.string "uid"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "checked_in_at"
    t.datetime "checked_out_at"
    t.integer "guests"
    t.datetime "removed_from_feed_at"
    t.datetime "declared_at"
    t.integer "price"
    t.integer "weekend_price"
    t.string "cancel_reason"
    t.integer "number"
    t.integer "discount"
    t.string "discount_reason"
    t.integer "group_id"
    t.boolean "pays_own", default: false, null: false
    t.json "season_percents"
    t.boolean "long_stay", default: false, null: false
    t.boolean "online", default: false, null: false
    t.datetime "hold_expires_at"
    t.integer "portal_version", default: 0, null: false
    t.integer "portal_failed_count", default: 0, null: false
    t.datetime "portal_locked_until"
    t.datetime "portal_sent_at"
    t.datetime "portal_opened_at"
    t.string "portal_key"
    t.index ["calendar_feed_id", "uid"], name: "index_bookings_on_calendar_feed_id_and_uid", unique: true
    t.index ["group_id"], name: "index_bookings_on_group_id"
    t.index ["hold_expires_at"], name: "index_bookings_on_hold_expires_at"
    t.index ["portal_key"], name: "index_bookings_on_portal_key", unique: true
    t.index ["room_id", "start_date", "end_date"], name: "index_bookings_on_room_id_and_start_date_and_end_date"
    t.check_constraint "checked_out_at IS NULL OR checked_in_at IS NOT NULL", name: "bookings_checkout_after_checkin"
    t.check_constraint "end_date > start_date", name: "bookings_dates_order"
    t.check_constraint "source IN ('manual', 'ical')", name: "bookings_source_values"
    t.check_constraint "status IN ('confirmed', 'cancelled')", name: "bookings_status_values"
  end

  create_table "calendar_feeds", force: :cascade do |t|
    t.integer "room_id", null: false
    t.string "url", null: false
    t.string "provider", default: "other", null: false
    t.datetime "last_synced_at"
    t.text "last_error"
    t.datetime "last_error_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["room_id", "url"], name: "index_calendar_feeds_on_room_id_and_url", unique: true
    t.check_constraint "provider IN ('airbnb', 'booking', 'agoda', 'other')", name: "calendar_feeds_provider_values"
  end

  create_table "cash_expenses", force: :cascade do |t|
    t.integer "place_id", null: false
    t.integer "user_id"
    t.integer "amount", null: false
    t.string "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["place_id"], name: "index_cash_expenses_on_place_id"
    t.index ["user_id"], name: "index_cash_expenses_on_user_id"
    t.check_constraint "amount > 0", name: "cash_expenses_amount_positive"
  end

  create_table "cleaning_tasks", force: :cascade do |t|
    t.integer "room_id", null: false
    t.date "date", null: false
    t.integer "assignee_id"
    t.json "checks", default: [], null: false
    t.datetime "started_at"
    t.datetime "done_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assignee_id"], name: "index_cleaning_tasks_on_assignee_id"
    t.index ["room_id", "date"], name: "index_cleaning_tasks_on_room_id_and_date"
    t.index ["room_id"], name: "index_cleaning_tasks_on_room_id"
  end

  create_table "groups", force: :cascade do |t|
    t.integer "place_id", null: false
    t.integer "number", null: false
    t.string "name", null: false
    t.string "contact"
    t.string "phone"
    t.string "origin"
    t.integer "discount_pct", default: 0, null: false
    t.string "bill", default: "one", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["place_id", "number"], name: "index_groups_on_place_id_and_number", unique: true
    t.index ["place_id"], name: "index_groups_on_place_id"
    t.check_constraint "bill IN ('one', 'split')", name: "groups_bill_values"
    t.check_constraint "discount_pct BETWEEN 0 AND 100", name: "groups_discount_pct_range"
  end

  create_table "guests", force: :cascade do |t|
    t.integer "place_id", null: false
    t.string "key", null: false
    t.string "name"
    t.text "note"
    t.string "flag"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["place_id", "key"], name: "index_guests_on_place_id_and_key", unique: true
    t.index ["place_id"], name: "index_guests_on_place_id"
  end

  create_table "invites", force: :cascade do |t|
    t.integer "place_id", null: false
    t.integer "created_by_id", null: false
    t.string "code", null: false
    t.string "role", default: "staff", null: false
    t.integer "max_uses", default: 1, null: false
    t.integer "uses_count", default: 0, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_invites_on_code", unique: true
    t.index ["created_by_id"], name: "index_invites_on_created_by_id"
    t.index ["place_id"], name: "index_invites_on_place_id"
    t.check_constraint "role IN ('owner', 'staff')", name: "invites_role_values"
  end

  create_table "notification_reads", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "key", null: false
    t.datetime "created_at", null: false
    t.index ["user_id", "key"], name: "index_notification_reads_on_user_id_and_key", unique: true
  end

  create_table "notifications", force: :cascade do |t|
    t.integer "place_id", null: false
    t.string "kind", null: false
    t.integer "actor_id"
    t.string "source", null: false
    t.string "title", null: false
    t.string "body"
    t.integer "booking_id"
    t.integer "room_id"
    t.integer "refund_request_id"
    t.datetime "created_at", null: false
    t.integer "booking_request_id"
    t.index ["booking_request_id"], name: "index_notifications_on_booking_request_id"
    t.index ["place_id", "created_at"], name: "index_notifications_on_place_id_and_created_at"
  end

  create_table "payments", force: :cascade do |t|
    t.integer "booking_id", null: false
    t.integer "user_id"
    t.integer "amount", null: false
    t.string "kind", default: "payment", null: false
    t.string "payment_method", null: false
    t.string "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_payments_on_booking_id"
    t.index ["user_id"], name: "index_payments_on_user_id"
    t.check_constraint "amount > 0", name: "payments_amount_positive"
    t.check_constraint "kind IN ('payment', 'refund')", name: "payments_kind_values"
    t.check_constraint "payment_method IN ('cash', 'bank', 'card')", name: "payments_payment_method_values"
  end

  create_table "place_memberships", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "place_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "role", default: "owner", null: false
    t.json "permissions", default: ["discount"], null: false
    t.datetime "locked_at"
    t.index ["place_id"], name: "index_place_memberships_on_place_id"
    t.index ["user_id", "place_id"], name: "index_place_memberships_on_user_id_and_place_id", unique: true
    t.check_constraint "role IN ('owner', 'staff')", name: "place_memberships_role_values"
  end

  create_table "places", force: :cascade do |t|
    t.string "slug", null: false
    t.string "name", null: false
    t.string "address"
    t.string "phone"
    t.decimal "rating", precision: 2, scale: 1
    t.decimal "lat", precision: 10, scale: 7
    t.decimal "lng", precision: 10, scale: 7
    t.string "website"
    t.string "cover_image_url"
    t.string "google_place_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "last_booking_number", default: 0, null: false
    t.json "commissions", default: {}, null: false
    t.string "bank_name"
    t.string "bank_account"
    t.string "bank_holder"
    t.integer "last_group_number", default: 0, null: false
    t.boolean "long_stay", default: false, null: false
    t.string "cancel_policy", default: "flex", null: false
    t.boolean "site_open", default: false, null: false
    t.integer "site_deposit_percent", default: 30, null: false
    t.json "site_hidden_room_types", default: [], null: false
    t.integer "site_hold_minutes", default: 30, null: false
    t.integer "site_cutoff_hour", default: 20, null: false
    t.string "site_mode", default: "approve", null: false
    t.integer "site_reply_minutes", default: 30, null: false
    t.boolean "site_show_phone", default: false, null: false
    t.string "check_in_time"
    t.string "check_out_time"
    t.text "house_rules"
    t.json "site_hidden_room_ids", default: [], null: false
    t.boolean "transfer_partner", default: false, null: false
    t.integer "transfer_price", default: 200000, null: false
    t.string "driver_phone"
    t.text "arrival_note"
    t.index ["slug"], name: "index_places_on_slug", unique: true
    t.check_constraint "cancel_policy IN ('flex', 'mid', 'strict')", name: "places_cancel_policy"
    t.check_constraint "site_mode IN ('approve', 'auto')", name: "places_site_mode"
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.integer "session_id", null: false
    t.string "endpoint", null: false
    t.string "p256dh", null: false
    t.string "auth", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["session_id"], name: "index_push_subscriptions_on_session_id"
  end

  create_table "refund_requests", force: :cascade do |t|
    t.integer "booking_id", null: false
    t.integer "requested_by_id"
    t.integer "decided_by_id"
    t.integer "payment_id"
    t.integer "amount", null: false
    t.string "payment_method", null: false
    t.string "note"
    t.string "status", default: "pending", null: false
    t.datetime "decided_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_refund_requests_on_booking_id"
    t.index ["decided_by_id"], name: "index_refund_requests_on_decided_by_id"
    t.index ["payment_id"], name: "index_refund_requests_on_payment_id"
    t.index ["requested_by_id"], name: "index_refund_requests_on_requested_by_id"
    t.check_constraint "amount > 0", name: "refund_requests_amount_positive"
    t.check_constraint "status IN ('pending', 'approved', 'rejected')", name: "refund_requests_status_values"
  end

  create_table "registration_requests", force: :cascade do |t|
    t.string "zalo_id", null: false
    t.string "zalo_name"
    t.string "name", null: false
    t.string "phone_number", null: false
    t.integer "place_id"
    t.string "place_name", null: false
    t.string "maps_url"
    t.string "status", default: "pending", null: false
    t.text "admin_note"
    t.integer "decided_by_id"
    t.datetime "decided_at"
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "terms_version"
    t.datetime "terms_accepted_at"
    t.index ["decided_by_id"], name: "index_registration_requests_on_decided_by_id"
    t.index ["place_id"], name: "index_registration_requests_on_place_id"
    t.index ["user_id"], name: "index_registration_requests_on_user_id"
    t.index ["zalo_id"], name: "index_registration_requests_one_pending_per_zalo", unique: true, where: "status = 'pending'"
    t.check_constraint "status IN ('pending', 'approved', 'rejected')", name: "registration_requests_status_values"
  end

  create_table "room_photos", force: :cascade do |t|
    t.integer "room_id", null: false
    t.string "key", null: false
    t.integer "position", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_room_photos_on_key", unique: true
    t.index ["room_id"], name: "index_room_photos_on_room_id"
  end

  create_table "rooms", force: :cascade do |t|
    t.integer "place_id", null: false
    t.string "name", null: false
    t.integer "max_guests", null: false
    t.integer "price"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "housekeeping", default: "clean", null: false
    t.integer "weekend_price"
    t.string "maintenance_reason"
    t.date "maintenance_until"
    t.string "room_type"
    t.integer "floor"
    t.json "amenities", default: [], null: false
    t.text "note"
    t.string "damage_note"
    t.string "wifi_name"
    t.string "wifi_password"
    t.string "door_code"
    t.index ["place_id", "name"], name: "index_rooms_on_place_id_and_name", unique: true
    t.check_constraint "housekeeping IN ('clean', 'dirty', 'maintenance')", name: "rooms_housekeeping_values"
    t.check_constraint "room_type IN ('single', 'double', 'family', 'dorm', 'studio', 'villa')", name: "rooms_room_type_values"
  end

  create_table "seasons", force: :cascade do |t|
    t.integer "place_id", null: false
    t.string "name", null: false
    t.date "start_date", null: false
    t.date "end_date", null: false
    t.integer "percent", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["place_id"], name: "index_seasons_on_place_id"
    t.check_constraint "end_date >= start_date", name: "seasons_dates_ordered"
    t.check_constraint "percent > 0", name: "seasons_percent_positive"
  end

  create_table "services", force: :cascade do |t|
    t.integer "place_id", null: false
    t.string "name", null: false
    t.integer "price", null: false
    t.string "unit"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["place_id", "name"], name: "index_services_on_place_id_and_name", unique: true
    t.index ["place_id"], name: "index_services_on_place_id"
    t.check_constraint "price >= 0", name: "services_price_non_negative"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "shift_closes", force: :cascade do |t|
    t.integer "place_id", null: false
    t.integer "user_id"
    t.integer "handed_to_id"
    t.integer "opening", null: false
    t.integer "expected", null: false
    t.integer "counted", null: false
    t.json "denominations"
    t.integer "keep", null: false
    t.string "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["handed_to_id"], name: "index_shift_closes_on_handed_to_id"
    t.index ["place_id", "created_at"], name: "index_shift_closes_on_place_id_and_created_at"
    t.index ["place_id"], name: "index_shift_closes_on_place_id"
    t.index ["user_id"], name: "index_shift_closes_on_user_id"
    t.check_constraint "counted >= 0 AND keep >= 0 AND keep <= counted", name: "shift_closes_amounts"
  end

  create_table "surcharges", force: :cascade do |t|
    t.integer "place_id", null: false
    t.string "name", null: false
    t.integer "price", null: false
    t.string "unit"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["place_id", "name"], name: "index_surcharges_on_place_id_and_name", unique: true
    t.index ["place_id"], name: "index_surcharges_on_place_id"
    t.check_constraint "price >= 0", name: "surcharges_price_non_negative"
  end

  create_table "sync_runs", force: :cascade do |t|
    t.integer "calendar_feed_id", null: false
    t.string "trigger", null: false
    t.boolean "ok", null: false
    t.string "error"
    t.integer "created_count", default: 0, null: false
    t.integer "updated_count", default: 0, null: false
    t.integer "removed_count", default: 0, null: false
    t.datetime "started_at", null: false
    t.datetime "finished_at", null: false
    t.index ["calendar_feed_id"], name: "index_sync_runs_on_calendar_feed_id"
    t.index ["started_at"], name: "index_sync_runs_on_started_at"
    t.check_constraint "\"trigger\" IN ('hourly', 'manual', 'added')", name: "sync_runs_trigger_values"
  end

  create_table "transfers", force: :cascade do |t|
    t.integer "place_id", null: false
    t.integer "booking_request_id"
    t.integer "booking_id"
    t.string "kind", null: false
    t.string "status", default: "pending", null: false
    t.date "date", null: false
    t.string "pickup_time"
    t.string "flight"
    t.integer "price", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_transfers_on_booking_id"
    t.index ["booking_request_id"], name: "index_transfers_on_booking_request_id"
    t.index ["place_id"], name: "index_transfers_on_place_id"
    t.check_constraint "kind IN ('arrival', 'departure')", name: "transfers_kind"
    t.check_constraint "status IN ('pending', 'done', 'cancelled')", name: "transfers_status"
  end

  create_table "traveler_tokens", force: :cascade do |t|
    t.integer "traveler_id", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_traveler_tokens_on_expires_at"
    t.index ["token_digest"], name: "index_traveler_tokens_on_token_digest", unique: true
    t.index ["traveler_id"], name: "index_traveler_tokens_on_traveler_id"
  end

  create_table "travelers", force: :cascade do |t|
    t.string "zalo_id", null: false
    t.string "name"
    t.datetime "last_seen_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "data"
    t.integer "data_version", default: 0, null: false
    t.datetime "data_updated_at"
    t.index ["zalo_id"], name: "index_travelers_on_zalo_id", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "phone_number"
    t.string "password_digest", null: false
    t.string "name", null: false
    t.string "role", default: "user", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "zalo_id"
    t.string "terms_version"
    t.datetime "terms_accepted_at"
    t.datetime "deleted_at"
    t.json "notifications_off", default: ["room"], null: false
    t.boolean "quiet_hours", default: true, null: false
    t.index ["phone_number"], name: "index_users_on_phone_number", unique: true
    t.index ["zalo_id"], name: "index_users_on_zalo_id", unique: true
    t.check_constraint "role IN ('admin', 'user')", name: "users_role_values"
  end

  create_table "versions", force: :cascade do |t|
    t.string "item_type", null: false
    t.integer "item_id", null: false
    t.string "event", null: false
    t.string "whodunnit"
    t.json "object"
    t.json "object_changes"
    t.integer "place_id", null: false
    t.integer "room_id"
    t.datetime "created_at"
    t.index ["item_type", "item_id"], name: "index_versions_on_item_type_and_item_id"
    t.index ["place_id", "id"], name: "index_versions_on_place_id_and_id"
    t.index ["room_id", "id"], name: "index_versions_on_room_id_and_id"
  end

  add_foreign_key "api_tokens", "users"
  add_foreign_key "booking_charges", "bookings"
  add_foreign_key "booking_charges", "users"
  add_foreign_key "booking_places", "bookings", on_delete: :cascade
  add_foreign_key "booking_requests", "bookings"
  add_foreign_key "booking_requests", "places"
  add_foreign_key "booking_requests", "rooms", on_delete: :nullify
  add_foreign_key "bookings", "calendar_feeds"
  add_foreign_key "bookings", "groups"
  add_foreign_key "bookings", "rooms"
  add_foreign_key "calendar_feeds", "rooms"
  add_foreign_key "cash_expenses", "places"
  add_foreign_key "cash_expenses", "users"
  add_foreign_key "cleaning_tasks", "rooms"
  add_foreign_key "cleaning_tasks", "users", column: "assignee_id"
  add_foreign_key "groups", "places"
  add_foreign_key "guests", "places"
  add_foreign_key "invites", "places"
  add_foreign_key "invites", "users", column: "created_by_id"
  add_foreign_key "notification_reads", "users"
  add_foreign_key "notifications", "booking_requests", on_delete: :nullify
  add_foreign_key "notifications", "places"
  add_foreign_key "payments", "bookings"
  add_foreign_key "payments", "users"
  add_foreign_key "place_memberships", "places"
  add_foreign_key "place_memberships", "users"
  add_foreign_key "push_subscriptions", "sessions", on_delete: :cascade
  add_foreign_key "refund_requests", "bookings"
  add_foreign_key "refund_requests", "payments", on_delete: :nullify
  add_foreign_key "refund_requests", "users", column: "decided_by_id"
  add_foreign_key "refund_requests", "users", column: "requested_by_id"
  add_foreign_key "registration_requests", "places"
  add_foreign_key "registration_requests", "users"
  add_foreign_key "registration_requests", "users", column: "decided_by_id"
  add_foreign_key "room_photos", "rooms"
  add_foreign_key "rooms", "places"
  add_foreign_key "seasons", "places"
  add_foreign_key "services", "places"
  add_foreign_key "sessions", "users"
  add_foreign_key "shift_closes", "places"
  add_foreign_key "shift_closes", "users"
  add_foreign_key "shift_closes", "users", column: "handed_to_id"
  add_foreign_key "surcharges", "places"
  add_foreign_key "sync_runs", "calendar_feeds", on_delete: :cascade
  add_foreign_key "transfers", "booking_requests", on_delete: :cascade
  add_foreign_key "transfers", "bookings", on_delete: :nullify
  add_foreign_key "transfers", "places"
  add_foreign_key "traveler_tokens", "travelers", on_delete: :cascade
end
