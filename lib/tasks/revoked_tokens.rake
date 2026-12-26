namespace :revoked_tokens do
  desc 'Create the DynamoDB table of the revoked tokens, unless it exists'
  task create_table: :environment do
    Auth::Jwt::RevokedTokens.create_table
    puts "The table #{Auth::Jwt::RevokedTokens::TABLE} is ready"
  end
end
