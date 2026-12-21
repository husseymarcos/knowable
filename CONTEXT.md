# Knowable

Knowable helps university students pass their courses using their own coursework. A student brings class materials, receives a daily study path, and learns through short HTML lessons with Nova. The goal is passing the course; there is no personal mission interview. Summaries are retired from the active study flow; saved documents retain their reader and download URLs.

## Language

**Course**: A subject a student is studying, holding its materials, summaries, learning path, and exams. Each course selects its own teaching language (English or Spanish). New summaries and lessons retain their generation language for reader controls and Nova, even if the course language later changes.

**Material**: One uploaded source file inside a course, of a type Knowable can read.

**Summary**: A structured study document generated from a course's materials, a requested topic, or both. A Summary need not be short and is separate from a Lesson.

**LearningPath**: An ordered set of course abilities and source context used to generate and schedule teaching. In student-facing copy, “study path” or “study plan.”

**StudySession**: A dated topic to learn, practice, or review. Completing one records participation, not demonstrated understanding.

**StudyDay**: A student's study plan for a selected calendar date, including its next unfinished topic, planned minutes, upcoming study and coursework needing attention. Today, its two-week calendar and the "This week" card use the student's study timezone, even when the selected date is different.

**Week card**: The "This week" card. Rotates through up to one entry per weekday up to today, each drawn from a different record (the week's plan, a recall question, progress, something to practice, a source file, something demonstrated, next week); the progress fallback appears once and is skipped when it would say nothing has been done. The student can hide the card for the rest of the week. On a course page it covers only that course.

**Focus block**: A timed study block started from a ready lesson. It can lock the student to that lesson until it ends and can play generated lo-fi music; breaks follow each block. It stays in the browser and is never saved.

**Progress**: How far a course's LearningPath has come, as the study surfaces read it: the lesson total, how many are completed, the minutes remaining, the next topic in plan order (unscheduled topics last), the course's study state (error, preparing, completed, active, waiting or needs coursework) and its next exam.

**Study clock**: A student's today and current time in their study timezone, and the term phase that day falls in: semester, exam period or break. Every study surface in one request reads the same clock.

**Class meetings**: When a course's classes meet, from its class days and class time. Days inside an exam period or its break have no meetings.

**Today's mode**: The layout Today gives the selected day: welcome (no courses), break, exam day, exam period or semester.

**Lesson**: A short, tightly scoped HTML document teaching one achievable thing using the teach skill's approach. Saved revisions retain earlier content and exercise context.

**Nova**: Knowable's teacher and mascot, available inside lessons to answer questions and revise selected explanations.

**Attempt**: A saved response to a particular version of a lesson's exercise, including reveal context and provisional feedback.

**LearningRecord**: Evidence-linked insight, reported prior knowledge, or a correction that guides future teaching. Merely reading material is not learning evidence.

**Exam**: A course assessment with a date and optional assessed topic scope. Dates can be supplied after studying begins.

**ExamPeriod**: A student's dedicated study period between classes and the break that follows it, started by hand from the Calendar. It holds the period dates, the daily study budget, and the courses paused because they have no final. Each period stays as history after its break ends.

**Plan**: A user's account tier — Free or Pro — that sets access allowances.
_Avoid_: Subscription, Entitlements, Limits. Use LearningPath for the teaching concept; do not reuse the Plan model name.
