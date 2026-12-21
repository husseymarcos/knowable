class AddRemoteMeetingToCourses < ActiveRecord::Migration[8.1]
  def change
    add_column :courses, :remote, :boolean, default: false, null: false
    add_column :courses, :meeting_url, :string
  end
end
