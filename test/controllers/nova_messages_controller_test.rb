require "test_helper"

class NovaMessagesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    @lesson = create_ready_lesson
  end

  test "retrying an errored answer swaps the message back to a placeholder" do
    message = @lesson.nova_messages.create!(base_revision: @lesson.current_revision, request_text: "Explain", status: :error, error_message: "Nova could not answer.")

    post retry_lesson_nova_message_path(@lesson, message), headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :success
    assert_select "turbo-stream[action='replace'][target=?]", "nova_message_#{message.id}"
    assert_match "Working on it", response.body
    assert message.reload.pending?
  end
end
