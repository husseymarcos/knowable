require "pathname"
require "yaml"

module Checks
  # Keeps agent-facing text classified and bounded. Enforceable behavior lives in
  # tests and checks; this guard only prevents prose from silently regrowing.
  class AgentContext
    EXCLUDED_DIRECTORIES = %w[.git coverage log node_modules public storage tmp vendor].freeze

    attr_reader :errors

    def initialize(root)
      @root = Pathname(root)
      @errors = []
    end

    def check
      @errors = []
      manifest = load_yaml("config/agent_context.yml")
      return errors unless manifest
      check_documents(manifest)
      check_surfaces(load_yaml("config/surfaces.yml"))
      errors
    end

    def markdown_files
      Dir.glob(@root.join("**/*.md")).filter_map do |file|
        relative = Pathname(file).relative_path_from(@root).to_s
        next if relative.split("/").any? { |part| EXCLUDED_DIRECTORIES.include?(part) }

        relative
      end.sort
    end

    private
      def check_documents(manifest)
        documents = manifest.fetch("documents", {})
        documents.each do |path, metadata|
          file = @root.join(path)
          unless file.file?
            errors << "#{path}: missing document"
            next
          end
          unless metadata.is_a?(Hash) && metadata["role"].to_s != ""
            errors << "#{path}: missing role"
          end
          budget = metadata.is_a?(Hash) ? metadata["budget"] : nil
          unless budget.is_a?(Integer) && budget.positive?
            errors << "#{path}: missing byte budget"
            next
          end
          errors << "#{path}: #{file.size} bytes exceeds #{budget}-byte budget" if file.size > budget
        end

        (markdown_files - documents.keys).each do |path|
          errors << "#{path}: unclassified agent-facing document (add it to config/agent_context.yml)"
        end
      end

      def check_surfaces(manifest)
        return unless manifest

        manifest.fetch("surfaces").each do |surface|
          paths = surface.fetch("start", []) + surface.fetch("browser", [])
          paths.each do |label, path|
            errors << "config/surfaces.yml: #{surface["change"]}: missing #{label}: #{path}" unless @root.join(path).exist?
          end
        end
      end

      def load_yaml(path)
        YAML.load_file(@root.join(path))
      rescue Errno::ENOENT
        errors << "#{path}: missing manifest"
        nil
      rescue Psych::SyntaxError => error
        errors << "#{path}: #{error.message}"
        nil
      end
  end
end
