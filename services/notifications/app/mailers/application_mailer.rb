class ApplicationMailer < ActionMailer::Base
  self.delivery_job = EmailJob

  default from: -> { ENV['MAIL_FROM'].presence || 'noreply@store-api.com' }
  layout 'mailer'
  helper MoneyHelper
end
