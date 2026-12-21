class AddPasswordAndEmailConfirmationToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :password_digest, :string
    add_column :users, :email_confirmed_at, :datetime
  end
end
