module ApplicationHelper
  UI_ICONS = {
    "add" => "+",
    "arrow-up" => "↑",
    "arrow-up-right" => "↗",
    "back" => "←",
    "calendar" => "📅",
    "check" => "✓",
    "chevron" => "▾",
    "chevron-left" => "‹",
    "chevron-right" => "›",
    "clock" => "⏱️",
    "close" => "×",
    "courses" => "📖",
    "dashboard" => "🧭",
    "edit" => "✏️",
    "ellipsis" => "•••",
    "exam" => "🎯",
    "file" => "📄",
    "folder" => "📁",
    "home" => "🏠",
    "info" => "ⓘ",
    "language" => "🌐",
    "lock" => "🔒",
    "message" => "💬",
    "mobile-menu" => "☰",
    "mood-good" => "😌",
    "mood-okay" => "😐",
    "mood-rough" => "😣",
    "panel" => "☰",
    "pause" => "❚❚",
    "pin" => "📍",
    "play" => "▶",
    "print" => "🖨️",
    "refresh" => "↻",
    "school" => "🎓",
    "search" => "🔍",
    "send" => "↑",
    "settings" => "⚙️",
    "share" => "🔗",
    "signal" => "📶",
    "sparkles" => "✨",
    "summaries" => "📝",
    "trash" => "🗑️",
    "upcoming" => "🗓️",
    "upload" => "📤",
    "video" => "🎥",
    "week" => "🔥"
  }.freeze

  def ui_icon(name, size: nil, css_class: nil)
    glyph = UI_ICONS.fetch(name.to_s)
    classes = [ "ui-icon", css_class ].compact.join(" ")
    style = size ? "font-size: #{size.to_i}px;" : nil
    content_tag :span, "", class: classes, style: style, data: { icon: glyph }, aria: { hidden: true }
  end

  def design_navigation_courses
    @design_navigation_courses ||= Current.user.courses.reverse_chronologically.limit(4).load
  end

  def design_icon(name)
    ui_icon(name, css_class: "icon")
  end

  def design_nav_link(name, path, icon:, active:, count: nil)
    link_to path, class: [ "nav-item", ("active" if active) ], aria: { label: nav_label(name, count), current: ("page" if active) }, data: { tooltip: name } do
      design_icon(icon) + content_tag(:span, name, class: "nav-label") + nav_count(count)
    end
  end

  def nav_count(count)
    count.to_i.positive? ? content_tag(:span, count, class: "nav-count", aria: { hidden: true }) : "".html_safe
  end

  def nav_label(name, count) = count.to_i.positive? ? "#{name}, #{count} left" : name

  # Lessons still to do: today's for Today, every unfinished one for each course.
  def navigation_lessons_left
    @navigation_lessons_left ||= begin
      unfinished = Current.user.study_sessions.unfinished
      { today: unfinished.where(scheduled_on: study_today).count, courses: unfinished.group("learning_paths.course_id").count }
    end
  end

  # Each course keeps its chosen colour, or one of four defaults by when it was added.
  def course_color(course)
    return course.color if Course::COLORS.key?(course.color)

    @course_hues ||= Current.user.courses.order(:id).pluck(:id).each_with_index.to_h
    Course::DEFAULT_COLORS[@course_hues.fetch(course.id, 0) % Course::DEFAULT_COLORS.length]
  end

  def course_hue(course)
    "var(--course-hue-#{course_color(course)})"
  end

  def app_back_link(name, path, context_icon: nil)
    parts = [ content_tag(:span, ui_icon("back", size: 14, css_class: "back-link-chevron"), class: "back-link-control", aria: { hidden: true }) ]
    parts << context_icon if context_icon
    parts << content_tag(:span, name, class: "back-link-label")

    link_to path, class: "back-link", aria: { label: "Back to #{name}" } do
      safe_join(parts)
    end
  end

  def course_back_link(course, path: course_path(course))
    context_icon = content_tag(:span, course.emoji, class: "back-link-context-icon", aria: { hidden: true })
    app_back_link(course.name, path, context_icon: context_icon)
  end

  def user_avatar_tag(user, css_class: "user-avatar", alt: "")
    return unless user

    if user.avatar_present?
      image_tag user.avatar, alt: alt, class: css_class
    else
      content_tag :span, user.initials, class: "#{css_class} #{css_class}-initials", aria: { hidden: alt.blank? ? "true" : nil }.compact
    end
  end
end
