require 'rails_helper'
require 'rake'

RSpec.describe 'two_factor:reset' do
  before(:all) do
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    load Rails.root.join('lib/tasks/two_factor.rake')
  end

  def run(email)
    stub_const('ENV', ENV.to_h.merge('EMAIL' => email))
    Rake::Task['two_factor:reset'].execute
  end

  it 'lets an admin who lost everything set it up again' do
    admin = create(:user, :admin)

    expect { run(" #{admin.email.upcase} ") }.to output(/Removed/).to_stdout
    expect(admin.reload.two_factor).to be_nil
  end

  it 'says so when there is nothing to remove' do
    expect { run(create(:user).email) }.to raise_error(SystemExit).and output(/no two-factor/).to_stderr
    expect { run('nobody@example.com') }.to raise_error(SystemExit).and output(/No such user/).to_stderr
  end
end
