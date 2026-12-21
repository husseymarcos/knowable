class LessonRevision < ApplicationRecord
  belongs_to :lesson
  belongs_to :previous_revision, class_name: "LessonRevision", optional: true
  attr_accessor :search_fields
  validates :html, presence: true
  after_create :index_new_for_search
  after_update :index_for_search
  after_destroy :remove_from_search

  private
    def index_new_for_search = LessonSearch.index(self, search_fields: search_fields, replace: false)
    def index_for_search = LessonSearch.index(self, search_fields: search_fields)
    def remove_from_search = LessonSearch.remove(self)
end
