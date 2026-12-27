require "test_helper"

class ResendDeliveryTest < ActiveSupport::TestCase
  setup do
    @old_transport = ResendDelivery.instance_variable_get(:@transport)
    @old_api_key = ResendDelivery.instance_variable_get(:@api_key)
    ResendDelivery.api_key = "re_test"
  end

  teardown do
    ResendDelivery.instance_variable_set(:@transport, @old_transport)
    ResendDelivery.instance_variable_set(:@api_key, @old_api_key)
  end

  test "delivers a multipart mail as text and html and records the message id" do
    captured = nil
    ResendDelivery.transport = ->(payload, key) { captured = [ payload, key ]; { "id" => "email_123" } }
    mail = build_multipart_mail

    response = ResendDelivery.new.deliver!(mail)

    assert_equal({ "id" => "email_123" }, response)
    assert_equal "email_123", mail.message_id
    payload, key = captured
    assert_equal "re_test", key
    assert_equal [ "Knowable <hello@updates.knowablestudy.com>" ], payload["from"] if payload["from"].is_a?(Array)
    assert_equal [ users(:ada).email ], payload["to"]
    assert_equal "Confirm your Knowable email", payload["subject"]
    assert_includes payload["html"], "Confirm"
    assert_includes payload["text"], "Confirm"
  end

  test "a missing API key raises before any request" do
    ResendDelivery.api_key = ""
    called = false
    ResendDelivery.transport = ->(*_) { called = true; {} }

    assert_raises(ResendDelivery::Error) { ResendDelivery.new.deliver!(build_multipart_mail) }
    assert_not called
  end

  private
    def build_multipart_mail
      ConfirmationMailer.email_confirmation(users(:ada), "token123").tap do |mail|
        mail.from = "Knowable <hello@updates.knowablestudy.com>"
      end
    end
end
