# Architecture and navigation

Read [CONTEXT.md](CONTEXT.md) for domain language. This guide maps changes to
owners and calls out side effects that a filename alone cannot reveal.

## Finding the right owner

Run `bin/agent-map` for the change areas, start paths and related browser
behavior; pass a term to narrow it (`bin/agent-map calendar`). The manifest is
[config/surfaces.yml](config/surfaces.yml), and `bin/check-agent-context` verifies
every path. Reusable controls live in [component CSS](app/assets/stylesheets/components).
[The stylesheet guide](app/assets/stylesheets/README.md) explains loading order
and the standalone page and export styles.

## Layout and browser boundaries

[LayoutsHelper](app/helpers/layouts_helper.rb) selects the surface, stylesheet
list and shell in one place. [The application layout](app/views/layouts/application.html.erb)
provides the document envelope and flash messages:

- Workspace: authenticated screens and the public sample lesson use the
  [workspace shell](app/views/layouts/_workspace.html.erb). Pages declare
  topbar and layout chrome through `content_for` slots (`:topbar_back`,
  `:page_actions`, `:topbar_menu_items`, `:topbar_dialogs`, `:workspace_class`,
  `:workspace_navigation`, `:workspace_topbar`) resolved by
  [LayoutsHelper](app/helpers/layouts_helper.rb).
- Documents: public lessons, shared summaries and the sample summary use the
  [document shell](app/views/layouts/_document.html.erb).
- Standalone: marketing (including pricing, comparisons, study-plan guides and
  privacy), authentication and onboarding render their own page frame through the
  [standalone shell](app/views/layouts/_standalone.html.erb).
- Offline lesson HTML and summary PDFs keep their export templates and isolated
  print styles. They do not use the workspace shell.

Element-bound browser behavior starts in [Stimulus controllers](app/javascript/controllers).
The app-shell and landing controllers own mounting and cleanup of specialized
[UI modules](app/javascript/ui). They destroy behavior before Turbo caches a page
and on disconnect. There is no second global Turbo mounting dispatcher.

[Sidebar state](app/javascript/sidebar_state.js) and
[theme state](app/javascript/theme_state.js) own the prepaint `localStorage`
contracts for sidebar width/collapse and Light/Dark theme selection. Classic
scripts apply them before first paint; shell interactions and the
[theme controller](app/javascript/controllers/theme_controller.js) call the same
read/write functions. Storage failure falls back to an open sidebar and system or
light theme. Keep these small prepaint exceptions here; new interactions belong
in a controller. Analytics is isolated in its own
[head partial](app/views/layouts/_analytics.html.erb).

## Workflows and side effects

### Coursework to lessons

1. [MaterialsController](app/controllers/materials_controller.rb) submits files to
   [Material::Intake](app/models/material/intake.rb), which owns admission and
   validation before creating records.
2. [Material](app/models/material.rb) queues generation after creation.
   [GenerateJob](app/jobs/generate_job.rb) calls the record's `generate!` method;
   material processing delegates extraction/indexing to
   [Course::Index](app/models/course/index.rb) and
   [Material::Extraction](app/models/material/extraction.rb).
3. Successful indexing queues
   [SyncCourseLearningPathJob](app/jobs/sync_course_learning_path_job.rb).
   [LearningPath::Synchronization](app/models/learning_path/synchronization.rb)
   decides whether to create a path, reconcile files, or propose/apply coursework
   additions. Course creation also calls synchronization; selecting a topic or
   files enters through [LearningPathsController](app/controllers/learning_paths_controller.rb).
4. [LearningPath](app/models/learning_path.rb) generates milestones, publishes
   study sessions in a batch, then notifies synchronization.
   [PrepareLessonsJob](app/jobs/prepare_lessons_job.rb) prepares lessons. Each
   [Lesson](app/models/lesson.rb) queues its own generation.

Implicit model side effects to keep in mind when creating or modifying records:

- [Course](app/models/course.rb) calls `sync_learning_path!` in
  `after_create_commit`, which auto-creates a [LearningPath](app/models/learning_path.rb)
  on commit.
- [LessonRevision](app/models/lesson_revision.rb) synchronously indexes lesson
  headings, body text, and fuzzy tokens into SQLite FTS5 via
  [LessonSearch](app/models/lesson_search.rb) on create and update.

[Generatable](app/models/concerns/generatable.rb) owns claiming, retry eligibility
and publication for generated records. Provider calls run outside publication
locks; publication verifies the generation token so superseded work cannot
replace newer output. Keep that boundary intact when editing workflows.
[AI adapters](app/models/ai) own provider contracts; teaching instructions live in
[the teaching skill](config/skills/teach/SKILL.md).

### Practice to future study

[AttemptsController](app/controllers/attempts_controller.rb) saves a response to a
specific lesson revision. [Attempt](app/models/attempt.rb) generates provisional
feedback and, for an unrevealed response with an insight, publishes learning
evidence and passes the outcome to
[StudySchedule](app/models/study_schedule.rb). The schedule decides whether to
create review or practice sessions. [Lesson::Practice](app/models/lesson/practice.rb)
assembles reader task state; it does not own scheduling policy. Exercise reveals
remain distinct from unassisted attempts.

### Schedule rebuild triggers

Each model the planner reads declares its inputs with `schedule_inputs` from
[ScheduleInput](app/models/concerns/schedule_input.rb). Saving a change to one of
them, or destroying the record, calls StudySchedule.invalidate. Search
`schedule_inputs` for the current owners and columns.

Outside a batch, an invalidation rebuilds at once, inside the save's transaction.
An operation that changes several inputs wraps them in StudySchedule.batch, which
rebuilds each touched student once when the outermost block ends, still inside any
surrounding transaction: session publication, `ExamPeriod#configure!` and
`Exam#record_check_in!` do this. Association destruction never rebuilds; the
parent's destroy covers it. Assigning a scheduled date does not trigger another
rebuild. Daily freshness is checked by `StudySchedule#refresh!`. Each rebuild emits
a `rebuild.study_schedule` notification. The
[schedule input tests](test/models/schedule_input_test.rb) pin these counts,
nesting and rollback behavior; change the declaration and the test together.

Changing these inputs can alter locks, transaction boundaries and when other
courses move. Trace both the caller and the batch before moving a rebuild.

### The student's clock

[StudyClock](app/models/study_clock.rb) owns "today" in the student's study
timezone and the term phase (semester, exam period or break) read from the
current [ExamPeriod](app/models/exam_period.rb). Requests use
`Current.study_clock`; jobs build their own. Read models (StudyDay,
Calendar::Month, Course::Overview, the planner) take a clock instead of
computing today or the phase themselves. [ClassMeetings](app/models/class_meetings.rb)
answers when a course meets and skips paused days, so Today, the Calendar, the
course page, reminders and the planner agree. [Progress](app/models/progress.rb)
answers how far each course has come, for one course or a batch.

## Validation

[bin/agent-check](bin/agent-check) runs the CI groups defined in
[config/checks.rb](config/checks.rb). [Focused tests](bin/test) and the full runner
use [isolated runs](lib/checks/run.rb) with separate SQLite databases, upload
storage, advisory databases and logs. Tool caches remain shared; the runner prints
the retained run's log directory. Use `bin/agent-check --group GROUP` and read
[config/checks.rb](config/checks.rb) for the exact group commands.

Navigation is checked by `bin/check-local-references`; agent-facing document
budgets and the surface map are checked by `bin/check-agent-context`. CSS syntax
and file boundaries are checked by `bin/check-frontend`. Browser-state cleanup,
icon registration and the lesson widget contract are covered by the
[JavaScript tests](test/javascript) and [helper tests](test/helpers). Domain changes
follow the matching namespace in [model tests](test/models). Run Chrome/Ferrum
tests outside the macOS command sandbox as described in [AGENTS.md](AGENTS.md).
