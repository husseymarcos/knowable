class AddStudyCalendarControls < ActiveRecord::Migration[8.1]
  def change
    add_column :study_sessions, :not_before, :date
    create_table :exams do |t|
      t.references :course, null: false, foreign_key: true
      t.string :title, null: false
      t.date :date, null: false
      t.text :topics
      t.json :positions, default: [], null: false
      t.timestamps
    end
  end
end
