class AddPortalSentAndOpenedToBookings < ActiveRecord::Migration[8.1]
  def change
    add_column :bookings, :portal_sent_at, :datetime
    add_column :bookings, :portal_opened_at, :datetime
  end
end
