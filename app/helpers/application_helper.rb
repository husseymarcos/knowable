module ApplicationHelper
  # Drawn on a 16px grid with one stroke weight, so every icon reads as the same set.
  UI_ICONS = {
    "add" => %(<path d="M8 3v10M3 8h10"/>),
    "arrow-up" => %(<path d="M8 13V3M3.8 7.2 8 3l4.2 4.2"/>),
    "arrow-up-right" => %(<path d="M4.5 11.5l7-7M5.5 4.5h6v6"/>),
    "back" => %(<path d="M13 8H3M7.2 3.8 3 8l4.2 4.2"/>),
    "calendar" => %(<rect x="2.25" y="3" width="11.5" height="10.75" rx="2.5"/><path d="M2.25 6.5h11.5M5.25 1.5V4M10.75 1.5V4"/>),
    "check" => %(<path d="M3 8.5l3.2 3.2L13 4.8"/>),
    "chevron" => %(<path d="M4 6l4 4 4-4"/>),
    "chevron-left" => %(<path d="M10 3.5 5.5 8l4.5 4.5"/>),
    "chevron-right" => %(<path d="M6 3.5 10.5 8 6 12.5"/>),
    "clock" => %(<circle cx="8" cy="8" r="6"/><path d="M8 4.75V8l2.25 1.5"/>),
    "close" => %(<path d="M4 4l8 8M12 4l-8 8"/>),
    "courses" => %(<path d="M8 4.25C6.75 3 4.75 2.75 2.25 2.75v9.5c2.5 0 4.5.25 5.75 1.5 1.25-1.25 3.25-1.5 5.75-1.5v-9.5c-2.5 0-4.5.25-5.75 1.5ZM8 4.25v9.5"/>),
    "dashboard" => %(<rect x="2.25" y="2.25" width="4.75" height="4.75" rx="1.4"/><rect x="9" y="2.25" width="4.75" height="4.75" rx="1.4"/><rect x="2.25" y="9" width="4.75" height="4.75" rx="1.4"/><rect x="9" y="9" width="4.75" height="4.75" rx="1.4"/>),
    "edit" => %(<path d="M10.6 2.9a1.6 1.6 0 0 1 2.4 2.3L5.4 12.8l-3.1.9.9-3.1Z"/>),
    "ellipsis" => %(<path d="M3 8h.01M8 8h.01M13 8h.01" stroke-width="2.2"/>),
    "exam" => %(<circle cx="8" cy="8" r="6"/><circle cx="8" cy="8" r="2.5"/>),
    "file" => %(<path d="M9 1.75H5A1.75 1.75 0 0 0 3.25 3.5v9c0 1 .8 1.75 1.75 1.75h6c1 0 1.75-.8 1.75-1.75v-7ZM9 1.75V5.5h3.75"/>),
    "folder" => %(<path d="M1.75 4.5c0-.8.7-1.5 1.5-1.5h2.6l1.5 1.75h5.4c.8 0 1.5.7 1.5 1.5v5.25c0 .8-.7 1.5-1.5 1.5h-9.5c-.8 0-1.5-.7-1.5-1.5Z"/>),
    "home" => %(<path d="M2.5 7 8 2.25 13.5 7v5.5c0 .7-.55 1.25-1.25 1.25h-2.5V10h-3.5v3.75h-2.5c-.7 0-1.25-.55-1.25-1.25Z"/>),
    "info" => %(<circle cx="8" cy="8" r="6"/><path d="M8 7.5v3.25M8 5.1v.05"/>),
    "language" => %(<circle cx="8" cy="8" r="6"/><path d="M2 8h12M8 2c3.5 3.5 3.5 8.5 0 12-3.5-3.5-3.5-8.5 0-12Z"/>),
    "lock" => %(<rect x="3" y="7" width="10" height="6.75" rx="2"/><path d="M5.25 7V5a2.75 2.75 0 0 1 5.5 0v2"/>),
    "message" => %(<path d="M13.75 7.6c0 2.9-2.6 5.15-5.75 5.15-.8 0-1.6-.15-2.3-.4L2.5 13.5l.9-2.7a4.8 4.8 0 0 1-1.15-3.2C2.25 4.7 4.85 2.5 8 2.5s5.75 2.2 5.75 5.1Z"/>),
    "mobile-menu" => %(<path d="M2.5 5h11M2.5 11h11"/>),
    "mood-good" => %(<circle cx="8" cy="8" r="6"/><path d="M5.5 9.25c1.25 1.9 3.75 1.9 5 0M6 6.2v.05M10 6.2v.05"/>),
    "mood-okay" => %(<circle cx="8" cy="8" r="6"/><path d="M5.75 10h4.5M6 6.2v.05M10 6.2v.05"/>),
    "mood-rough" => %(<circle cx="8" cy="8" r="6"/><path d="M5.5 10.75c1.25-1.9 3.75-1.9 5 0M6 6.2v.05M10 6.2v.05"/>),
    "moon" => %(<path d="M13.5 9.6A5.9 5.9 0 0 1 6.4 2.5a5.9 5.9 0 1 0 7.1 7.1Z"/>),
    "panel" => %(<rect x="2" y="2.75" width="12" height="10.5" rx="2.5"/><path d="M6.25 2.75v10.5"/>),
    "pause" => %(<path d="M5.5 3.5v9M10.5 3.5v9" stroke-width="2.4"/>),
    "pin" => %(<path d="M13 6.75c0 3.25-5 7.5-5 7.5s-5-4.25-5-7.5a5 5 0 0 1 10 0Z"/><circle cx="8" cy="6.75" r="1.75"/>),
    "play" => %(<path d="M5 3.25v9.5L12.5 8Z" fill="currentColor"/>),
    "print" => %(<path d="M4.5 6V2.25h7V6M4.5 11.5h-1c-.7 0-1.25-.55-1.25-1.25v-3C2.25 6.55 2.8 6 3.5 6h9c.7 0 1.25.550 1.25 1.25v3c0 .7-.55 1.25-1.25 1.25h-1M4.5 9.5h7v4.25h-7Z"/>),
    "refresh" => %(<path d="M13.5 8a5.5 5.5 0 1 1-1.7-4L13.5 5.6M13.5 2.25V5.6h-3.35"/>),
    "school" => %(<path d="M8 3 1.5 6.25 8 9.5l6.5-3.25ZM4.25 7.75v3.4c1.9 1.8 5.6 1.8 7.5 0v-3.4M14.5 6.25v3.75"/>),
    "search" => %(<circle cx="7" cy="7" r="4.5"/><path d="M10.4 10.4 13.75 13.75"/>),
    "send" => %(<path d="M8 13V3M3.8 7.2 8 3l4.2 4.2"/>),
    "settings" => %(<path d="M2.25 4.75h6M12 4.75h1.75M2.25 11.25H4M7.75 11.25h6"/><circle cx="10.1" cy="4.75" r="1.85"/><circle cx="5.9" cy="11.25" r="1.85"/>),
    "share" => %(<path d="M6.75 9.25a2.75 2.75 0 0 0 3.9 0l2.2-2.2a2.75 2.75 0 0 0-3.9-3.9l-.8.8M9.25 6.75a2.75 2.75 0 0 0-3.9 0l-2.2 2.2a2.75 2.75 0 0 0 3.9 3.9l.8-.8"/>),
    "signal" => %(<path d="M3 13V10.5M8 13V7M13 13V3"/>),
    "sparkles" => %(<path d="M8 1.75 9.6 6.4 14.25 8 9.6 9.6 8 14.25 6.4 9.6 1.75 8 6.4 6.4Z"/>),
    "summaries" => %(<rect x="2.75" y="2" width="10.5" height="12" rx="2.25"/><path d="M5.5 5.5h5M5.5 8h5M5.5 10.5h2.75"/>),
    "sun" => %(<circle cx="8" cy="8" r="2.75"/><path d="M8 1.5v1M8 13.5v1M1.5 8h1M13.5 8h1M3.4 3.4l.7.7M11.9 11.9l.7.7M12.6 3.4l-.7.7M4.1 11.9l-.7.7"/>),
    "trash" => %(<path d="M2.5 4.25h11M6 4.25V2.5h4v1.75M3.9 4.25l.6 8.25c.05.7.6 1.25 1.3 1.25h4.4c.7 0 1.25-.55 1.3-1.25l.6-8.25"/>),
    "upcoming" => %(<rect x="2.25" y="3" width="11.5" height="10.75" rx="2.5"/><path d="M2.25 6.5h11.5M5.25 1.5V4M10.75 1.5V4M8 8.5v1.75l1.25.750"/>),
    "upload" => %(<path d="M8 10.5V2.75M4.75 6 8 2.75 11.25 6M2.5 10.5v1.75c0 .8.7 1.5 1.5 1.5h8c.8 0 1.5-.7 1.5-1.5V10.5"/>),
    "video" => %(<rect x="1.75" y="4" width="8.5" height="8" rx="2"/><path d="M10.25 7.25 14.25 5v6l-4-2.25"/>),
    "week" => %(<path d="M8 1.75c.5 2.5 4.25 4 4.25 7.5a4.25 4.25 0 0 1-8.5 0c0-1.4.6-2.4 1.5-3.25.2 1 .7 1.5 1.25 1.75C6.25 5.5 6.75 3.25 8 1.75Z"/>)
  }.freeze

  def ui_icon(name, size: nil, css_class: nil)
    drawing = tag.svg(UI_ICONS.fetch(name.to_s).html_safe, viewBox: "0 0 16 16")
    classes = [ "ui-icon", css_class ].compact.join(" ")
    style = size ? "font-size: #{size.to_i}px;" : nil
    content_tag :span, drawing, class: classes, style: style, data: { icon: name }, aria: { hidden: true }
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
