namespace :two_factor do
  desc 'Let an admin without phone and recovery codes set up two-factor sign-in again: EMAIL=admin@example.com'
  task reset: :environment do
    user = User.find_by(email: ENV.fetch('EMAIL').strip.downcase) || abort('No such user')
    abort('This user has no two-factor sign-in') unless user.two_factor

    Auth::TwoFactorService.remove(user)
    puts 'Removed. The user is signed out, and sets it up again at the next sign-in'
  end
end
