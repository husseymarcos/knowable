class StudySession::History
  def self.entry(from:, to:, at: Time.current)
    { "from" => from&.iso8601, "to" => to&.iso8601, "at" => at.iso8601 }
  end
end
