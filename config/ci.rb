# Run using bin/ci — the same checks as .github/workflows/ci.yml
CI.run do
  step 'Setup', 'bin/setup --skip-server'
  step 'Style: Ruby', 'bin/rubocop'
  step 'Packages: dependencies', 'bin/check-packages'
  step 'Git: spec files are tracked', 'bin/check-gitignore'
  step 'Security: Gem audit', 'bin/bundler-audit'
  step 'Security: Brakeman code analysis', 'bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error'
  step 'Tests: RSpec', 'bundle exec rspec'

  notifications = 'cd services/notifications && BUNDLE_GEMFILE=Gemfile'
  step 'Notifications: Setup', "#{notifications} bundle install --quiet && #{notifications} bin/rails db:prepare"
  step 'Notifications: Gem audit', 'bin/bundler-audit check services/notifications'
  step 'Notifications: Brakeman', 'bin/brakeman --path services/notifications --quiet --no-pager --exit-on-warn'
  step 'Notifications: RSpec', "#{notifications} bundle exec rspec"
end
