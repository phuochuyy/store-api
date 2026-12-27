# frozen_string_literal: true

module Auth
  # The second step of an admin's sign-in, after the password, and what they can change about it later.
  # A failure has a +reason+: :required (no code was sent), :invalid or :locked.
  class TwoFactorService
    # Six digits can be guessed by somebody who has the password and enough tries.
    MAX_FAILURES = 5
    LOCK_TIME = 15.minutes

    class << self
      # Without a second factor, the first sign-in answers a new secret as +setup+, and the first right code
      # turns it on. That answers +recovery_codes+ and ends the sessions that began with a password alone.
      def sign_in(user, code)
        two_factor = user.two_factor || TwoFactor.create_or_find_by!(user: user)
        two_factor.with_lock do
          next ask(two_factor) if code.blank?

          two_factor.enabled? ? check(two_factor, code) : enable(user, two_factor, code)
        end
      end

      # New recovery codes; the old ones stop working.
      def replace_recovery_codes(user, code)
        confirmed(user, code) { |two_factor| { recovery_codes: two_factor.replace_recovery_codes! } }
      end

      # Forgets the app and signs the user out everywhere. An admin sets up another one at the next sign-in.
      def reset(user, code)
        confirmed(user, code) { remove(user) }
      end

      # Without a code, for whoever lost their phone and the recovery codes: see lib/tasks/two_factor.rake.
      def remove(user)
        user.two_factor.destroy!
        user.sign_out_everywhere!
        Rails.logger.info "Two-factor sign-in removed for user: #{user.id}"
        { success: true }
      end

      private

      def confirmed(user, code)
        two_factor = user.two_factor
        two_factor.with_lock do
          next failure(:required, 'Two-factor code required') if code.blank?

          result = check(two_factor, code)
          result[:success] ? result.merge(yield(two_factor)) : result
        end
      end

      def ask(two_factor)
        return failure(:required, 'Two-factor code required') if two_factor.enabled?

        two_factor.renew_secret!
        failure(:required, 'Add the account to an authenticator app, then sign in with a code from it',
                setup: { secret: two_factor.secret, otpauth_uri: two_factor.otpauth_uri })
      end

      # Raises the version on +user+ itself, for the tokens they get next. two_factor.user is another copy,
      # because locking reloads.
      def enable(user, two_factor, code)
        return invalid unless two_factor.accept!(code)

        two_factor.update!(enabled_at: Time.current)
        user.sign_out_everywhere!
        Rails.logger.info "Two-factor sign-in set up for user: #{user.id}"
        { success: true, recovery_codes: two_factor.replace_recovery_codes! }
      end

      def check(two_factor, code)
        return failure(:locked, 'Too many wrong codes. Try again later') if two_factor.locked?

        if two_factor.accept!(code)
          two_factor.update!(failed_attempts: 0, locked_until: nil)
          return { success: true }
        end

        count_failure(two_factor)
        invalid
      end

      def count_failure(two_factor)
        failures = two_factor.failed_attempts + 1
        return two_factor.update!(failed_attempts: failures) if failures < MAX_FAILURES

        two_factor.update!(failed_attempts: 0, locked_until: LOCK_TIME.from_now)
        Rails.logger.warn "Two-factor codes of user #{two_factor.user_id} refused for #{LOCK_TIME.inspect}: " \
                          'too many wrong ones, by somebody who knows the password'
      end

      def invalid
        failure(:invalid, 'Invalid two-factor code')
      end

      def failure(reason, error, **)
        { success: false, reason: reason, error: error, ** }
      end
    end
  end
end
