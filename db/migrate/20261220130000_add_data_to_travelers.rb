class AddDataToTravelers < ActiveRecord::Migration[8.1]
  def change
    add_column :travelers, :data, :json
    add_column :travelers, :data_version, :integer, null: false, default: 0
    add_column :travelers, :data_updated_at, :datetime
  end
end
