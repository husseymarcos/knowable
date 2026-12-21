class NovaMessagesController < ApplicationController
  rate_limit to: 10, within: 1.minute,
    by: -> { Current.user&.id || request.remote_ip },
    store: RATE_LIMIT_STORE, only: :create

  def create
    lesson = Current.user.lessons.find(params[:lesson_id])
    return head :conflict unless lesson.ready?
    message = lesson.nova_messages.new(params.expect(nova_message: %i[request_text selected_text section_index]))
    if params[:intent] == "report" && message.request_text.present?
      message.request_text = "#{I18n.t("study.report_issue_prompt", locale: lesson.reading_language)}\n#{message.request_text}"
    end
    message.base_revision = lesson.current_revision
    if params[:intent] == "report"
      if message.save
        redirect_to lesson_path(lesson, anchor: "nova"), notice: I18n.t("study.nova_request_saved", locale: lesson.reading_language)
      else
        redirect_to lesson_path(lesson, anchor: "nova"), alert: message.errors.full_messages.to_sentence
      end
      return
    end
    if message.save
      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: [
            turbo_stream.append("nova-messages", partial: "nova_messages/message", locals: { nova_message: message, lesson: lesson }),
            turbo_stream.replace("nova-request-form", partial: "lessons/nova_composer", locals: { lesson: lesson })
          ]
        end
        format.html { redirect_to lesson_path(lesson, anchor: "nova"), notice: I18n.t("study.nova_request_saved", locale: lesson.reading_language) }
      end
    else
      respond_to do |format|
        format.turbo_stream { head :unprocessable_content }
        format.html { redirect_to lesson_path(lesson, anchor: "nova"), alert: message.errors.full_messages.to_sentence }
      end
    end
  end

  def retry
    message = Current.user.lessons.find(params[:lesson_id]).nova_messages.find(params[:id])
    message.retry_later
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.replace(message, partial: "nova_messages/message", locals: { nova_message: message, lesson: message.lesson }) }
      format.html { redirect_to lesson_path(message.lesson, anchor: "nova") }
    end
  end
end
