require "test_helper"

class NovaMessagesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    @lesson = create_ready_lesson
  end

  test "sending a message appends it and a working placeholder without navigating" do
    assert_difference "@lesson.nova_messages.count", 1 do
      post lesson_nova_messages_path(@lesson),
        params: { nova_message: { request_text: "Why does this work?" } },
        headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action='append'][target='nova-messages']"
    assert_select "turbo-stream[action='replace'][target='nova-request-form']"
    message = @lesson.nova_messages.last
    assert_match "nova_message_#{message.id}", response.body
    assert_match "Why does this work?", response.body
    assert_match "Working on it", response.body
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
