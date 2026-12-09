# Guest portal link (#335): a short random key instead of a signed token in the URL. Existing bookings get one now.
class AddPortalKeyToBookings < ActiveRecord::Migration[8.1]
  def up
    add_column :bookings, :portal_key, :string
    select_values("SELECT id FROM bookings").each do |id|
      execute "UPDATE bookings SET portal_key = #{connection.quote(SecureRandom.base58(24))} WHERE id = #{id.to_i}"
    end
    add_index :bookings, :portal_key, unique: true
  end

  def down
    remove_column :bookings, :portal_key
  end
end
