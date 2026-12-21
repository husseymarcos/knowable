class Current < ActiveSupport::CurrentAttributes
  attribute :session, :study_clock

  delegate :user, to: :session, allow_nil: true

  def session=(value)
    super
    self.study_clock = nil
  end

  # The signed-in student's clock, built once per request.
  def study_clock
    super || (self.study_clock = StudyClock.new(user) if user)
  end
end
