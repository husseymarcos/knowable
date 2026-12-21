class ExamPeriodsController < ApplicationController
  before_action :set_exam_period, only: %i[update destroy end_early]

  def create
    persist(Current.user.exam_periods.new, notice: t("study.exam_period.started_notice"))
  end

  def update
    persist(@exam_period, notice: t("study.exam_period.updated_notice"))
  end

  # Ending early starts the break now instead of after the last final.
  def end_early
    if @exam_period.end_early!
      redirect_to calendar_path(month: @exam_period.ends_on.strftime("%Y-%m"), date: @exam_period.ends_on.iso8601),
        notice: t("study.exam_period.ended_notice")
    else
      redirect_to calendar_path, alert: @exam_period.errors.full_messages.to_sentence
    end
  end

  def destroy
    @exam_period.destroy!
    redirect_to calendar_path, notice: t("study.exam_period.turned_off_notice")
  end

  private
    def persist(period, notice:)
      period.configure!(
        starts_on: period_params[:starts_on],
        ends_on: period_params[:ends_on],
        break_weeks: period_params[:break_weeks],
        daily_minutes: period_params[:daily_minutes],
        finals: finals_params
      )

      redirect_to calendar_path(month: period.starts_on.strftime("%Y-%m"), date: period.starts_on.iso8601),
        notice: notice
    rescue ActiveRecord::RecordInvalid => error
      redirect_to calendar_path, alert: error.record.errors.full_messages.to_sentence
    end

    def period_params
      @period_params ||= params.expect(exam_period: %i[starts_on ends_on break_weeks daily_minutes])
    end

    # Each course row submits its final date and switch state. Dates stay as
    # submitted strings; ExamPeriod parses them.
    def finals_params
      raw = params.fetch(:finals, {})
      raw = raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)
      return {} unless raw.is_a?(Hash)

      raw.each_with_object({}) do |(course_id, row), result|
        row = row.to_unsafe_h if row.respond_to?(:to_unsafe_h)
        next unless row.is_a?(Hash)

        result[course_id.to_i] = {
          date: row["date"] || row[:date],
          has_final: (row["has_final"] || row[:has_final]).to_s == "1"
        }
      end
    end

    def set_exam_period
      @exam_period = Current.study_clock.exam_period
      return if @exam_period

      redirect_to calendar_path, alert: t("study.exam_period.none_notice")
    end
end
