require "crass"
require "pathname"
require "digest"

module Checks
  class Frontend
    ROOT_STYLESHEETS = %w[base shell auth marketing onboarding sample-lesson lesson_print summary_print].freeze
    GROUPING_RULES = %w[media scope supports container layer keyframes -webkit-keyframes].freeze
    DECLARATION_RULES = %w[font-face page property].freeze
    DELIMITERS = { "{" => "}", "[" => "]", "(" => ")", "function" => ")" }.freeze
    THEMED_STYLESHEETS = %r{\A(?:components/|features/|shell\.css\z|sample-lesson\.css\z)}
    NAMED_COLORS = { "white" => "ffffff", "black" => "000000" }.freeze

    attr_reader :errors

    def initialize(root)
      @root = Pathname(root)
      @errors = []
    end

    def check
      stylesheets = @root.join("app/assets/stylesheets")
      cache = @root.join("tmp/agent-check/frontend")
      previous = cached_checks(cache)
      version = [ RUBY_DESCRIPTION, Gem.loaded_specs.fetch("crass").version, Digest::SHA256.file(__FILE__).hexdigest ]
      checked = stylesheets.glob("**/*.css").map do |path|
        relative = path.relative_path_from(stylesheets).to_s
        source = path.read
        key = Digest::SHA256.hexdigest([ *version, relative, source ].join("\0"))
        next key if previous.include?(key)

        unless relative.match?(%r{\A(?:components|features)/[a-z][a-z_-]*\.css\z}) || ROOT_STYLESHEETS.include?(path.basename(".css").to_s) && path.dirname == stylesheets
          errors << "#{path}: put new styles in components/ or features/"
        end
        check_css(path, source, themed: relative.match?(THEMED_STYLESHEETS))
        key
      end
      save_checks(cache, checked) if errors.empty? && checked != previous
      @root.join("app/views/layouts").glob("*.erb").each do |path|
        next if path.basename.to_s == "_analytics.html.erb"
        errors << "#{path}: move inline browser behavior into a controller or module" if path.read.match?(/<script\b(?![^>]*\bsrc=)/)
      end
      errors
    end

    def check_css(path, source, themed:)
      stack = []
      Crass::Tokenizer.tokenize(source).each do |token|
        type = token[:node].to_s
        if DELIMITERS.key?(type)
          stack << DELIMITERS.fetch(type)
        elsif DELIMITERS.values.include?(type) && stack.pop != type
          errors << "#{path}: unmatched #{type}"
        end
      end
      errors << "#{path}: unclosed CSS delimiter" if stack.any?
      rules = Crass.parse(source)
      inspect_rules(rules, path)
      check_theme_colors(path, rules) if themed
    end

    # A fixed dark text or light surface disappears in the opposite theme unless
    # the same rule also fixes the color it sits on. Use base.css tokens instead.
    def check_theme_colors(path, rules)
      each_style_rule(rules) do |rule|
        colors = rule[:children].select { |node| node[:node] == :property }.to_h { |node| [ node[:name], node[:value].to_s.strip ] }
        selector = rule.dig(:selector, :value).to_s.strip
        surface = colors["background"] || colors["background-color"]
        if (hex = fixed_color(colors["color"])) && luminance(hex) < 0.1 && !fixed_color(surface)
          errors << "#{path}: #{selector} sets dark text #{colors["color"]}; use a theme token such as var(--color-ink)"
        end
        if (hex = fixed_color(surface)) && luminance(hex) > 0.85 && !fixed_color(colors["color"])
          errors << "#{path}: #{selector} sets a light surface #{surface}; use a theme token such as var(--color-surface)"
        end
      end
    end

    private
      def cached_checks(cache)
        cache.readlines(chomp: true)
      rescue SystemCallError
        []
      end

      def save_checks(cache, keys)
        cache.dirname.mkpath
        cache.write(keys.join("\n"))
      rescue SystemCallError
        # A read-only checkout can still run the checks.
      end

      def each_style_rule(nodes, &block)
        nodes.each do |node|
          if node[:node] == :style_rule
            yield node
            each_style_rule(node[:children], &block)
          elsif node[:node] == :at_rule && node[:block] && GROUPING_RULES.include?(node[:name])
            next if node[:name] == "media" && Crass::Parser.stringify(node[:prelude]).strip == "print"
            each_style_rule(Crass::Parser.parse_rules(node[:block]), &block)
          end
        end
      end

      def fixed_color(value)
        return unless value
        value = value.sub(/\s*!important\z/, "").strip.downcase
        hex = NAMED_COLORS.fetch(value) { value[/\A#(\h{3}|\h{6})\z/, 1] }
        return unless hex
        hex.length == 3 ? hex.chars.map { |char| char * 2 }.join : hex
      end

      def luminance(hex)
        red, green, blue = hex.scan(/../).map do |pair|
          channel = pair.to_i(16) / 255.0
          channel <= 0.03928 ? channel / 12.92 : ((channel + 0.055) / 1.055)**2.4
        end
        0.2126 * red + 0.7152 * green + 0.0722 * blue
      end

      def inspect_rules(nodes, path)
        nodes.each do |node|
          case node[:node]
          when :error, :bad_string, :bad_url
            errors << "#{path}: invalid CSS #{node[:value]}"
          when :style_rule
            inspect_rules(node.fetch(:children), path)
          when :at_rule
            if node[:name] == "import"
              errors << "#{path}: select stylesheets in LayoutsHelper instead of @import"
            elsif node[:block]
              if GROUPING_RULES.include?(node[:name])
                inspect_rules(Crass::Parser.parse_rules(node[:block]), path)
              elsif DECLARATION_RULES.include?(node[:name])
                inspect_rules(Crass.parse_properties(node[:block]), path)
              else
                errors << "#{path}: unsupported @#{node[:name]}; add its parser context to the frontend check"
              end
            end
          end
        end
      end
  end
end
