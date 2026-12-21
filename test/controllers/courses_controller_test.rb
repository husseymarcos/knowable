require "test_helper"

class CoursesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    sign_in_as @user
  end

  test "course language is selectable and independent of other courses" do
    get course_path(@course, tab: "details")
    assert_select "input[type='radio'][name='course[language]'][value='en']"
    assert_select "input[type='radio'][name='course[language]'][value='es']"
    patch course_path(@course), params: { row: "language", course: { language: "es" } }
    assert_redirected_to course_path(@course, tab: "details")
    assert_equal "es", @course.reload.language
    assert_equal "en", courses(:compilers).language
    patch course_path(@course), params: { row: "language", course: { language: "invalid" } }
    assert_response :unprocessable_content
    assert_equal "es", @course.reload.language
  end

  test "creates a course with its selected emoji" do
    user = users(:new_student)
    sign_in_as user

    assert_difference "Course.count", 1 do
      post courses_path, params: { course: { name: "Algorithms", emoji: "🔬" } }
    end

    course = user.courses.find_by!(name: "Algorithms")
    assert_redirected_to course
    assert_equal "🔬", course.emoji
  end

  test "deleting an owned course removes its learning path and sessions" do
    path = @course.create_learning_path!(material_ids: [])
    path.study_sessions.create!(topic: "Identify forces", position: 0, minutes: 15)
    session_ids = @course.study_sessions.ids
    assert_difference "Course.count", -1 do
      delete course_path(@course)
    end
    assert_redirected_to home_path
    assert_not LearningPath.exists?(path.id)
    assert_empty StudySession.where(id: session_ids)
  end

  test "cannot delete another user's course" do
    assert_no_difference "Course.count" do
      delete course_path(courses(:compilers))
    end
    assert_response :not_found
  end

  test "invalid emoji does not overwrite the saved choice" do
    patch course_path(@course), params: { course: { emoji: "invalid" } }
    assert_response :unprocessable_content
    assert_equal "📚", @course.reload.emoji
  end

  test "course header picker saves an emoji and returns to the overview" do
    get course_path(@course)
    assert_select "button.course-overview-emoji[popovertarget='course-emoji-picker'][aria-label='Change course emoji']"
    assert_select "#course-emoji-picker[popover] form[action='#{course_path(@course)}']" do
      assert_select "input[name='return_to'][value='course']"
      assert_select "button[name='course[emoji]']", count: Course::EMOJIS.size
      assert_select "button[value='📚'][aria-pressed='true']"
    end

    patch course_path(@course), params: { return_to: "course", inline_update: "1", course: { emoji: "🎨" } }
    assert_redirected_to course_path(@course)
    assert_nil flash[:notice]
    assert_equal "🎨", @course.reload.emoji
    follow_redirect!
    assert_select "button.course-overview-emoji", text: "🎨"
    assert_select ".flash", count: 0
  end

  test "course icon picker updates the page in place for Turbo" do
    get course_path(@course)
    assert_select "#course-emoji-picker form" do
      assert_select "input[name='inline_update'][value='1']"
    end

    patch course_path(@course), params: { return_to: "course", inline_update: "1", course: { emoji: "🎨" } }, as: :turbo_stream

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_equal "🎨", @course.reload.emoji

    assert_select 'turbo-stream[action="replace"][target="course-context"]' do
      assert_select "button.course-overview-emoji", text: "🎨"
      assert_select "#course-emoji-picker button[value='🎨'][aria-pressed='true']"
    end
    assert_select 'turbo-stream[action="replace"][target="navigation-courses"]' do
      assert_select "a.nav-item[href='#{course_path(@course)}'] .sidebar-course-emoji", text: "🎨"
    end
    assert_select 'turbo-stream[action="replace"][target="sidebar-week-card"]'
  end

  test "editing course details still redirects when no picker asked for an in-place update" do
    patch course_path(@course), params: { return_to: "course", course: { name: "Physics II" } }, as: :turbo_stream

    assert_redirected_to course_path(@course)
    assert_equal "Physics II", @course.reload.name
  end

  test "course header color picker saves a color and updates course hue" do
    get course_path(@course)
    assert_select "button.course-color-trigger[popovertarget='course-color-picker'][aria-label='Change course color']"
    assert_select "#course-color-picker[popover] form[action='#{course_path(@course)}']" do
      assert_select "input[name='return_to'][value='course']"
      assert_select "button[name='course[color]']", count: Course::COLORS.size
    end

    patch course_path(@course), params: { return_to: "course", course: { color: "rose" } }
    assert_redirected_to course_path(@course)
    assert_equal "rose", @course.reload.color

    follow_redirect!
    assert_select ".course-home[style*='--hue: var(--course-hue-rose)']"
    assert_select "#course-color-picker button[value='rose'][aria-pressed='true']"

    get courses_path
    assert_select "a.course-tile[href='#{course_path(@course)}'][style*='--hue: var(--course-hue-rose)']"
  end

  test "invalid color does not overwrite the saved choice" do
    @course.update!(color: "teal")
    patch course_path(@course), params: { return_to: "course", course: { color: "neon" } }
    assert_response :unprocessable_content
    assert_equal "teal", @course.reload.color
  end

  # The rule behind these two lives in Material::Intake and is tested there. What only a
  # controller can prove is that a refused course is rolled back and that the student is sent
  # back to the form with the reason on it.
  test "course creation refuses a batch beyond the file limit and rolls the course back" do
    user = users(:new_student)
    sign_in_as user

    assert_no_difference -> { Course.count } do
      post courses_path, params: { course: { name: "Algorithms", emoji: "🔬" }, files: Array.new(material_limit + 1) { fixture_file_upload("notes.txt", "text/plain") } }
    end

    assert_redirected_to new_course_path
    assert_equal "Choose up to #{material_limit} files per course.", flash[:alert]
  end

  test "course creation reports an invalid material and rolls the course back" do
    user = users(:new_student)
    sign_in_as user

    assert_no_difference -> { Course.count } do
      post courses_path, params: {
        course: { name: "Algorithms", emoji: "🔬" },
        files: [ fixture_file_upload("notes.txt", "image/png") ]
      }
    end

    assert_redirected_to new_course_path
    assert_includes flash[:alert], "notes.txt"
  end

  test "lists only the signed-in user's courses" do
    get courses_path

    assert_response :success
    assert_select "body[data-design='app']"
    assert_select "#courses-view .course-tile h2", text: @course.name
    assert_select "img.desk-nova[src*='nova/reading']", count: 1
    assert_select "#courses-view .course-tile h2", text: courses(:compilers).name, count: 0
    assert_select "#courses-view a.course-tile[href=?][aria-label=?]", course_path(@course), "Open #{@course.name}"
    assert_select "link[rel='stylesheet'][href^='/assets/shell-']"
    assert_select ".app-layout", count: 0
    assert_select ".topbar #more, .topbar #options", count: 0
  end

  test "a course whose plan failed asks for attention on its tile, not for patience" do
    @course.create_learning_path!(status: :error, error_message: "Generation failed", material_ids: [ materials(:physics_notes).id ])

    get courses_path

    assert_response :success
    assert_select "#courses-view a.course-tile[href=?] small", course_path(@course), text: "Your study plan needs attention"
    assert_select "#courses-view small", text: "Nova is preparing your lessons", count: 0
  end

  test "course tiles show each course's progress, next topic and next exam" do
    travel_to Time.utc(2026, 10, 5, 12) do
      path = @course.create_learning_path!(status: :ready)
      first = path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
      path.study_sessions.create!(topic: "Energy", position: 1, minutes: 20)
      first.update!(completed_at: Time.current)
      @course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 1))
      @course.exams.create!(title: "Final", date: Date.new(2026, 10, 9))

      get courses_path

      assert_response :success
      assert_select ".desk-head p", text: "1 lesson left, about 20 minutes in all."
      assert_select ".course-tile-ring[aria-label='1 of 2 lessons done']"
      assert_select ".course-tile small", text: "Next: Energy"
      assert_select ".course-tile-foot", text: /Final in 4 days/
    end
  end

  test "a tab in the address opens that section and unknown tabs fall back to the path" do
    { "exams" => "Exams", "details" => "Settings", "nope" => "Lessons", "knowledge" => "Lessons" }.each do |tab, name|
      get course_path(@course, tab: tab)

      assert_response :success
      key = %w[exams details].include?(tab) ? tab : "path"
      assert_select ".course-tabs a[aria-selected='true']", name
      assert_select ".course-tabs a[aria-selected='true'][href=?]", course_path(@course, tab: (key unless key == "path"))
      assert_select ".course-panel:not([hidden])", count: 1
      assert_select "#course-panel-#{key}:not([hidden])"
    end
  end

  test "changes made inside a section return to that section" do
    post course_exams_path(@course), params: { exam: { title: "Quiz", date: (Date.current + 9).iso8601 } }
    assert_redirected_to course_path(@course, tab: "exams")

    post course_materials_path(@course), params: { return_to: "course", files: [fixture_file_upload("notes.txt", "text/plain")] }
    assert_redirected_to course_path(@course, tab: "materials")
  end

  test "a full course points at the per-row remove control" do
    @course.materials.count.upto(9) { |i| create_material(@course, filename: "extra#{i}.txt") }

    get course_path(@course, tab: "materials")

    assert_select ".materials-full", text: /Remove a file below/
    assert_select ".materials-add", count: 0
    assert_select ".materials-remove-trigger", minimum: 1
  end

  test "course overview separates lessons from progress and info" do
    path = @course.learning_path || @course.create_learning_path!(material_ids: [])
    path.update!(status: :ready, presentation_html: '<svg viewBox="0 0 400 200"></svg>')
    saved_map = path.presentation_html
    session = path.study_sessions.create!(topic: "Identify forces", position: 0, minutes: 15)
    other_session = path.study_sessions.create!(topic: "Apply Newton’s laws", position: 1, minutes: 20)
    @course.update!(class_days: [1, 3], class_time: "09:30")
    @course.exams.create!(title: "Midterm", date: Date.current + 7)

    get course_path(@course)

    assert_response :success
    assert_select ".topbar a.back-link, .topbar .course-crumb", count: 0
    assert_select ".course-path", count: 1
    assert_select "#exams", count: 1
    assert_select ".path-up[aria-current='step'] h2", session.topic
    assert_select ".path-up form[action=?]", start_study_session_path(session), text: "Start lesson"
    assert_select ".path-lesson h3", other_session.topic
    assert_select ".path-lesson form[action=?]", start_study_session_path(other_session), text: "Start early"
    assert_select ".path-week-card", count: 0
    assert_select ".path-summary", text: /35 min left/
    assert_select "#course-context .progress-ring[aria-label='0 of 2 lessons done']"
    assert_select "#course-context .course-facts", text: /35 min/
    assert_select "#course-context .course-facts", text: /Midterm/
    assert_select "a[href='#{course_learning_path_path(@course)}']", count: 0
    assert_select "#settings-row-class_days", text: /Mon, Wed/
    assert_select "#settings-row-class_days", text: /09:30/
    assert_select ".course-summaries", count: 0
    assert_select "a[href='#{course_summaries_path(@course)}']", count: 0

    session.update!(completed_at: Time.current)
    get course_path(@course)
    assert_select "#course-context .progress-ring[aria-label='1 of 2 lessons done']"
    assert_select "#course-context .course-facts", text: /20 min/
    assert_select ".path-up form[action=?]", start_study_session_path(other_session), count: 1
    assert_select ".path-done form[action=?]", start_study_session_path(session), text: /Identify forces/

    other_session.update!(scheduled_on: nil)
    get course_path(@course)
    assert_select "form[action=?]", start_study_session_path(other_session), count: 1

    other_session.update!(completed_at: Time.current)
    get course_path(@course)
    assert_select "#course-context .progress-ring[aria-label='2 of 2 lessons done']"
    assert_select "#course-context .course-facts", text: /0 min/
    assert_select ".path-lesson", count: 0
    assert_select ".path-done form[action*='study_sessions']", count: 2
    assert_equal saved_map, path.reload.presentation_html
  end

  test "course overview handles empty preparing and failed paths" do
    @course.materials.destroy_all
    path = @course.learning_path || @course.create_learning_path!(material_ids: [])
    path.study_sessions.destroy_all
    get course_path(@course)
    assert_select "form.course-start[action=?]", course_materials_path(@course) do
      assert_select "h1", text: @course.name
      assert_select "input[name='return_to'][value='path']"
      assert_select "input[type=file][name='files[]'][multiple]"
      assert_select "a[href=?]", course_path(@course, tab: "exams"), text: /Add an exam date/
      assert_select "a[href=?]", course_path(@course, tab: "details"), text: /Set class days/
      assert_select ".upload-guidance"
    end
    assert_select ".course-tabs", count: 0

    get course_path(@course, tab: "materials")
    assert_select ".course-start", count: 0
    assert_includes response.body, "Your first lesson starts here."
    assert_select ".path-empty form[action=?][enctype='multipart/form-data'][data-controller='course-file-picker']", course_materials_path(@course) do
      assert_select "input[name='return_to'][value='path']"
      assert_select "label.btn.primary", text: "Add coursework" do
        assert_select "input[type='file'][name='files[]'][multiple][aria-label='Add coursework'][accept*='application/pdf'][data-action='change->course-file-picker#submit']"
      end
    end
    assert_select ".materials-panel .materials-add summary", text: /Add/
    assert_select ".materials-weeks", text: /No materials yet/

    @course.materials.create!(file: fixture_file_upload("notes.txt", "text/plain"))
    get course_path(@course)
    assert_includes response.body, "Preparing your lessons"
    assert_select "turbo-frame##{ActionView::RecordIdentifier.dom_id(@course, :study_plan)}[data-controller='refresh-frame'][data-refresh-frame-url-value]"

    path.update!(status: :error)
    get course_path(@course)
    assert_includes response.body, "Your study plan needs attention."
    assert_select "turbo-frame##{ActionView::RecordIdentifier.dom_id(@course, :study_plan)}[data-controller='refresh-frame']", count: 0
  end

  test "updates a course" do
    patch course_path(@course), params: { row: "name", course: { name: "Advanced Physics", description: "Updated", emoji: "🔬" } }

    assert_redirected_to course_path(@course, tab: "details")
    assert_equal "Advanced Physics", @course.reload.name
    assert_equal "🔬", @course.emoji
  end

  test "saving a settings row updates the page without a reload" do
    patch course_path(@course), params: { row: "name", course: { name: "Modern Physics" } }, as: :turbo_stream

    assert_response :success
    assert_equal "Modern Physics", @course.reload.name
    assert_select "turbo-stream[action='replace'][target='course-settings']" do
      assert_select "details#settings-row-name", text: /Modern Physics/
    end
    assert_select "turbo-stream[action='replace'][target='course-context']" do
      assert_select "h1", text: "Modern Physics"
    end
    assert_select "turbo-stream[action='replace'][target='navigation-courses']", text: /Modern Physics/
    assert_select "turbo-stream[action='append'][target='flash']", text: /Saved/
  end

  test "settings validation errors stay in the open row" do
    patch course_path(@course), params: { row: "name", course: { name: "" } }, as: :turbo_stream

    assert_response :unprocessable_content
    assert_equal "Physics", @course.reload.name
    assert_select "turbo-stream[action='replace'][target='course-settings']" do
      assert_select "details#settings-row-name[open]"
      assert_select ".settings-edit-error[role='alert']", text: /Name can't be blank/
    end
  end

  test "invalid updates render errors" do
    patch course_path(@course), params: { row: "name", course: { name: "", emoji: "🔬" } }

    assert_response :unprocessable_content
    assert_select "#settings-row-name[open] .settings-edit-error", text: /Name can't be blank/
  end

  test "one user cannot open another user's course" do
    get course_path(courses(:compilers))

    assert_response :not_found
  end

  test "adding a second course explains Pro and refuses creation" do
    get new_course_path

    assert_response :success
    assert_select ".second-course h1", text: "Add a second course with Pro"
    assert_select ".second-course-head", text: /Physics/
    assert_select ".second-course-plan:not(.is-pro) .second-course-badge", text: "Your plan"
    assert_select ".second-course-plan.is-pro .second-course-price", text: /8.*USD \/ month/
    assert_select ".second-course-plan.is-pro form[action=?][method=post]", billing_checkout_path(interval: "month")
    assert_select "a.second-course-stay[href=?]", course_path(@course)
    assert_select "form.course-setup-form", count: 0

    assert_no_difference "Course.count" do
      post courses_path, params: { course: { name: "Second course" } }
    end
    assert_redirected_to new_course_path
  end

  test "the upgrade offer adds yearly billing only when it is configured" do
    with_annual_variant("1909129") do
      get new_course_path

      assert_select ".second-course-interval button[data-interval=year]", text: /Yearly.*Save 25%/
      assert_select "[data-interval=year][hidden] .second-course-price", text: /6.*72 billed yearly/
      assert_select "[data-interval=year][hidden] form[action=?]", billing_checkout_path(interval: "year")
    end

    with_annual_variant(nil) do
      get new_course_path

      assert_select ".second-course-interval", count: 0
      assert_select "form[action=?]", billing_checkout_path(interval: "year"), count: 0
      assert_select "form[action=?]", billing_checkout_path(interval: "month")
    end
  end

  test "Pro users can add another course without seeing the upgrade offer" do
    upgrade_user(@user)

    get new_course_path

    assert_response :success
    assert_select "form.course-setup-form input[name='course[name]']"
    assert_select ".second-course", count: 0
    assert_select ".upload-guidance", text: /sent to AI services/
  end

  test "course overview shows the active period final, days left and pace" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      @course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 15))
      create_period

      get course_path(@course)

      assert_response :success
      assert_select ".course-facts dt", text: "Physics final"
      assert_select ".course-facts", text: /In 5 days, Oct 15/
      assert_select ".course-facts .exam-pace.exam-pace--behind", text: "Behind"
    end
  end

  test "a course paused for the exam period says so in the overview" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      create_period(paused_course_ids: [ @course.id ])

      get course_path(@course)

      assert_response :success
      assert_select ".course-facts .course-period-paused dd", text: "Paused until after the break"
      assert_select ".course-facts .exam-pace", count: 0
    end
  end

  test "the course page shows no next class while classes are paused" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      @course.update!(class_days: [ 0, 1, 2, 3, 4, 5, 6 ], class_time: "18:00")

      get course_path(@course)
      assert_select ".course-facts dt", text: "Next class"

      create_period
      get course_path(@course)
      assert_select ".course-facts dt", text: "Next class", count: 0
    end
  end

  test "course overview keeps the period countdown out of the break and outside a period" do
    travel_to Time.utc(2026, 10, 20, 12) do
      @user.update!(study_timezone: "UTC")
      @course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 22))
      create_period

      get course_path(@course)

      assert_response :success
      assert_select ".course-facts .exam-pace", count: 0
    end

    travel_to Time.utc(2026, 11, 10, 12) do
      get course_path(@course)

      assert_response :success
      assert_select ".course-facts .exam-pace", count: 0
      assert_select ".course-facts .course-period-paused", count: 0
    end
  end

  private
    def create_period(attributes = {})
      @user.exam_periods.create!({
        starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 16),
        break_ends_on: Date.new(2026, 10, 23), daily_minutes: 120, paused_course_ids: []
      }.merge(attributes))
    end

    def with_annual_variant(value)
      base = Rails.application.credentials.lemon_squeezy
      overridden = ActiveSupport::OrderedOptions.new.update(base.to_h.merge(annual_variant_id: value))
      Rails.application.credentials.stub(:lemon_squeezy, -> { overridden }) { yield }
    end

    def material_limit(tier = :free)
      Plan.new(tier:).limit_for(:materials)
    end
end
