# Preloads only the JavaScript a rendered page uses.
#
# The importmap preloads Turbo, Stimulus and the entry point on every page. Stimulus
# controllers and the ui/ modules they import are pinned with preload: false and load
# lazily, so this helper reads the page's data-controller attributes and emits
# modulepreload tags for those controllers and everything they import. Without it the
# browser would discover them one import at a time after Stimulus starts.
module JavascriptPreloadHelper
  # Stimulus needs these on every page; they are not data-controller names.
  STIMULUS_MODULES = %w[ controllers controllers/application ].freeze
  CONTROLLER_ATTRIBUTE = /\bdata-controller="([^"]*)"/
  STATIC_IMPORT = /^\s*import\s+(?:[^"';]*?\s+from\s+)?["']([^"']+)["']/

  def javascript_page_preload_tags(html)
    modules = STIMULUS_MODULES + html.to_s.scan(CONTROLLER_ATTRIBUTE).flatten.flat_map(&:split).map { |name| controller_module(name) }
    graph = JavascriptPreloadHelper.module_graph
    paths = JavascriptPreloadHelper.imported_closure(modules, graph).filter_map { |name| graph.dig(name, :path) }
    javascript_module_preload_tag(*paths.map { |path| asset_path(path) })
  end

  # Mirrors controllerFilename in @hotwired/stimulus-loading.
  def controller_module(name)
    "controllers/#{name.gsub("--", "/").tr("-", "_")}_controller"
  end

  class << self
    # Lazily loaded modules reachable from +modules+ through static imports. Modules the
    # importmap already preloads, and names without a pin, are left out.
    def imported_closure(modules, graph)
      seen = Set.new
      pending = modules.select { |name| graph.key?(name) }
      while (name = pending.shift)
        next unless seen.add?(name)
        pending.concat(graph.dig(name, :imports).select { |dependency| graph.key?(dependency) })
      end
      seen.to_a
    end

    # { module name => { path:, imports: } } for every pin with preload: false that
    # resolves to a local asset. Cached unless code reloading is on.
    def module_graph
      return build_module_graph if Rails.application.config.enable_reloading

      @module_graph ||= build_module_graph
    end

    private
      def build_module_graph
        packages = Rails.application.importmap.send(:expanded_packages_and_directories)
        packages.each_value.with_object({}) do |package, graph|
          next unless package.preload == false

          asset = Rails.application.assets.load_path.find(package.path)
          next unless asset

          graph[package.name] = { path: package.path, imports: static_imports(asset.content) }
        end
      end

      def static_imports(source)
        source.scan(STATIC_IMPORT).flatten.uniq
      end
  end
end
