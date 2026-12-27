class NovaMessage < ApplicationRecord
  include Generatable
  self.generation_queue = :interactive
  belongs_to :lesson
  belongs_to :base_revision, class_name: "LessonRevision"
  enum :status, { pending: "pending", generating: "generating", ready: "ready", error: "error" }, validate: true
  validates :request_text, presence: true, length: { maximum: 2000 }
  validates :selected_text, length: { maximum: 4000 }
  validates :section_index, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true

  after_update_commit :broadcast_answer, if: -> { saved_change_to_status? && (ready? || error?) }

  def generate!
    return if ready?
    run!(:generating) do
      preloaded = self.class.eager_load(:base_revision, lesson: { study_session: { learning_path: { course: :user } } }).find(id)
      association(:base_revision).target = preloaded.base_revision
      association(:lesson).target = preloaded.lesson
      original = Lesson::HtmlDocument.new(base_revision.html)
      index = section_index || 0
      result = Ai::Teaching.nova(message: self, section: original.section_html(index))
      publish! do
        if result.fetch("action") == "revise"
          lesson.revise_section!(base_revision: base_revision, section_index: index, html: result.fetch("section_html"), reason: request_text)
        end
        update!(answer: result.fetch("answer").to_s.first(12000))
      end
    end
  rescue StandardError
    # Generation failures are written with update_all, which skips callbacks.
    broadcast_answer if error?
    raise
  end

  private
    def broadcast_answer
      broadcast_replace_to [ lesson, :nova ], target: self, partial: "nova_messages/message", locals: { nova_message: self, lesson: lesson }
      if ready? && lesson.saved_change_to_current_revision_id?
        section = section_index || 0
        Turbo::StreamsChannel.broadcast_replace_to [ lesson, :nova ], target: LessonsHelper::Part.new(section: section, html: nil).dom_id,
          partial: "lessons/revised_part", locals: { lesson: lesson, section: section, url_options: Rails.application.config.action_mailer.default_url_options }
      end
    end
end
