class PasswordResetMailer < ApplicationMailer
  def reset_email(reset_token)
    mail(to: reset_token.user.email, subject: I18n.t('mailers.password_reset.subject'),
         body: I18n.t('mailers.password_reset.body', token: reset_token.token))
  end
end
