# Stylesheets

Edit plain CSS directly. Propshaft serves these sources; there is no generated
CSS or custom build step. [LayoutsHelper](../../helpers/layouts_helper.rb) owns
surface selection and the explicit cascade order. See the
[architecture map](../../../ARCHITECTURE.md) for related views, models and browser behavior.

| Owner | Responsibility |
| --- | --- |
| [base.css](base.css) | Tokens, local fonts, reset, typography and focus defaults |
| [shell.css](shell.css) | Workspace frame, top bar, course chips, account menu and context geometry |
| [components](components) | Buttons, forms, dialogs, context typography, topic lists, command search and Nova's star |
| [features](features) | Calendar, courses, materials, Today, the study path, learning paths, lessons, Nova, settings, summaries and public documents |
| [auth.css](auth.css) | Account pages: the card, its forms and Nova behind it |
| [marketing.css](marketing.css) | Public page frame (header, footer, plans), pricing and content pages |
| [features/landing.css](features/landing.css) | Landing page sections and the three demos |
| [onboarding.css](onboarding.css) | Onboarding and upload steps |
| [sample-lesson.css](sample-lesson.css) | Public sample lesson additions |
| [lesson_print.css](lesson_print.css) | Standalone lesson downloads |
| [summary_print.css](summary_print.css) | Saved summary PDFs |

Find a feature by its name in the features directory. Keep its responsive rules
beside its regular rules. Shared elements used by several features belong in
components; tokens belong in base. New styles go in those two directories unless
they belong to an existing standalone page or export.

Controls and topic-list defaults load before the shell. Dialog defaults follow
the shell; context typography follows dialogs. Feature styles follow the shared
rules. Page-specific styles load last. This order preserves the existing frame
and reader cascade. Each file loads once. Public
documents share the control/feature set; their selectors remain scoped to the
elements they own. Marketing and authentication load base, forms, buttons and
Nova's star before their page styles, so their controls match the workspace in both themes. Exports keep independent stylesheets.

Preserve specificity and scope when moving rules. The initial extraction kept
selectors and declarations intact; it did not redesign the UI. Verify keyboard
focus, reduced motion, print behavior and phone layout after visual changes.

Use logical asset names in CSS URLs and Rails asset helpers in views. Fonts live
in [fonts](../fonts), images in [images](../images), and browser modules in
[UI modules](../../javascript/ui).

Run `ruby bin/check-frontend` from the repository root for CSS syntax and file
boundaries; CI runs it in the lint group. Run the stylesheet surface integration
tests and inspect affected pages at desktop and phone widths after changing
loading order.
