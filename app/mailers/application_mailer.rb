class ApplicationMailer < ActionMailer::Base
  default from: -> { ENV.fetch('MAIL_FROM', nil).presence || 'noreply@store-api.com' }
  layout 'mailer'
end
