# frozen_string_literal: true

# An authenticator app as the second step of signing in (TOTP, RFC 6238), with recovery codes for a lost phone.
#
# It counts once enabled_at is set: when the user has shown that their app gives the right codes.
# Call the methods that take a code under with_lock, so that two requests cannot use the same one.
class TwoFactor < ApplicationRecord
  ISSUER = 'Store API'
  RECOVERY_CODES = 10
  # Seconds that the clocks of the phone and the server may differ.
  DRIFT = 30

  belongs_to :user

  # A copy of the database is not enough to make codes. With another secret_key_base nobody can read the secrets:
  # see "Two-factor sign-in" in docs/operations.md.
  encrypts :secret, key: Rails.application.key_generator.generate_key('two_factor').unpack1('H*')

  before_validation(on: :create) { self.secret ||= ROTP::Base32.random }

  def enabled?
    enabled_at.present?
  end

  def locked?
    locked_until.present? && locked_until.future?
  end

  # What the app reads from a QR code.
  def otpauth_uri
    totp.provisioning_uri(user.email)
  end

  # Before it is enabled only: whoever saw an earlier secret cannot use it.
  def renew_secret!
    update!(secret: ROTP::Base32.random, last_code_at: nil)
  end

  # @param code [String] Six digits from the app, or a recovery code
  # @return [Boolean] Whether it was right. It is then used up
  def accept!(code)
    code = code.to_s.gsub(/[\s-]/, '').upcase
    code.match?(/\A\d{6}\z/) ? accept_app_code!(code) : accept_recovery_code!(code)
  end

  # @return [Array<String>] The only time they can be read: the database has their digests
  def replace_recovery_codes!
    codes = Array.new(RECOVERY_CODES) { ROTP::Base32.random(10) }
    update!(recovery_code_digests: codes.map { |code| digest(code) })
    codes.map { |code| code.scan(/.{4}/).join('-') }
  end

  private

  def totp
    ROTP::TOTP.new(secret, issuer: ISSUER)
  end

  def accept_app_code!(code)
    used_at = totp.verify(code, drift_behind: DRIFT, drift_ahead: DRIFT, after: last_code_at)
    used_at.present? && update!(last_code_at: used_at)
  end

  def accept_recovery_code!(code)
    return false unless recovery_code_digests.include?(digest(code))

    update!(recovery_code_digests: recovery_code_digests - [digest(code)])
  end

  # The codes are 80 random bits, too many to try, so they need no slow hash like passwords do.
  def digest(code)
    Digest::SHA256.hexdigest(code)
  end
end
