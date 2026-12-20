class CreateTravelers < ActiveRecord::Migration[8.1]
  def change
    create_table :travelers do |t|
      t.string :zalo_id, null: false, index: { unique: true }
      t.string :name
      t.datetime :last_seen_at
      t.timestamps
    end

    create_table :traveler_tokens do |t|
      t.references :traveler, null: false, foreign_key: { on_delete: :cascade }
      t.string :token_digest, null: false, index: { unique: true }
      t.datetime :expires_at, null: false, index: true
      t.datetime :last_used_at
      t.timestamps
    end
  end
end
