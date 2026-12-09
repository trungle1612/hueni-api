# Nơi đã lưu (#338): hue-ni place ids the guest saved on the portal, kept on the booking so every device sees them.
class CreateBookingPlaces < ActiveRecord::Migration[8.1]
  def change
    create_table :booking_places do |t|
      t.references :booking, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :place_id, null: false
      t.datetime :created_at, null: false
    end
    add_index :booking_places, %i[booking_id place_id], unique: true
  end
end
