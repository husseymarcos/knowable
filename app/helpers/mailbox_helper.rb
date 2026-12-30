# Links straight to a student's webmail, for the providers where that works.
module MailboxHelper
  Mailbox = Data.define(:name, :url, :spam_url)
  SENDER = "updates.knowablestudy.com"

  def mailbox_for(email)
    case email.to_s.split("@").last
    when "gmail.com", "googlemail.com"
      Mailbox.new("Gmail", gmail_search(email, "in:anywhere"), gmail_search(email, "in:spam"))
    when /\A(outlook|hotmail|live)\./
      Mailbox.new("Outlook", "https://outlook.live.com/mail/0/inbox", "https://outlook.live.com/mail/0/junkemail")
    when /\Ayahoo\./
      Mailbox.new("Yahoo Mail", "https://mail.yahoo.com/", nil)
    when "icloud.com", "me.com"
      Mailbox.new("iCloud Mail", "https://www.icloud.com/mail", nil)
    end
  end

  private
    # Gmail knows the account without its +tag. Searching everywhere also finds the email in spam.
    def gmail_search(email, where)
      account = email.sub(/\+[^@]*/, "")
      "https://mail.google.com/mail/?#{{ authuser: account }.to_query}#search/#{ERB::Util.url_encode("#{where} from:#{SENDER}")}"
    end
end
