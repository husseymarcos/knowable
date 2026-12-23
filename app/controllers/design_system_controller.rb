class DesignSystemController < ApplicationController
  skip_before_action :authenticate

  SURFACE_TOKENS = [
    { name: "--color-canvas", role: "App & page canvas" },
    { name: "--color-surface", role: "Primary elevated surface" },
    { name: "--color-surface-soft", role: "Subtle inset & control fill" },
    { name: "--color-panel", role: "Quiet footer & header band" }
  ].freeze

  TEXT_AND_LINE_TOKENS = [
    { name: "--color-text", role: "Primary headings & copy" },
    { name: "--color-ink-soft", role: "Secondary body copy" },
    { name: "--color-muted", role: "Captions & metadata" },
    { name: "--color-line", role: "Hairline borders" }
  ].freeze

  ACCENT_TOKENS = [
    { name: "--color-action", role: "Primary neutral action" },
    { name: "--color-accent", role: "Tactile Cobalt brand & focus" },
    { name: "--color-done", role: "Completed progress" },
    { name: "--color-danger", role: "Destructive & error state" }
  ].freeze

  COURSE_HUES = %w[blue emerald amber slate].freeze

  # Urgency orders the status column: what needs the student first.
  SAMPLE_TABLE_ROWS = [
    { key: "Ds", name: "Data Structures & Algorithms", next: "Balanced trees", status: "active", urgency: 2, label: "On track", done: 7, total: 9, action: "Continue" },
    { key: "Oc", name: "Organic Chemistry II", next: "Aldol condensation", status: "warning", urgency: 1, label: "Exam in 4d", done: 6, total: 11, action: "Continue" },
    { key: "La", name: "Linear Algebra", next: "Change of basis", status: "critical", urgency: 0, label: "2 overdue", done: 2, total: 8, action: "Catch up" },
    { key: "Me", name: "Macroeconomics", next: nil, status: "done", urgency: 3, label: "Complete", done: 10, total: 10, action: "Review" }
  ].freeze

  def show
    return head :not_found unless Rails.env.local?

    @surface_tokens = SURFACE_TOKENS
    @text_and_line_tokens = TEXT_AND_LINE_TOKENS
    @accent_tokens = ACCENT_TOKENS
    @course_hues = COURSE_HUES
    @sample_table_rows = SAMPLE_TABLE_ROWS
  end
end
