require "test_helper"

class MailboxHelperTest < ActionView::TestCase
  test "Gmail opens the right account on our email, wherever it landed" do
    mailbox = mailbox_for("ada+study@gmail.com")

    assert_equal "Gmail", mailbox.name
    assert_equal "https://mail.google.com/mail/?authuser=ada%40gmail.com#search/in%3Aanywhere%20from%3Aupdates.knowablestudy.com", mailbox.url
    assert_includes mailbox.spam_url, "in%3Aspam"
  end

  test "other known providers open, and unknown ones have no link" do
    assert_equal "Outlook", mailbox_for("ada@hotmail.com").name
    assert_equal "Yahoo Mail", mailbox_for("ada@yahoo.com.ar").name
    assert_equal "iCloud Mail", mailbox_for("ada@icloud.com").name
    assert_nil mailbox_for("ada@university.edu")
  end
end
