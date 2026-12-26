# Run using bin/ci — the same checks as .github/workflows/ci.yml
CI.run do
  step 'Setup', 'bin/setup --skip-server'
  step 'Style: Ruby', 'bin/rubocop'
  step 'Packages: dependencies', 'bin/check-packages'
  step 'Git: spec files are tracked', 'bin/check-gitignore'
  step 'Security: Gem audit', 'bin/bundler-audit'
  step 'Security: Brakeman code analysis', 'bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error'
  step 'Tests: RSpec', 'bundle exec rspec'
end
