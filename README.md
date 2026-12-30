# Knowable

Knowable is a Rails 8.1 application that turns university coursework into a daily study path, short HTML lessons, and contextual teaching with Nova. Summaries are retired from the active study flow; saved documents retain their reader and download URLs.

## Local development

Install Ruby 3.4, SQLite 3, libvips 8.13+ and Poppler (`poppler-utils`) for PDF materials.

    bundle install
    bin/setup
    bin/dev

Store local application secrets with `bin/rails credentials:edit --environment development`:

- `openai.api_key`
- `lemon_squeezy.api_key`, `signing_secret`, `store_id`, and variant IDs
- `resend.api_key`; `hello@updates.knowablestudy.com` must be verified as a Resend sender

Run the complete CI checks with either entry point:

    bin/ci
    bin/agent-check

Both use the checks defined in `config/checks.rb`, including Rails and JavaScript
tests, seeds, lint, local references, and security audits. GitHub Actions runs the
same checks in groups via `bin/agent-check --group GROUP` (`static`
or `test`). Install Node.js and Chrome/Chromium for the test group.

## Frontend assets

CSS lives in `app/assets/stylesheets/`; shared defaults, layout, components, and
page styles use plain CSS and the native cascade. Rails selects each surface’s
styles explicitly and Propshaft generates fingerprinted asset URLs. See
[the stylesheet guide](app/assets/stylesheets/README.md).

UI modules live in `app/javascript/ui/` and load through import maps. The public
Big O lesson retains its lazy-loaded local Three.js example; it makes no model
requests. Runtime artwork, icons, and fonts live under `app/assets/`. No separate
prototype site, authoring bridge, CSS bundler, or frontend build step is required.

The tmp and output directories, browser captures, and language-server caches are
generated local files and are ignored by Git. Rails and local validation recreate
the tmp directory as needed.

## Production deployment

The app deploys to one Hetzner VPS with Kamal, GHCR, SQLite, Solid Queue, a persistent Docker volume for the SQLite database, and Cloudflare R2 for uploaded file storage.
Application credentials are committed only as encrypted environment files in
[config/credentials](config/credentials); Kamal supplies `RAILS_MASTER_KEY` at runtime.

Run deploys from the checkout that holds the production credentials. Activate
the Ruby version in `.ruby-version` and run `bundle install`. With Mise, use:

```sh
ruby_version=$(sed 's/^ruby-//' .ruby-version)
mise install "ruby@$ruby_version"
mise exec "ruby@$ruby_version" -- bundle install
```

The [Kamal launcher](bin/kamal) selects that Ruby explicitly when Mise is installed.

Pushing to `main` deploys through [Solarbeam](https://github.com/husseymarcos/solarbeam): the [CD workflow](.github/workflows/cd.yml) runs every CI check while it builds the image, then connects to bulbasaur over Tailscale and runs `kamal deploy --skip-push` with the repo secrets exported into the environment. [.kamal/secrets](.kamal/secrets) only reads environment variables; `KAMAL_REGISTRY_PASSWORD` comes from the run's `GITHUB_TOKEN`, so the GHCR package must grant this repo Write under its Actions access settings.

For a manual deploy from this checkout, load the same variables first. Add `GHCR_TOKEN=github_pat_...` (needs `write:packages`) plus the PostHog values to the ignored project-root .env file, then:

```sh
set -a; source .env; set +a
export RAILS_MASTER_KEY="$(cat config/credentials/production.key)"
export KAMAL_REGISTRY_PASSWORD="$GHCR_TOKEN"
bin/kamal deploy
```

1. Add production application secrets, including R2 credentials, via `bin/rails credentials:edit --environment production`. Put R2 values under the `r2:` key (`access_key_id`, `secret_access_key`, `endpoint`).
2. In Vercel Domains, set A records for @ and www to the VPS IPv4 address. Remove conflicting Vercel A/CNAME records after the Rails smoke test.
3. Run `bin/kamal setup` once per fresh server. Later releases use `bin/kamal deploy` (or just push to `main`).
6. In Lemon Squeezy, set the webhook URL to https://knowablestudy.com/webhooks/lemon_squeezy.
7. For the signup bot check, set the `TURNSTILE_SITE_KEY` and `TURNSTILE_SECRET_KEY` repo secrets.
8. Verify /up, email sign-in, upload/processing, RAG citations, practice, checkout, and the billing portal.

Kamal Proxy obtains TLS certificates for both knowablestudy.com and www.knowablestudy.com.

## Rollback and secret rotation

- Application rollback uses `bin/kamal rollback VERSION`.
- Rotate the GitHub token in its provider, update the project-root .env file, and redeploy.

## Summary PDFs

PDF downloads render the same summary partials and print styles with Ferrum. Local development needs Chrome or Chromium installed (set `BROWSER_PATH` if it is not discovered automatically). The Docker image includes Chromium and Noto fonts. Rendering blocks external requests; it does not send summaries to an external PDF service.

## Teaching workspace

Teaching requests load the original `config/skills/teach/SKILL.md` and Matt Pocock's
`config/skills/matt-pocock/teach/SKILL.md` directly. Edit those files to update teaching
guidance; `Ai::Teaching` retains only the app adapter and task output contracts.
The adapter maps workspace files and interactive tools onto supplied course state,
lesson practice and Nova conversation. The original skills are preserved as supplied;
their filesystem workflow and approval pauses do not run inside Knowable.

Start a study path from selected processed Materials or a course topic. Today shows a weekly calendar and scheduled lessons. Study availability is shared across Courses; exam dates and topic selections update upcoming sessions. Lessons use saved source snapshots, Nova edits support undo, and practice feedback is provisional and keeps revealed answers separate from unassisted evidence.

Topic-only teaching uses the existing `openai.api_key` credential with the Responses API web search tool. It requires cited sources to have been opened, and fails with a recoverable source gap if that cannot be verified. See the [official web search documentation](https://developers.openai.com/api/docs/guides/tools-web-search). Tests use fake providers and make no live API requests.

Lesson HTML downloads embed local styles and work offline. Live Nova and saved practice require the authenticated app. Print includes explanations and practice with an answer key; private conversations and attempt history are omitted. No additional frontend framework or package installation is required.
