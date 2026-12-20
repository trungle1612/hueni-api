# One per device a traveller logged in on (#350): a random bearer token, shown once (`token` right after create) and
# stored as a SHA-256 digest. No expiry; DELETE /v1/me/session revokes it.
class TravelerToken < ApplicationRecord
  belongs_to :traveler

  attr_reader :token

  before_validation on: :create do
    @token = SecureRandom.base58(32)
    self.token_digest = ApiToken.digest(@token)
  end

  def self.authenticate(token)
    find_by(token_digest: ApiToken.digest(token)) if token.present?
  end
end
