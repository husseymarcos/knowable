module SummariesHelper
  def summary_inline(text)
    escaped = ERB::Util.html_escape(text.to_s)
    return escaped if text.instance_of?(String) && text.ascii_only? && !text.match?(/[[:cntrl:]<>&"'`*]/)

    sanitize escaped.gsub(/`([^`]+)`|\*\*(.+?)\*\*/) { $1 ? "<code>#{$1}</code>" : "<strong>#{$2}</strong>" }
  end

  # ponytail: lexer guessed from the code itself; falls back to plain text when the guess misses
  def summary_code(block)
    code = block.code.to_s
    language = block.language.to_s
    key = [ "summary-code-v1", language, Digest::SHA256.hexdigest(code) ]
    Rails.cache.fetch(key, expires_in: 30.days) do
      lexer = (language.presence && Rouge::Lexer.find(language)) ||
              (Rouge::Lexer.guess(source: code) rescue nil) || Rouge::Lexers::PlainText
      Rouge.highlight(code, lexer, "html")
    end.html_safe
  end
end
