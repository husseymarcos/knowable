# A course-setup row a student chose not to see for a while. Study rows are never dismissible.
class Dismissal < ApplicationRecord
  KINDS = %w[add_class_times add_exam add_coursework more_coursework].freeze

  belongs_to :user
  belongs_to :course

  validates :kind, inclusion: { in: KINDS }
  validates :resumes_on, presence: true

  # +today+ is the student's study day (StudyClock#today), not the server's date.
  scope :active, ->(today) { where("resumes_on > ?", today) }
end
