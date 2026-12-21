class ExerciseReveal < ApplicationRecord
  belongs_to :lesson
  validates :exercise_digest, presence: true

  def self.digest(exercise)
    Digest::SHA256.hexdigest(exercise.to_json)
  end
end
