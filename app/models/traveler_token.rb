# One per device a traveller logged in on (#350): a random bearer token, shown once (`token` right after create) and
# stored as a SHA-256 digest. Lasts LIFETIME from its last use, like ApiToken; DELETE /v1/me/session revokes it,
# prune (daily) deletes expired ones.
class TravelerToken < ApplicationRecord
  LIFETIME = 30.days

  belongs_to :traveler

  attr_reader :token

  before_validation on: :create do
    @token = SecureRandom.base58(32)
    self.token_digest = ApiToken.digest(@token)
    self.expires_at = LIFETIME.from_now
  end

  # The live token for this bearer string, renewed (at most hourly), or nil.
  def self.authenticate(token)
    return if token.blank?
    where(expires_at: Time.current..).find_by(token_digest: ApiToken.digest(token))&.tap(&:renew)
  end

  def self.prune = where(expires_at: ...Time.current).delete_all

  def renew
    update_columns(last_used_at: Time.current, expires_at: LIFETIME.from_now) unless last_used_at&.after?(1.hour.ago)
  end
end
