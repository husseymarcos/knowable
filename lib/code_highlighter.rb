require "strscan"

# Small syntax highlighter emitting the Rouge token classes the summary
# stylesheet already colors (.kd keywords, .nc declared/class names,
# .s strings, .mi numbers, .c1/.cm comments, .nt markup tags).
# Unknown or untagged languages render as escaped plain text.
module CodeHighlighter
  ALIASES = {
    "js" => "javascript", "ts" => "typescript", "jsx" => "javascript", "tsx" => "typescript",
    "py" => "python", "rb" => "ruby", "sh" => "bash", "shell" => "bash", "zsh" => "bash",
    "c++" => "cpp", "cplusplus" => "cpp", "c#" => "csharp", "golang" => "go",
    "yml" => "yaml", "htm" => "html", "md" => "markdown"
  }.freeze

  C_LIKE = %w[java c cpp csharp javascript typescript go rust swift kotlin scala php].freeze

  KEYWORDS = {
    "java" => %w[abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new package private protected public record return short static strictfp super switch synchronized this throw throws transient try var void volatile while yield sealed permits],
    "javascript" => %w[async await break case catch class const continue debugger default delete do else export extends false finally for from function get if import in instanceof let new null of return set static super switch this throw true try typeof var void while with],
    "typescript" => %w[abstract as async await break case catch class const continue debugger declare default delete do else enum export extends false finally for from function get if implements import in instanceof interface let new null of override private protected public readonly return set static super switch this throw true try type typeof var void while with],
    "c" => %w[auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile],
    "cpp" => %w[auto bool break case catch char class const consteval constexpr continue default delete do double else enum explicit export extern false float for friend goto if inline int long mutable namespace new noexcept null operator private protected public register reinterpret_cast const_cast static_cast dynamic_cast return short signed sizeof static struct switch template this throw true try typedef typeid typename union unsigned using virtual void volatile while override final],
    "csharp" => %w[abstract as async await base bool break byte case catch char checked class const continue decimal default delegate do double else enum event explicit extern false finally fixed float for foreach goto if implicit in int interface internal is lock long namespace new null object operator out override params private protected public readonly record ref return sbyte sealed short sizeof stackalloc static string struct switch this throw true try typeof uint ulong unchecked unsafe ushort using var virtual void volatile while],
    "go" => %w[break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var],
    "rust" => %w[as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while],
    "swift" => %w[associatedtype class deinit enum extension fileprivate func import init inout internal let open operator private precedencegroup protocol public rethrows static struct subscript typealias var break case catch continue default defer do else fallthrough for guard if in repeat return throw switch where while as Any false nil self Self super true try guard],
    "kotlin" => %w[abstract actual annotation as break by catch class companion const constructor continue crossinline data do dynamic else enum expect external false final finally for fun if import in infix init inline inner interface internal is it lateinit nested null object open operator out override package private protected public reified return sealed static super suspend tailrec this throw to true try typealias typeof var vararg virtual volatile when while],
    "scala" => %w[abstract case catch class def do else extends false final finally for forSome if implicit import lazy match new null object override package private protected return sealed static super this throw trait try true type val var while with yield],
    "php" => %w[abstract and as break callable case catch class const continue declare default do echo else elseif empty enddeclare endfor endforeach endif endswitch endwhile extends final finally fn for foreach function global goto if implements include include_once instanceof insteadof interface isset list match namespace new or print private protected public readonly require require_once return static switch throw trait try use var while xor yield],
    "python" => %w[and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield],
    "ruby" => %w[alias and begin BEGIN break case class def defined do else elsif end END ensure false for if in module next nil not or redo rescue retry return self super then true undef unless until when while yield],
    "sql" => %w[select from where insert into values update set delete create table drop alter join left right full inner outer cross on group by order having limit offset as and or not null primary key foreign references index view union all distinct between like exists case when then else end],
    "bash" => %w[if then else elif fi for while until do done case esac function in select time],
    "yaml" => %w[],
    "json" => %w[true false null]
  }.freeze

  CONSTANTS = %w[True False None].freeze
  CLASS_DECLARERS = %w[class interface enum struct trait protocol record type].freeze
  FUNCTION_DECLARERS = %w[def fn func function fun].freeze
  HASH_COMMENT = %w[python ruby bash yaml].freeze
  MARKUP = %w[html xml].freeze

  def self.highlight(code, language)
    lang = normalize(language)
    return ERB::Util.html_escape(code) unless lang && KEYWORDS.key?(lang) || MARKUP.include?(lang)

    scanner = StringScanner.new(code)
    out = +""
    previous_word = nil
    until scanner.eos?
      if MARKUP.include?(lang) && (text = scan_markup(scanner))
        out << text
        previous_word = nil
        next
      end
      if (text = scan_comment(scanner, lang))
        out << span("cm", text) && next
      end
      if (text = scanner.scan(/"""[\s\S]*?"""|'''[\s\S]*?'''|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`/))
        out << span("s", text)
        previous_word = nil
        next
      end
      if (text = scanner.scan(/\b0[xX][0-9a-fA-F_]+\b|\b\d[\d_]*(\.\d+)?([eE][+-]?\d+)?\b/))
        out << span("mi", text)
        previous_word = nil
        next
      end
      if (word = scanner.scan(/[A-Za-z_][A-Za-z0-9_]*/))
        out << word_span(word, lang, previous_word)
        previous_word = word
        next
      end
      char = scanner.getch
      out << ERB::Util.html_escape(char)
      previous_word = nil unless char.match?(/\s/)
    end
    out.html_safe
  end

  def self.normalize(language)
    lang = language.to_s.strip.downcase
    return nil if lang.empty? || %w[text txt plain plaintext].include?(lang)

    ALIASES.fetch(lang, lang)
  end

  def self.span(css_class, text)
    %(<span class="#{css_class}">#{ERB::Util.html_escape(text)}</span>)
  end

  def self.word_span(word, lang, previous_word)
    if previous_word && CLASS_DECLARERS.include?(previous_word)
      span("nc", word)
    elsif previous_word && FUNCTION_DECLARERS.include?(previous_word)
      span("nf", word)
    elsif CONSTANTS.include?(word) && lang == "python"
      span("nb", word)
    elsif KEYWORDS.fetch(lang, []).include?(lang == "sql" ? word.downcase : word)
      span("kd", word)
    elsif C_LIKE.include?(lang) && word.match?(/\A[A-Z][A-Za-z0-9_]*\z/)
      span("nc", word)
    else
      ERB::Util.html_escape(word)
    end
  end

  def self.scan_comment(scanner, lang)
    if (text = scanner.scan(%r{/\*(?:.|\n)*?\*/}))
      return text
    end
    if HASH_COMMENT.include?(lang) && (text = scanner.scan(/#[^\n]*/))
      return text
    end
    if lang == "sql" && (text = scanner.scan(/--[^\n]*/))
      return text
    end
    if C_LIKE.include?(lang) && (text = scanner.scan(%r{//[^\n]*}))
      return text
    end
    nil
  end

  def self.scan_markup(scanner)
    if (text = scanner.scan(/<!--(?:.|\n)*?-->/))
      return span("c1", text)
    end
    if scanner.scan(/<\/?/)
      closing = scanner.peek(1) == "/"
      name = scanner.scan(/[A-Za-z][A-Za-z0-9-]*/)
      return ERB::Util.html_escape("<#{closing ? "/" : ""}") unless name

      return ERB::Util.html_escape("<#{closing ? "/" : ""}") + span("nt", name)
    end
    nil
  end
end
