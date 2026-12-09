# Guest portal unlock (#326): what the last 4 phone digits open, and the lockout after wrong tries.
class AddGuestUnlock < ActiveRecord::Migration[8.1]
  def change
    add_column :rooms, :wifi_name, :string
    add_column :rooms, :wifi_password, :string
    add_column :rooms, :door_code, :string
    add_column :bookings, :portal_failed_count, :integer, default: 0, null: false
    add_column :bookings, :portal_locked_until, :datetime
  end
end
