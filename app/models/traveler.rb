# A traveller on hueni.me who logged in with Zalo (#350). Not a PMS User: own table, own tokens, never a Session.
# Created on first login (POST /v1/me/session); keeps only the Zalo id and name. DELETE /v1/me destroys it with its tokens.
# Saved data (#351): `data` = one JSON object in hue-ni's format (trip, booking links, experiences), stored as given and
# never read here; `data_version` counts writes so a device writing from an old copy is refused.
class Traveler < ApplicationRecord
  DATA_LIMIT = 64.kilobytes
  MAX_VERSION = 2**62 # version + 1 must fit SQLite's 8-byte integer

  has_many :tokens, class_name: "TravelerToken", dependent: :delete_all

  scope :active_since, ->(time) { where(last_seen_at: time..) }

  # The traveller for this Zalo profile ({ id:, name: } from ZaloIdentity.me), created on first login, name refreshed.
  def self.log_in(zalo)
    traveler = create_or_find_by!(zalo_id: zalo[:id])
    traveler.update!(name: zalo[:name].presence || traveler.name, last_seen_at: Time.current)
    traveler
  end

  # Saves data if it was written from data_version `version`; false when another device wrote first. One UPDATE, so two
  # writes from the same version can't both win.
  def save_data(data, version)
    saved = self.class.where(id:, data_version: version)
      .update_all(data:, data_version: version + 1, data_updated_at: Time.current, updated_at: Time.current) == 1
    reload
    saved
  end

  def seen
    update_column(:last_seen_at, Time.current) unless last_seen_at&.after?(1.hour.ago)
  end
end
