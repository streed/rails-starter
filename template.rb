# frozen_string_literal: true
#
# rails-starter - Rails application template
#
# Usage:
#   rails new myapp \
#     --database=postgresql \
#     --skip-solid \
#     --skip-test \
#     --javascript=importmap \
#     --css=tailwind \
#     -m https://raw.githubusercontent.com/streed/rails-starter/main/template.rb
#
# Or from a local checkout:
#   rails new myapp -d postgresql --skip-solid --skip-test -m ./template.rb

RAILS_REQUIREMENT = ">= 8.0"

def assert_minimum_rails_version
  return if Gem::Requirement.new(RAILS_REQUIREMENT).satisfied_by?(Gem::Version.new(Rails::VERSION::STRING))

  raise "This template requires Rails #{RAILS_REQUIREMENT}. You are using #{Rails::VERSION::STRING}."
end

def assert_postgresql
  return if File.read("config/database.yml").include?("postgresql")

  raise "This template requires PostgreSQL. Re-run with: rails new myapp -d postgresql"
end

assert_minimum_rails_version
assert_postgresql

# ---------------------------------------------------------------------------
# Interactive prompts - collect real values up front so generated files are
# populated correctly on first run. Pass --skip to accept all defaults.
# ---------------------------------------------------------------------------

def prompt(label, default:, secret: false)
  return default if options[:skip]

  # Secrets are read without echo so they do not end up in terminal
  # scrollback, screen recordings, or CI logs.
  answer = secret ? ask("#{label} [hidden]:", echo: false) : ask("#{label} [#{default}]:")
  say "" if secret
  answer.to_s.strip.empty? ? default : answer.strip
end

# Append config to the END of an environment file. Rails' own `environment`
# helper injects at the top of the block, where the stock settings further
# down the file silently override it.
def append_to_environment(env, code)
  path = "config/environments/#{env}.rb"
  body = code.lines.map { |line| line.strip.empty? ? "\n" : "  #{line}" }.join
  gsub_file path, /^end\s*\z/, "\n#{body}end\n"
end

say "\n== rails-starter configuration ==", :green
say "Press enter to accept defaults. Re-run with --skip to take all defaults silently.\n", :yellow

CONFIG = {
  app_host_dev:    prompt("Development host (used for mailer URLs)",    default: "localhost:3000"),
  app_host_prod:   prompt("Production host (e.g. myapp.com)",            default: "example.com"),
  cors_origins:    prompt("Production CORS origins (comma-separated)",   default: "https://example.com"),
  mail_from:       prompt("Default mail From address",                   default: "no-reply@#{app_name.tr('_', '-')}.com"),
  resend_api_key:  prompt("Resend API key (leave blank to fill later)",  default: "re_xxx", secret: true),
  sentry_dsn:      prompt("Sentry DSN (leave blank to skip)",            default: "",            secret: true)
}.freeze

# Seed user defaults. These are well-known credentials, so db/seeds.rb only
# ever creates them in development and test. Production seeds require
# SEED_ADMIN_EMAIL / SEED_ADMIN_PASSWORD to be supplied explicitly.
SEED_ADMIN_EMAIL    = "admin@example.com"
SEED_ADMIN_PASSWORD = "password"
SEED_USER_EMAIL     = "user@example.com"
SEED_USER_PASSWORD  = "password"

say "\nConfiguration captured. Generating app...\n", :green

# ---------------------------------------------------------------------------
# Gemfile
# ---------------------------------------------------------------------------

# Strip Solid* adapters that ship with Rails 8 by default.
gsub_file "Gemfile", /^gem ["']solid_queue["'].*\n/, ""
gsub_file "Gemfile", /^gem ["']solid_cache["'].*\n/, ""
gsub_file "Gemfile", /^gem ["']solid_cable["'].*\n/, ""

# `rails new` pins image_processing to "~> 1.2", which resolves to a release
# with two critical code-execution advisories (GHSA-jm85-wxjw-3vv5,
# GHSA-v99p-m5vm-fqqc). Both are fixed in 2.0.3.
gsub_file "Gemfile", /^(#\s*)?gem ["']image_processing["'].*$/, 'gem "image_processing", ">= 2.0.3"'
# image_processing 2.x no longer pulls in ruby-vips, which Active Storage's
# default variant processor needs. `require: false` keeps it lazy, as it was
# when it came in transitively: libvips is then only needed once a variant is
# actually generated, not to boot the app.
gem "ruby-vips", "~> 2.3", require: false

# Auth & Authorization
gem "devise"
gem "pundit"

# Payments
gem "stripe"

# Background jobs (replaces solid_queue)
gem "sidekiq"
gem "sidekiq-cron"
gem "redis", ">= 5.0"
gem "connection_pool"

# API hardening
gem "rack-cors"
gem "rack-attack"
gem "pagy"

# Fast JSON
gem "oj"
gem "alba"

# dry-rb ecosystem - service objects, value objects, validation
gem "dry-monads"
gem "dry-validation"
gem "dry-struct"
gem "dry-types"

# Email
gem "resend"

# Observability
gem "sentry-ruby"
gem "sentry-rails"
gem "lograge"

gem_group :development, :test do
  gem "rspec-rails"
  gem "factory_bot_rails"
  gem "faker"
  gem "dotenv-rails"
end

gem_group :development do
  gem "letter_opener"
  gem "bullet"
end

gem_group :test do
  gem "shoulda-matchers"
  gem "simplecov", require: false
end

# ---------------------------------------------------------------------------
# Environment files
# ---------------------------------------------------------------------------

file ".env.development", <<~ENV
  DATABASE_URL=postgres://localhost:5432/#{app_name}_development
  REDIS_URL=redis://localhost:6379/0
  APP_HOST=#{CONFIG[:app_host_dev]}
  MAIL_FROM=#{CONFIG[:mail_from]}
  RESEND_API_KEY=#{CONFIG[:resend_api_key]}
  SENTRY_DSN=#{CONFIG[:sentry_dsn]}

  # Stripe - fill these in once your product is set up in the Stripe dashboard
  STRIPE_PUBLISHABLE_KEY=
  STRIPE_SECRET_KEY=
  STRIPE_WEBHOOK_SECRET=
ENV

file ".env.test", <<~ENV
  DATABASE_URL=postgres://localhost:5432/#{app_name}_test
  REDIS_URL=redis://localhost:6379/1
  APP_HOST=localhost:3000
  MAIL_FROM=#{CONFIG[:mail_from]}
  STRIPE_SECRET_KEY=sk_test_dummy
ENV

# .env.production.example - committed reference for deployment, real values
# go in your secrets manager.
file ".env.production.example", <<~ENV
  DATABASE_URL=postgres://...
  REDIS_URL=redis://...
  APP_HOST=#{CONFIG[:app_host_prod]}
  ALLOWED_HOSTS=
  CORS_ORIGINS=#{CONFIG[:cors_origins]}
  MAIL_FROM=#{CONFIG[:mail_from]}
  RESEND_API_KEY=
  STRIPE_PUBLISHABLE_KEY=
  STRIPE_SECRET_KEY=
  STRIPE_WEBHOOK_SECRET=
  SENTRY_DSN=
  # Only needed if you run db:seed in production (creates the first admin):
  SEED_ADMIN_EMAIL=
  SEED_ADMIN_PASSWORD=
ENV

append_to_file ".gitignore", <<~IGNORE

  # dotenv: real env files stay out of git (Rails already ignores /.env*),
  # but the production example is a committed reference with no secrets in it.
  .env
  .env.*.local
  .env.development
  .env.test
  !/.env.production.example
IGNORE

# ---------------------------------------------------------------------------
# After bundle install
# ---------------------------------------------------------------------------

after_bundle do
  git :init unless File.directory?(".git")

  # -------------------------------------------------------------------------
  # ActiveJob -> Sidekiq
  # -------------------------------------------------------------------------
  application "config.active_job.queue_adapter = :sidekiq"

  # -------------------------------------------------------------------------
  # Devise
  # -------------------------------------------------------------------------
  generate "devise:install"
  generate "devise", "User"

  # Sane Devise defaults - confirmable, lockable, trackable
  inject_into_file "app/models/user.rb",
    "         :confirmable, :lockable, :trackable,\n",
    after: "devise :database_authenticatable, :registerable,\n"

  # Harden the Devise initializer.
  devise_initializer = "config/initializers/devise.rb"
  # Devise mail was sent from the placeholder address, ignoring MAIL_FROM.
  gsub_file devise_initializer, /^  config\.mailer_sender = .*$/,
            '  config.mailer_sender = ENV.fetch("MAIL_FROM", "no-reply@example.com")'
  # Paranoid mode: do not reveal whether an email is registered through the
  # password reset, confirmation, and unlock forms.
  gsub_file devise_initializer, /^  # config\.paranoid = true$/, "  config.paranoid = true"
  gsub_file devise_initializer, /^  config\.password_length = 6\.\.128$/, "  config.password_length = 8..128"
  # Lockable: make the lockout policy explicit instead of relying on defaults.
  gsub_file devise_initializer, /^  # config\.lock_strategy = :failed_attempts$/, "  config.lock_strategy = :failed_attempts"
  gsub_file devise_initializer, /^  # config\.unlock_strategy = :both$/, "  config.unlock_strategy = :both"
  gsub_file devise_initializer, /^  # config\.maximum_attempts = 20$/, "  config.maximum_attempts = 10"
  gsub_file devise_initializer, /^  # config\.unlock_in = 1\.hour$/, "  config.unlock_in = 1.hour"

  # Migration tweaks for confirmable/lockable/trackable
  migration = Dir["db/migrate/*_devise_create_users.rb"].first
  if migration
    gsub_file migration, "# t.integer  :sign_in_count, default: 0, null: false",
                          "t.integer  :sign_in_count, default: 0, null: false"
    gsub_file migration, "# t.datetime :current_sign_in_at", "t.datetime :current_sign_in_at"
    gsub_file migration, "# t.datetime :last_sign_in_at",    "t.datetime :last_sign_in_at"
    gsub_file migration, "# t.string   :current_sign_in_ip", "t.string   :current_sign_in_ip"
    gsub_file migration, "# t.string   :last_sign_in_ip",    "t.string   :last_sign_in_ip"
    gsub_file migration, "# t.string   :confirmation_token", "t.string   :confirmation_token"
    gsub_file migration, "# t.datetime :confirmed_at",       "t.datetime :confirmed_at"
    gsub_file migration, "# t.datetime :confirmation_sent_at", "t.datetime :confirmation_sent_at"
    gsub_file migration, "# t.string   :unconfirmed_email",  "t.string   :unconfirmed_email"
    gsub_file migration, "# t.integer  :failed_attempts, default: 0, null: false",
                          "t.integer  :failed_attempts, default: 0, null: false"
    gsub_file migration, "# t.string   :unlock_token",       "t.string   :unlock_token"
    gsub_file migration, "# t.datetime :locked_at",          "t.datetime :locked_at"
    gsub_file migration, "# add_index :users, :confirmation_token",   "add_index :users, :confirmation_token"
    gsub_file migration, "# add_index :users, :unlock_token",         "add_index :users, :unlock_token"
  end

  # -------------------------------------------------------------------------
  # User: add admin + name columns and User#admin? helper
  # -------------------------------------------------------------------------
  generate "migration", "AddProfileFieldsToUsers", "name:string", "admin:boolean"
  profile_migration = Dir["db/migrate/*_add_profile_fields_to_users.rb"].first
  if profile_migration
    gsub_file profile_migration,
              "add_column :users, :admin, :boolean",
              "add_column :users, :admin, :boolean, default: false, null: false"
  end

  # -------------------------------------------------------------------------
  # Pundit
  # -------------------------------------------------------------------------
  generate "pundit:install"
  inject_into_class "app/controllers/application_controller.rb", "ApplicationController",
    "  include Pundit::Authorization\n"

  # -------------------------------------------------------------------------
  # RSpec
  # -------------------------------------------------------------------------
  generate "rspec:install"

  # -------------------------------------------------------------------------
  # Initializers
  # -------------------------------------------------------------------------
  create_file "config/initializers/sidekiq.rb", <<~RUBY
    Sidekiq.configure_server do |config|
      config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }
      config.concurrency = Integer(ENV.fetch("SIDEKIQ_CONCURRENCY", 5))
      # sidekiq-cron loads config/schedule.yml by itself on startup.
    end

    Sidekiq.configure_client do |config|
      config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }
    end
  RUBY

  create_file "config/initializers/redis.rb", <<~RUBY
    # Shared, thread-safe Redis pool. Use REDIS_POOL.with { |r| r.get(...) }.
    REDIS_POOL = ConnectionPool.new(size: ENV.fetch("REDIS_POOL_SIZE", 10).to_i, timeout: 3) do
      Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0"))
    end
  RUBY

  create_file "config/initializers/stripe.rb", <<~RUBY
    # Stripe configuration.
    #
    # To wire up payments:
    #   1. Create your product(s) and price(s) in the Stripe dashboard.
    #   2. Grab your API keys from https://dashboard.stripe.com/apikeys
    #   3. Fill in the env vars below in .env.development (and your prod secrets):
    #        STRIPE_PUBLISHABLE_KEY=pk_test_...
    #        STRIPE_SECRET_KEY=sk_test_...
    #        STRIPE_WEBHOOK_SECRET=whsec_...      # from your webhook endpoint
    #   4. Restart the server.
    #
    # Until those are set, Stripe API calls will raise - that's intentional;
    # it surfaces missing config loudly instead of silently no-op'ing.

    Stripe.api_key = ENV["STRIPE_SECRET_KEY"] if ENV["STRIPE_SECRET_KEY"].present?

    Rails.configuration.stripe = {
      publishable_key: ENV["STRIPE_PUBLISHABLE_KEY"],
      secret_key:      ENV["STRIPE_SECRET_KEY"],
      webhook_secret:  ENV["STRIPE_WEBHOOK_SECRET"]
    }
  RUBY

  create_file "config/initializers/dry_types.rb", <<~RUBY
    require "dry-types"
    require "dry-struct"
    require "dry-monads"
    require "dry-validation"

    module Types
      include Dry.Types()
    end
  RUBY

  create_file "config/initializers/oj.rb", "Oj.optimize_rails\n"

  create_file "config/initializers/cors.rb", <<~RUBY
    # Cross-origin access to /api/* is limited to the origins in CORS_ORIGINS
    # (comma-separated). When it is unset, development and test allow any
    # origin; every other environment allows none.
    cors_origins = ENV.fetch("CORS_ORIGINS", "").split(",").map(&:strip).reject(&:empty?)
    cors_origins = [ "*" ] if cors_origins.empty? && Rails.env.local?

    unless cors_origins.empty?
      Rails.application.config.middleware.insert_before 0, Rack::Cors do
        allow do
          origins(*cors_origins)

          resource "/api/*",
            headers: :any,
            methods: %i[get post put patch delete options head],
            max_age: 600
        end
      end
    end
  RUBY

  create_file "config/initializers/rack_attack.rb", <<~RUBY
    class Rack::Attack
      # Counters live in Redis so limits hold across every Puma worker and
      # host. Rails.cache is the default store, but it is a no-op in
      # development and per-process memory unless a shared store is set up.
      Rack::Attack.cache.store = ActiveSupport::Cache::RedisCacheStore.new(
        url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0"),
        namespace: "rack_attack"
      )
      Rack::Attack.enabled = !Rails.env.test?

      # Devise also answers on "/users/sign_in.json", "/users/sign_in/" and
      # mixed-case variants. Normalize before matching so those spellings
      # cannot be used to sidestep a throttle.
      def self.normalized_path(req)
        req.path.downcase.sub(/\\.[a-z0-9_]+\\z/, "").chomp("/")
      end

      def self.submitted_email(req)
        user = req.params["user"]
        email = user["email"] if user.is_a?(Hash)
        email.to_s.downcase.strip.presence
      end

      throttle("req/ip", limit: 300, period: 5.minutes) { |req| req.ip }

      throttle("logins/ip", limit: 5, period: 20.seconds) do |req|
        req.ip if req.post? && normalized_path(req) == "/users/sign_in"
      end

      throttle("logins/email", limit: 5, period: 20.seconds) do |req|
        submitted_email(req) if req.post? && normalized_path(req) == "/users/sign_in"
      end

      throttle("signups/ip", limit: 5, period: 1.hour) do |req|
        req.ip if req.post? && normalized_path(req) == "/users"
      end

      # Endpoints that send email: password reset, confirmation, unlock.
      # Limited per IP and per target address so they cannot be used to
      # flood someone's inbox.
      EMAIL_PATHS = %w[/users/password /users/confirmation /users/unlock].freeze

      throttle("account_emails/ip", limit: 5, period: 1.hour) do |req|
        req.ip if req.post? && EMAIL_PATHS.include?(normalized_path(req))
      end

      throttle("account_emails/email", limit: 3, period: 1.hour) do |req|
        submitted_email(req) if req.post? && EMAIL_PATHS.include?(normalized_path(req))
      end
    end

    ActiveSupport::Notifications.subscribe("throttle.rack_attack") do |_, _, _, _, payload|
      Rails.logger.warn "[Rack::Attack] Throttled \#{payload[:request].ip}"
    end
  RUBY

  create_file "config/initializers/sentry.rb", <<~RUBY
    Sentry.init do |config|
      config.dsn = ENV["SENTRY_DSN"]
      config.enabled_environments = %w[production]
      config.breadcrumbs_logger = %i[active_support_logger http_logger]
      config.traces_sample_rate = ENV.fetch("SENTRY_TRACES_SAMPLE_RATE", "0.1").to_f
      config.send_default_pii = false
    end
  RUBY

  create_file "config/initializers/lograge.rb", <<~RUBY
    Rails.application.configure do
      config.lograge.enabled = true
      config.lograge.formatter = Lograge::Formatters::KeyValue.new
    end
  RUBY

  # -------------------------------------------------------------------------
  # Mail: Resend in production, letter_opener in development
  # -------------------------------------------------------------------------
  create_file "config/initializers/resend.rb", <<~RUBY
    require "resend"

    Resend.api_key = ENV["RESEND_API_KEY"]

    # Register Resend as an ActionMailer delivery method.
    require "resend/mailer"
    ActionMailer::Base.add_delivery_method :resend, Resend::Mailer
  RUBY

  # Default from address for all mailers
  inject_into_class "app/mailers/application_mailer.rb", "ApplicationMailer",
    "  default from: ENV.fetch(\"MAIL_FROM\", \"no-reply@example.com\")\n"

  # Development: letter_opener (opens emails in your browser)
  append_to_environment "development", <<~RUBY
    # rails-starter: mail
    config.action_mailer.delivery_method = :letter_opener
    config.action_mailer.perform_deliveries = true
    config.action_mailer.raise_delivery_errors = true
    config.action_mailer.default_url_options = { host: ENV.fetch("APP_HOST", "localhost:3000") }
  RUBY

  # Test: stay on the standard :test delivery method (no extra config needed)

  # Production: Resend, plus transport and host hardening.
  production_env = "config/environments/production.rb"
  # Rails ships these commented out. With Devise session cookies in play we
  # want HTTPS redirects, HSTS, and Secure cookies on from the first deploy.
  gsub_file production_env, /^  # config\.assume_ssl = true$/, "  config.assume_ssl = true"
  gsub_file production_env, /^  # config\.force_ssl = true$/, "  config.force_ssl = true"
  gsub_file production_env, /^  # (config\.ssl_options = \{ redirect: \{ exclude: .*)$/, '  \1'
  # The stock placeholder would otherwise win and put example.com in every
  # confirmation / password reset link.
  gsub_file production_env, /^  config\.action_mailer\.default_url_options = \{ host: "example\.com" \}\n/, ""

  append_to_environment "production", <<~RUBY
    # rails-starter: mail
    config.action_mailer.delivery_method = :resend
    config.action_mailer.perform_deliveries = true
    config.action_mailer.raise_delivery_errors = true
    config.action_mailer.default_url_options = { host: ENV.fetch("APP_HOST") }

    # rails-starter: shared cache in Redis instead of per-process memory.
    config.cache_store = :redis_cache_store, { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }

    # rails-starter: only answer for our own hostnames (blocks Host header
    # attacks and DNS rebinding). ALLOWED_HOSTS is a comma-separated list and
    # defaults to APP_HOST. The health check is exempt so probes by IP work.
    # SECRET_KEY_BASE_DUMMY is set during the Docker asset build, where no
    # runtime environment is available.
    unless ENV["SECRET_KEY_BASE_DUMMY"]
      ENV.fetch("ALLOWED_HOSTS") { ENV.fetch("APP_HOST") }.split(",").each do |host|
        config.hosts << host.strip.sub(/:\\d+\\z/, "")
      end
    end
    config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
  RUBY

  # -------------------------------------------------------------------------
  # Sidekiq cron schedule (empty by default)
  # -------------------------------------------------------------------------
  create_file "config/schedule.yml", <<~YAML
    # sidekiq-cron schedule. Add jobs as:
    # my_job:
    #   cron: "*/5 * * * *"
    #   class: "MyJob"
    #   description: "What it does"
    #
    # The file must parse to a hash, so keep the empty hash until you add a job.
    {}
  YAML

  # -------------------------------------------------------------------------
  # Sidekiq web UI (auth-protected)
  # -------------------------------------------------------------------------
  route <<~ROUTES
    require "sidekiq/web"
    require "sidekiq/cron/web"
    authenticate :user, ->(u) { u.respond_to?(:admin?) && u.admin? } do
      mount Sidekiq::Web => "/sidekiq"
    end
  ROUTES

  # -------------------------------------------------------------------------
  # ApplicationService base + ParseResult-style example struct
  # -------------------------------------------------------------------------
  create_file "app/services/application_service.rb", <<~RUBY
    # Base class for service objects.
    #
    # Usage:
    #   class CreateOrder < ApplicationService
    #     def initialize(user:, params:)
    #       @user = user
    #       @params = params
    #     end
    #
    #     def call
    #       order = @user.orders.build(@params)
    #       return Failure(order.errors) unless order.save
    #       Success(order)
    #     end
    #   end
    #
    #   case CreateOrder.call(user:, params:)
    #   in Success(order) then ...
    #   in Failure(errors) then ...
    #   end
    class ApplicationService
      include Dry::Monads[:result]

      def self.call(...)
        new(...).call
      end
    end
  RUBY

  # -------------------------------------------------------------------------
  # Procfile.dev - add sidekiq
  # -------------------------------------------------------------------------
  if File.exist?("Procfile.dev")
    append_to_file "Procfile.dev", "worker: bundle exec sidekiq\n"
  else
    create_file "Procfile.dev", <<~PROC
      web: bin/rails server
      worker: bundle exec sidekiq
    PROC
  end

  # -------------------------------------------------------------------------
  # Strip Solid* config files left over from `rails new`
  # -------------------------------------------------------------------------
  remove_file "config/queue.yml"
  remove_file "config/cache.yml"
  remove_file "config/recurring.yml"
  remove_file "db/queue_schema.rb"
  remove_file "db/cache_schema.rb"
  remove_file "db/cable_schema.rb"

  # Switch any solid_queue / solid_cache references in environment configs
  %w[development production].each do |env|
    path = "config/environments/#{env}.rb"
    next unless File.exist?(path)
    gsub_file path, /config\.active_job\.queue_adapter\s*=\s*:solid_queue.*$/,
                    "config.active_job.queue_adapter = :sidekiq"
    gsub_file path, /config\.cache_store\s*=\s*:solid_cache_store.*$/,
                    "config.cache_store = :redis_cache_store, { url: ENV.fetch(\"REDIS_URL\", \"redis://localhost:6379/0\") }"
    gsub_file path, /config\.solid_queue\..*$/, ""
  end

  # -------------------------------------------------------------------------
  # CLAUDE.md - guidance for the agent working in this codebase
  # -------------------------------------------------------------------------
  template "CLAUDE.md.tt", "CLAUDE.md" if File.exist?(File.expand_path("CLAUDE.md.tt", __dir__))
  create_file "CLAUDE.md", claude_md_contents unless File.exist?("CLAUDE.md")

  # -------------------------------------------------------------------------
  # Home / pages controller + root route + health check
  # -------------------------------------------------------------------------
  create_file "app/controllers/pages_controller.rb", <<~RUBY
    class PagesController < ApplicationController
      skip_before_action :authenticate_user!, only: %i[home]

      def home
      end

      def dashboard
        @user = current_user
      end
    end
  RUBY

  create_file "app/views/pages/home.html.erb", <<~ERB
    <h1>Welcome to <%= Rails.application.class.module_parent_name %></h1>
    <% if user_signed_in? %>
      <p>Signed in as <%= current_user.email %>.</p>
      <%= link_to "Dashboard", dashboard_path %> |
      <%= button_to "Sign out", destroy_user_session_path, method: :delete %>
    <% else %>
      <%= link_to "Sign in", new_user_session_path %> |
      <%= link_to "Sign up", new_user_registration_path %>
    <% end %>
  ERB

  create_file "app/views/pages/dashboard.html.erb", <<~ERB
    <h1>Dashboard</h1>
    <p>Hello, <%= @user.name.presence || @user.email %>.</p>
    <% if @user.admin? %>
      <p><%= link_to "Sidekiq", "/sidekiq" %></p>
    <% end %>
  ERB

  create_file "app/controllers/health_controller.rb", <<~RUBY
    class HealthController < ApplicationController
      skip_before_action :authenticate_user!, raise: false

      def show
        ActiveRecord::Base.connection.execute("SELECT 1")
        REDIS_POOL.with { |r| r.ping }
        render json: { status: "ok", time: Time.current.iso8601 }
      rescue StandardError => e
        # This endpoint is public. Driver errors carry hostnames, ports, and
        # usernames, so they go to the log and never into the response.
        Rails.logger.error("[health] \#{e.class}: \#{e.message}")
        render json: { status: "error" }, status: :service_unavailable
      end
    end
  RUBY

  # Require login by default; individual actions opt out via skip_before_action
  inject_into_class "app/controllers/application_controller.rb", "ApplicationController",
    "  before_action :authenticate_user!\n"

  route 'root to: "pages#home"'
  route 'get "dashboard", to: "pages#dashboard"'
  # Replace the stock liveness route so /up has exactly one definition.
  gsub_file "config/routes.rb", /^\s*get "up" => "rails\/health#show".*\n/, ""
  route 'get "up", to: "health#show", as: :health_check'

  # -------------------------------------------------------------------------
  # Seed users + sample data
  # -------------------------------------------------------------------------
  create_file "db/seeds.rb", <<~RUBY, force: true
    # Idempotent seeds. Safe to run multiple times.
    #
    # Development and test get well-known demo accounts. Any other environment
    # gets exactly one admin, and only when SEED_ADMIN_EMAIL and
    # SEED_ADMIN_PASSWORD are provided. The demo credentials are never created
    # outside development and test.

    # Creates the user if missing. Existing users keep their password, so
    # re-running seeds never resets a credential someone has since changed.
    def seed_user!(email:, password:, name:, admin: false)
      user = User.find_or_initialize_by(email: email)
      if user.new_record?
        user.password = password
        user.password_confirmation = password
        user.confirmed_at = Time.current if user.respond_to?(:confirmed_at)
      end
      user.name ||= name
      user.admin = admin
      user.save!
      puts "  seeded \#{user.admin? ? 'admin' : 'user '} \#{user.email}"
      user
    end

    puts "Seeding users..."

    if Rails.env.local?
      seed_user!(email: #{SEED_ADMIN_EMAIL.inspect}, password: #{SEED_ADMIN_PASSWORD.inspect}, name: "Admin User", admin: true)
      seed_user!(email: #{SEED_USER_EMAIL.inspect}, password: #{SEED_USER_PASSWORD.inspect}, name: "Regular User")

      if Rails.env.development?
        require "faker"

        demo_domain = "demo.example.com"
        missing = 5 - User.where("email LIKE ?", "%@\#{demo_domain}").count
        missing.times do
          seed_user!(
            email: "\#{Faker::Internet.unique.username(separators: %w[.])}@\#{demo_domain}",
            password: #{SEED_USER_PASSWORD.inspect},
            name: Faker::Name.name
          )
        end
      end
    elsif ENV["SEED_ADMIN_EMAIL"].present? && ENV["SEED_ADMIN_PASSWORD"].present?
      seed_user!(
        email: ENV.fetch("SEED_ADMIN_EMAIL"),
        password: ENV.fetch("SEED_ADMIN_PASSWORD"),
        name: "Admin",
        admin: true
      )
    else
      puts "  skipped: set SEED_ADMIN_EMAIL and SEED_ADMIN_PASSWORD to create the first admin"
    end

    puts "Done. Total users: \#{User.count}"
  RUBY

  # -------------------------------------------------------------------------
  # Factories
  # -------------------------------------------------------------------------
  create_file "spec/factories/users.rb", <<~RUBY, force: true
    FactoryBot.define do
      factory :user do
        sequence(:email) { |n| "user\#{n}@example.com" }
        password { "password" }
        password_confirmation { "password" }
        name { Faker::Name.name }
        admin { false }
        confirmed_at { Time.current }

        trait :admin do
          admin { true }
        end

        trait :unconfirmed do
          confirmed_at { nil }
        end
      end
    end
  RUBY

  # -------------------------------------------------------------------------
  # bin/setup - one-shot bootstrap for new contributors
  # -------------------------------------------------------------------------
  create_file "bin/dev-setup", <<~BASH, force: true
    #!/usr/bin/env bash
    set -euo pipefail
    bundle install
    bin/rails db:prepare
    bin/rails db:seed
    echo
    echo "Setup complete. Seeded users:"
    echo "  #{SEED_ADMIN_EMAIL} / #{SEED_ADMIN_PASSWORD}  (admin)"
    echo "  #{SEED_USER_EMAIL} / #{SEED_USER_PASSWORD}  (regular)"
  BASH
  chmod "bin/dev-setup", 0755

  # -------------------------------------------------------------------------
  # DB setup + initial commit
  # -------------------------------------------------------------------------
  # Bring generated code in line with the app's RuboCop config so the CI lint
  # job that ships with Rails passes on the first push.
  run "bin/rubocop -a > /dev/null 2>&1" if File.exist?("bin/rubocop")

  db_ready = run("bin/rails db:create db:migrate db:seed")

  git add: "."
  git commit: %Q{ -m "Initial commit from rails-starter template" }

  say "\n========================================================", :green
  say " #{app_name} is ready.", :green
  say "========================================================", :green
  if db_ready
    say " Seeded admin: #{SEED_ADMIN_EMAIL} / #{SEED_ADMIN_PASSWORD}  (development only)"
    say " Seeded user:  #{SEED_USER_EMAIL} / #{SEED_USER_PASSWORD}  (development only)"
  else
    say " Database setup FAILED (see the errors above).", :red
    say " Check that PostgreSQL is running and reachable, then run: bin/dev-setup", :red
  end
  say ""
  say " Next steps:"
  say "   cd #{app_name}"
  say "   bin/dev                     # web + tailwind + sidekiq"
  say "   open http://#{CONFIG[:app_host_dev]}"
  say ""
  say " Edit .env.development to fill in any keys you skipped."
  say " Production env vars: see .env.production.example"
  say "========================================================\n", :green
end

def claude_md_contents
  <<~MD
    # CLAUDE.md

    Guidance for Claude / AI agents working in this Rails codebase. Read this
    before writing code.

    ## Stack

    - Ruby on Rails 8+, PostgreSQL, Redis
    - **Sidekiq** for background jobs (NOT Solid Queue - it has been removed)
    - **Devise** for authentication (confirmable, lockable, trackable enabled)
    - **Pundit** for authorization
    - **Stripe** for payments
    - **dry-rb** (dry-monads, dry-validation, dry-struct, dry-types) for service
      objects, contracts, and value objects
    - **RSpec** + FactoryBot + Faker for tests
    - **Lograge** + **Sentry** for observability
    - **Rack::Attack** + **Rack::Cors** for API hardening
    - **Email**: Resend in production, letter_opener in development, `:test` in test
      - Default `from:` set in `ApplicationMailer` via `MAIL_FROM` env var
      - Mailers extend `ApplicationMailer` and use Rails' standard ActionMailer API.
        Do not call `Resend.send_email` directly - go through ActionMailer so
        previews, tests, and the `:test` delivery method work uniformly.

    ## Architectural rules

    ### 1. Service objects, not fat models or fat controllers

    Any non-trivial business operation lives in `app/services/` as a subclass of
    `ApplicationService`. A service:

    - Has a single public entrypoint: `call` (invoke via `MyService.call(...)`)
    - Returns a `Dry::Monads::Result` - `Success(value)` or `Failure(reason)`
    - Never raises for expected failure modes; reserve exceptions for bugs
    - Is named for what it does: `CreateSubscription`, `ImportCsv`, `ChargeCustomer`

    ```ruby
    class ChargeCustomer < ApplicationService
      def initialize(user:, amount_cents:)
        @user = user
        @amount_cents = amount_cents
      end

      def call
        return Failure(:no_payment_method) unless @user.stripe_customer_id

        charge = Stripe::Charge.create(
          customer: @user.stripe_customer_id,
          amount:   @amount_cents,
          currency: "usd"
        )
        Success(charge)
      rescue Stripe::StripeError => e
        Failure(stripe_error: e.message)
      end
    end
    ```

    Callers pattern-match the result:

    ```ruby
    case ChargeCustomer.call(user:, amount_cents: 1500)
    in Success(charge) then redirect_to charge_path(charge.id)
    in Failure(:no_payment_method) then redirect_to billing_path
    in Failure(stripe_error:) then flash[:error] = stripe_error
    end
    ```

    ### 2. Validate input at the boundary with dry-validation

    Controller params and external payloads (Stripe webhooks, API requests) get
    validated by a `Dry::Validation::Contract` BEFORE they reach a service. Do not
    rely on Rails strong params alone for non-trivial shapes.

    ```ruby
    class CreateOrderContract < Dry::Validation::Contract
      params do
        required(:user_id).filled(:integer)
        required(:items).array(:hash) do
          required(:sku).filled(:string)
          required(:qty).filled(:integer, gt?: 0)
        end
      end
    end
    ```

    ### 3. Value objects are dry-struct, not Hash or OpenStruct

    Anything passed between layers (parser results, API responses, computed
    summaries) is a `Dry::Struct` with explicit, typed attributes. No untyped
    hashes flowing through service boundaries.

    ### 4. Models stay thin

    Models hold associations, scopes, validations, and trivial query helpers.
    They DO NOT hold multi-step business logic, third-party API calls, or
    side-effecting orchestration. Push that into a service.

    ### 5. Background jobs are thin wrappers

    A Sidekiq job's only responsibility is to deserialize arguments and call a
    service. Business logic belongs in the service so it stays testable
    synchronously.

    ```ruby
    class ImportCsvJob < ApplicationJob
      queue_as :default

      def perform(import_id)
        ImportCsv.call(import_id: import_id)
      end
    end
    ```

    ### 6. Authorization is Pundit, always

    Every controller action that touches a record runs through `authorize` or
    `policy_scope`. No ad-hoc `if current_user.admin?` checks scattered in
    controllers.

    ### 7. Idempotency for webhooks and external side-effects

    Stripe webhooks and other external callbacks must be idempotent. Track
    processed event IDs (e.g. a `processed_webhook_events` table) and short-circuit
    duplicates.

    ## Testing rules

    - RSpec, not Minitest
    - One spec file per service; cover Success and Failure branches explicitly
    - Use FactoryBot factories, not fixtures
    - Stub external HTTP (Stripe, etc.) - never hit the network in tests
    - Integration specs go in `spec/requests/`, not `spec/features/`

    ## Things NOT to do

    - Do not reintroduce Solid Queue / Solid Cache / Solid Cable - Sidekiq + Redis
      is the chosen stack
    - Do not add `rescue => e` blocks that swallow errors. If you can't handle it,
      let it raise to Sentry
    - Do not put business logic in controllers, models, or jobs
    - Do not return raw hashes from services - return monadic Results wrapping
      typed values
    - Do not use `OpenStruct` - use `Dry::Struct`
    - Do not skip validation contracts for "simple" endpoints; they grow
    - Do not bypass Pundit authorization with `skip_authorization` unless the
      action is genuinely public, and document why

    ## Conventions

    - Service files: `app/services/<verb>_<noun>.rb` defining `class VerbNoun`
    - Contract files: `app/contracts/<name>_contract.rb`
    - Value objects: `app/values/<name>.rb` (or colocated next to their service)
    - Job files: `app/jobs/<name>_job.rb`, one job per file, thin wrapper only

    ## Running things

    ```bash
    bin/dev-setup        # one-shot: bundle, db:prepare, db:seed
    bin/dev              # web + css + worker (Procfile.dev)
    bundle exec sidekiq  # background worker (standalone)
    bin/rails db:migrate
    bin/rails db:seed    # idempotent
    bundle exec rspec
    ```

    ## Seeded users (development)

    - `admin@example.com` / `password` - admin (can access `/sidekiq`)
    - `user@example.com`  / `password` - regular user
    - Plus 5 random Faker users in development

    Seeds are idempotent - re-running `db:seed` is safe. These demo accounts
    exist only in development and test. In any other environment `db:seed`
    creates a single admin from `SEED_ADMIN_EMAIL` / `SEED_ADMIN_PASSWORD`, and
    does nothing when those are unset. Never add fixed credentials to seeds
    that run in production.

    ## Security defaults (do not weaken)

    - Production forces HTTPS (`force_ssl`) and only answers for `APP_HOST` /
      `ALLOWED_HOSTS`
    - CORS for `/api/*` is an explicit allow-list from `CORS_ORIGINS`; no
      wildcard outside development and test
    - Rack::Attack throttles sign-in, sign-up, and every Devise endpoint that
      sends email, with counters in Redis
    - Devise runs in paranoid mode, so responses never reveal whether an email
      is registered
    - `/up` is public: never put exception messages or config values in its
      response

    ## Routes provided out of the box

    - `/`            - public home page
    - `/dashboard`   - authenticated landing page
    - `/up`          - health check (DB + Redis ping), returns JSON
    - `/sidekiq`     - Sidekiq web UI, gated on `current_user.admin?`
    - Devise routes (`/users/sign_in`, `/users/sign_up`, etc.)
  MD
end
