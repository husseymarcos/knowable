class CreateKnowable < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :email, null: false
      t.string :name
      t.timestamps
    end
    add_index :users, :email, unique: true

    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :ip_address
      t.string :user_agent
      t.timestamps
    end

    create_table :magic_links do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.timestamps
    end
    add_index :magic_links, :token_digest, unique: true

    create_table :courses do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.timestamps
    end

    create_table :documents do |t|
      t.references :course, null: false, foreign_key: true
      t.string :filename, null: false
      t.string :mime_type
      t.integer :size_bytes
      t.string :status, null: false, default: "pending"
      t.text :error_message
      t.timestamps
    end

    create_table :document_chunks do |t|
      t.references :document, null: false, foreign_key: true
      t.references :course, null: false, foreign_key: true
      t.text :content, null: false
      t.integer :position, null: false
      t.timestamps
    end

    create_table :study_sessions do |t|
      t.references :course, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :title
      t.timestamps
    end

    create_table :messages do |t|
      t.references :study_session, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :role, null: false
      t.text :content, null: false
      t.timestamps
    end

    create_table :citations do |t|
      t.references :message, null: false, foreign_key: true
      t.references :document, null: false, foreign_key: true
      t.references :document_chunk, foreign_key: true
      t.text :snippet, null: false
      t.string :location_label
      t.timestamps
    end

    create_table :practice_sets do |t|
      t.references :course, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :title, null: false
      t.json :questions, null: false, default: []
      t.string :status, null: false, default: "active"
      t.timestamps
    end

    create_table :practice_attempts do |t|
      t.references :practice_set, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.json :answers, null: false, default: []
      t.decimal :score, precision: 5, scale: 2
      t.timestamps
    end

    reversible do |direction|
      direction.up do
        execute <<~SQL
          CREATE VIRTUAL TABLE chunk_embeddings USING vec0(
            chunk_id INTEGER PRIMARY KEY,
            embedding FLOAT[1536] distance_metric=cosine,
            course_id INTEGER PARTITION KEY
          )
        SQL
      end
      direction.down { execute "DROP TABLE IF EXISTS chunk_embeddings" }
    end
  end
end
