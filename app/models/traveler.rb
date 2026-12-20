# A traveller on hueni.me who logged in with Zalo (#350). Not a PMS User: own table, own tokens, never a Session.
# Created on first login (POST /v1/me/session); keeps only the Zalo id and name. DELETE /v1/me destroys it with its tokens.
class Traveler < ApplicationRecord
  has_many :tokens, class_name: "TravelerToken", dependent: :delete_all

  # The traveller for this Zalo profile ({ id:, name: } from ZaloIdentity.me), created on first login, name refreshed.
  def self.log_in(zalo)
    traveler = create_or_find_by!(zalo_id: zalo[:id])
    traveler.update!(name: zalo[:name].presence || traveler.name, last_seen_at: Time.current)
    traveler
  end

  def seen
    update_column(:last_seen_at, Time.current) unless last_seen_at&.after?(1.hour.ago)
  end
end
