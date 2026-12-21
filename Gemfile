source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use sqlite3 as the database for Active Record
gem "sqlite3", ">= 2.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
gem "sqlite-vec", "~> 0.1.9", require: "sqlite_vec"
gem "pdf-reader", "~> 2.16"
gem "image_processing", "~> 2.3"
gem "ruby-vips", "~> 2.0", require: false
gem "rexml", "~> 3.4"
gem "rouge", "~> 5.1"
gem "rubyzip", "~> 3.7"
gem "resend", "~> 1.24"
gem "ruby_llm", "~> 2.2"
gem "pay", "~> 13.8"
# Pay loads its Lemon Squeezy processor only when this client gem is installed.
gem "lemonsqueezy", "~> 1.1"

# PostHog analytics
gem "posthog-rails"

# S3-compatible storage adapter for Cloudflare R2
# (R2 provides an S3-compatible API, so Active Storage uses the AWS SDK)
gem "aws-sdk-s3", "~> 1.249"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache and Active Job
gem "solid_cache"
gem "solid_queue"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
# Keep on 2.12: 2.13 needs a newer kamal-proxy than the server runs. Upgrade the
# proxy and Solarbeam's kamal-version first, then lift this and the Dependabot ignore.
gem "kamal", "~> 2.12.0", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

group :development do
  gem "dotenv-rails"

  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

group :test do
  gem "minitest-mock", require: false
end

group :development, :test do
  # Parse CSS in the frontend structure and syntax check.
  gem "crass", "~> 1.0"

  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

gem "ferrum", "~> 1.0"

gem "web-push", "~> 3.1"

gem "solid_cable", "~> 4.1"
