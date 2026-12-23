# Knowable design

The Rails views are canonical. Styles live in `app/assets/stylesheets/`, artwork
in `app/assets/images/`, fonts in `app/assets/fonts/`, and browser modules in
`app/javascript/ui/`. Propshaft and import maps serve these sources directly.

Nova's illustrations and the Geist fonts are built files. Their originals live in
[asset-sources](asset-sources): run [`bin/build-images`](bin/build-images) after
changing a Nova pose or `public/logo.png`, and [`bin/build-fonts`](bin/build-fonts)
after changing a font. Render Nova with `nova_image_tag` from
[NovaHelper](app/helpers/nova_helper.rb), with `loading: "lazy"` below the fold
or in a closed panel.

The workspace is a **Tactile Cobalt Studio** (Light default, Dark toggle) via
[theme state](app/javascript/theme_state.js) and
[theme controller](app/javascript/controllers/theme_controller.js), with Geist
Sans/Mono, crisp neutrals, `--color-accent`, and `--color-done`. Use
`app/assets/images/brand-mark.webp` for brand marks and small Nova avatars.

Use [base.css](app/assets/stylesheets/base.css) tokens,
[shell](app/assets/stylesheets/shell.css), and focused component/feature styles;
inspect them live in dev at `/design-system`
([DesignSystemController](app/controllers/design_system_controller.rb)). Never
use raw hex neutrals: `--color-ink`, `--color-ink-soft`, `--color-panel`,
`--color-line-strong`, `--color-danger`, and `--tint-*` adapt to both themes.
Tactile craft (beveled buttons, top-lit cards/tiles, active nav pills, selected
day tiles) shares `--bg-card`, `--shadow-card`, `--bg-tile`, `--shadow-tile`,
and `--shadow-button-*`.

Only the calendar and day's plan sit in a Today card; other Today sections are
separated by space and hairlines, with course emoji, `--color-accent`, and
`--color-done`. Weather, study radio, lock-in slider and progress ring are small
colored widgets with fixed gradients and white text.

The landing page uses the workspace canvas, cards and buttons in both themes.
Nova ends its headings as the full stop (`nova_full_stop`) and moves in its demos.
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

Text goes into recessed fields; pressable things are raised; the selected option
is ink. Cobalt marks focus and the brand. Status is plain text with a glyph.
Draw interface icons with `ui_icon`; emoji are only for course symbols. Verify actual record
operations alongside desktop and mobile rendering. Keep keyboard focus visible,
honor reduced motion, and preserve readable contrast.
