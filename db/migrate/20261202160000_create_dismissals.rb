class CreateDismissals < ActiveRecord::Migration[8.1]
  def change
    create_table :dismissals do |t|
      t.references :user, null: false, foreign_key: true
      t.references :course, null: false, foreign_key: true
      t.string :kind, null: false
      t.date :resumes_on, null: false
      t.timestamps
    end

    add_index :dismissals, [ :user_id, :course_id, :kind ], unique: true
  end
end
