module LayoutsHelper
  # Shared controls and shell precede feature rules. Context typography follows dialogs.
  WORKSPACE_STYLESHEETS = %w[
    components/forms
    components/buttons
    components/topic_list
    shell
    components/dialogs
    components/context
    components/command_search
    components/course_welcome
    components/desk
    features/today
    features/learning_path
    features/courses
    features/materials
    features/calendar
    features/exam_period
    features/lesson_reader
    features/focus_block
    features/summaries
    features/nova
    features/settings
    features/public_documents
  ].freeze

  DESIGN_STYLESHEETS = {
    app: ["base", *WORKSPACE_STYLESHEETS],
    document: ["base", *WORKSPACE_STYLESHEETS],
    marketing: %w[base components/forms components/buttons components/nova_star marketing features/landing],
    auth: %w[base components/forms components/buttons components/nova_star auth],
    onboarding: ["base", *WORKSPACE_STYLESHEETS, "onboarding"],
    design_system: ["base", *WORKSPACE_STYLESHEETS, "features/design_system"]
  }.transform_values(&:freeze).freeze
  MARKETING_ACTIONS = %w[home pricing privacy lecture_slides_to_study_plan exam_study_plan_maker compare_gemini_notebook compare_studyfetch].freeze
  DESIGN_LAYOUTS = { app: "workspace", document: "document" }.freeze

  def design_stylesheets
    stylesheets = DESIGN_STYLESHEETS.fetch(design_surface)
    sample_lesson_page? ? stylesheets + ["sample-lesson"] : stylesheets
  end

  def design_layout
    DESIGN_LAYOUTS.fetch(design_surface, "standalone")
  end

  def workspace_classes
    [ "app", content_for(:workspace_class) ].compact_blank.join(" ")
  end

  def workspace_controllers
    [ "app-shell", "nova", "focus-block", content_for(:workspace_controllers) ].compact_blank.join(" ")
  end

  def workspace_nova_default_open?
    content_for(:nova_default_open) == "true"
  end

  def topbar_options_menu?
    content_for?(:topbar_menu_items)
  end

  def sample_lesson_page?
    controller_path == "pages" && action_name == "sample_lesson"
  end

  def design_surface
    return :design_system if controller_path == "design_system"
    return :app if sample_lesson_page?
    return :marketing if controller_path == "pages" && action_name.in?(MARKETING_ACTIONS)
    return :onboarding if controller_path == "onboardings"
    return :document if controller_path.in?(%w[public_lessons shares]) || (controller_path == "pages" && action_name == "sample_summary")
    return :auth if controller_path.in?(%w[password_resets sessions registrations magic_links])
    :app
  end
end
