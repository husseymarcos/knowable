class Course < ApplicationRecord
  include ScheduleInput
  LANGUAGES = { "English" => "en", "Español" => "es" }.freeze

  EMOJIS = {
    "📚" => "Books", "🧠" => "Brain", "🧮" => "Math", "🔬" => "Microscope",
    "🧪" => "Chemistry", "🧬" => "DNA", "⚛️" => "Atom", "🌍" => "World",
    "💻" => "Computer", "⚙️" => "Engineering", "📐" => "Geometry", "📊" => "Charts",
    "🎨" => "Art", "🎵" => "Music", "📝" => "Writing", "💬" => "Languages",
    "⚖️" => "Law", "🏛️" => "History", "💰" => "Economics", "🩺" => "Medicine",
    "🌱" => "Nature", "🚀" => "Rocket", "💡" => "Idea", "⭐" => "Star"
  }.freeze

  COLORS = {
    "violet" => "Violet",
    "blue" => "Blue",
    "teal" => "Teal",
    "emerald" => "Emerald",
    "amber" => "Amber",
    "coral" => "Coral",
    "rose" => "Rose",
    "slate" => "Slate"
  }.freeze

  DEFAULT_COLORS = %w[violet emerald amber blue].freeze

  belongs_to :user
  has_many :learning_records, dependent: :destroy
  has_many :exams, dependent: :destroy
  has_many :materials, dependent: :destroy
  has_many :material_chunks, dependent: :destroy
  has_many :summaries, dependent: :destroy
  has_one :learning_path, dependent: :destroy
  has_many :study_sessions, through: :learning_path
  has_many :class_reminder_deliveries, dependent: :delete_all
  has_many :dismissals, dependent: :delete_all

  attribute :emoji, :string, default: "📚"

  validates :teaching_notes, length: { maximum: 2000 }
  validates :language, inclusion: { in: LANGUAGES.values }
  normalizes :color, with: ->(color) { color.to_s.strip.presence }
  validates :name, presence: true
  validates :emoji, inclusion: { in: EMOJIS.keys }
  validates :color, inclusion: { in: COLORS.keys }, allow_nil: true
  validate :valid_class_days
  normalizes :meeting_url, with: ->(url) { url.strip }
  validate :valid_meeting_url
  validates :class_time, format: { with: /\A(?:[01]\d|2[0-3]):[0-5]\d\z/ }, allow_blank: true
  schedule_inputs %w[class_days class_time], owner: -> { user }, on: :update
  after_update :reindex_lesson_search, if: -> { saved_change_to_name? }
  after_create_commit :sync_learning_path!
  scope :with_card_counts, -> {
    ready = connection.quote(Summary.statuses.fetch(:ready))
    select(
      "courses.*",
      "(SELECT COUNT(*) FROM materials WHERE materials.course_id = courses.id) AS materials_count",
      "(SELECT COUNT(*) FROM summaries WHERE summaries.course_id = courses.id AND summaries.status = #{ready}) AS ready_summaries_count"
    )
  }

  def class_days=(days)
    super(Array(days).compact_blank.map { |day| Integer(day, exception: false) }.uniq)
  end

  def meeting_link
    meeting_url.presence if remote?
  end

  def sync_learning_path!(**options)
    LearningPath::Synchronization.new(self).sync!(**options)
  end

  def path_preparing?
    learning_path&.in_flight? && (learning_path.material_ids.any? || learning_path.topic.present?)
  end

  def index
    @index ||= Course::Index.new(self)
  end

  def search_material_chunks(query)
    index.search(query)
  end

  def assessment_context(session = nil)
    scoped_exams = session ? exams.select { |exam| exam.covers?(session) } : exams
    scoped_exams.map { |exam| "#{exam.title} (#{exam.date}): #{exam.topics}" }.join("\n")
  end

  private
    def valid_meeting_url
      return if meeting_url.blank?

      uri = URI.parse(meeting_url)
      return if %w[http https].include?(uri.scheme) && uri.host.present? && uri.userinfo.nil?

      errors.add(:meeting_url, "must be a full http or https link")
    rescue URI::InvalidURIError
      errors.add(:meeting_url, "must be a full http or https link")
    end

    def reindex_lesson_search
      ApplicationRecord.transaction do
        study_sessions.includes(lesson: :current_revision).find_each do |session|
          session.lesson&.current_revision&.then { LessonSearch.index(_1) }
        end
      end
    end

    def valid_class_days
      errors.add(:class_days, "must contain days numbered 0–6") unless class_days.is_a?(Array) && class_days.all? { |day| day.is_a?(Integer) && day.between?(0, 6) }
      errors.add(:class_days, "choose at least one when setting a class time") if class_time.present? && class_days.empty?
    end
end
