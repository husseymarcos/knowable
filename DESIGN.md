# Knowable design

The Rails views are canonical. Styles live in `app/assets/stylesheets/`, artwork
in `app/assets/images/`, fonts in `app/assets/fonts/`, and browser modules in
`app/javascript/ui/`. Propshaft and import maps serve these sources directly.

Nova's illustrations and the Geist fonts are built files. Their originals live in
[asset-sources](asset-sources): run [`bin/build-images`](bin/build-images) after
changing a Nova pose or `public/logo.png`, and [`bin/build-fonts`](bin/build-fonts)
after changing a font. Render Nova with `nova_image_tag` from
[NovaHelper](app/helpers/nova_helper.rb). Pass `pixelated: true` where the
stylesheet sets `image-rendering: pixelated`, and `loading: "lazy"` below the
fold or in a closed panel.

The workspace is a full-viewport, edge-to-edge studio with Light and Dark themes
controlled through [theme state](app/javascript/theme_state.js) (`data-theme` on
`<html>`) and the [theme controller](app/javascript/controllers/theme_controller.js).
Both surfaces use the locally bundled Geist Sans and Geist Mono.

Use [base.css](app/assets/stylesheets/base.css) tokens,
[shell](app/assets/stylesheets/shell.css), and focused component/feature styles;
inspect them live in dev at `/design-system`
([DesignSystemController](app/controllers/design_system_controller.rb)). Never
use raw hex neutrals: `--color-ink`, `--color-ink-soft`, `--color-panel`,
`--color-line-strong`, `--color-danger`, and `--tint-*` adapt to both themes.
Tactile craft (beveled buttons, top-lit cards/tiles, active nav pills, selected
day tiles) shares `--bg-card`, `--shadow-card`, `--bg-tile`, `--shadow-tile`,
and `--shadow-button-*`.

Only the calendar and the day's plan sit in a Today card; other Today sections are
open and separated by space and hairlines, with color from emoji and progress
lime. The weather, study radio, lock-in slider and progress ring above the class
and exam tiles are small colored widgets, each with its own fixed gradient and
white text in both themes.

The landing page uses the workspace canvas, cards, buttons and day tiles in both
themes. Extend those shared styles rather than adding a separate marketing kit.
[LayoutsHelper](app/helpers/layouts_helper.rb) selects each surface's stylesheets
in cascade order; see the [stylesheet guide](app/assets/stylesheets/README.md) and
[ARCHITECTURE.md](ARCHITECTURE.md) for related code.

Keep self-contained exports in [lesson print styles](app/assets/stylesheets/lesson_print.css)
and [summary print styles](app/assets/stylesheets/summary_print.css).

Bind real courses, materials, study sessions, lessons, attempts, exams and Nova
messages. Use saved application records for navigation and actions. Show pending,
error, empty and completed states, retain ownership checks and upload validation,
and preserve public reader and download URLs.

Use the existing Rails layout and Turbo lifecycle. The app's `.main` and sidebar
scroll independently; reading-progress calculations must use the actual scroll
container. Destroy shell listeners before Turbo replaces or caches the DOM. Nova
is a direct child of the app: it shares the desktop frame, expands when requested,
and becomes a mobile modal surface.

Use native emojis and minimal structural glyphs through `ui_icon` / `design_icon`
in [ApplicationHelper](app/helpers/application_helper.rb) alongside course emoji,
pixel-art Nova, and instructional diagrams. Verify actual record operations
alongside desktop and mobile rendering. Keep keyboard focus visible, honor reduced
motion, and preserve readable contrast.
