class DesignSystemController < ApplicationController
  skip_before_action :authenticate

  SURFACE_TOKENS = [
    { name: "--color-canvas", role: "App & page canvas" },
    { name: "--color-surface", role: "Primary elevated surface" },
    { name: "--color-surface-soft", role: "Subtle inset & chip fill" },
    { name: "--color-surface-hover", role: "Hover state fill" },
    { name: "--color-panel", role: "Quiet panel background" },
    { name: "--color-sidebar", role: "Workspace sidebar" }
  ].freeze

  TEXT_AND_LINE_TOKENS = [
    { name: "--color-text", role: "Primary headings & copy" },
    { name: "--color-ink", role: "Workspace body ink" },
    { name: "--color-ink-soft", role: "Secondary body ink" },
    { name: "--color-muted", role: "Captions & metadata" },
    { name: "--color-line", role: "Hairline borders" },
    { name: "--color-line-strong", role: "Emphasized borders" }
  ].freeze

  ACCENT_TOKENS = [
    { name: "--color-action", role: "Primary action fill" },
    { name: "--color-focus", role: "Keyboard focus & links" },
    { name: "--color-lime", role: "Progress & done mark" },
    { name: "--tint-lime-strong", role: "Up-next / visited tint" },
    { name: "--tint-blue-strong", role: "Focus / highlight wash" },
    { name: "--color-danger", role: "Destructive & error text" },
    { name: "--tint-danger-bg", role: "Error callout fill" },
    { name: "--color-exam", role: "Exam indicator" }
  ].freeze

  COURSE_HUES = %w[violet emerald amber blue teal coral rose slate].freeze

  NOVA_POSES = %w[curious celebrate breakthrough].freeze

  SAMPLE_TABLE_ROWS = [
    { name: "Data Structures & Algorithms", status: "active", label: "On track", share: 78, action: "Open" },
    { name: "Organic Chemistry II", status: "warning", label: "Exam in 4d", share: 54, action: "Open" },
    { name: "Linear Algebra", status: "critical", label: "2 overdue", share: 26, action: "Open" },
    { name: "Macroeconomics", status: "done", label: "Complete", share: 100, action: "Review" }
  ].freeze

  def show
    return head :not_found unless Rails.env.local?

    @surface_tokens = SURFACE_TOKENS
    @text_and_line_tokens = TEXT_AND_LINE_TOKENS
    @accent_tokens = ACCENT_TOKENS
    @course_hues = COURSE_HUES
    @nova_poses = NOVA_POSES
    @sample_table_rows = SAMPLE_TABLE_ROWS
  end
end
