class AddWeekCardHiddenOnToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :week_card_hidden_on, :date
  end
end
