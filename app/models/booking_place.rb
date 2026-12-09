# A hue-ni place the guest saved on the portal (#338). place_id is hue-ni's own id, stored blind: hue-ni drops ids it
# doesn't know, so it should DELETE them: a place gone from hue-ni still counts toward LIMIT until then.
# Not personal data, not in paper_trail.
class BookingPlace < ApplicationRecord
  ID = /\A[A-Za-z0-9_-]{1,120}\z/
  LIMIT = 50

  belongs_to :booking
end
