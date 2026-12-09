# Guest portal (#325): the link's version (Tạo link mới) and Hướng dẫn đường đến.
class AddGuestPortal < ActiveRecord::Migration[8.1]
  def change
    add_column :bookings, :portal_version, :integer, default: 0, null: false
    add_column :places, :arrival_note, :text
  end
end
