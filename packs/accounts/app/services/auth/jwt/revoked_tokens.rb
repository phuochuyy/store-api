# frozen_string_literal: true

require 'aws-sdk-dynamodb'

module Auth
  module Jwt
    # The tokens that were revoked before they expired, in a DynamoDB table. Each is known by its id (`jti`), which
    # is part of what is signed. The text of a token will not do: the same token can be written in several ways.
    #
    # DynamoDB deletes a row once its token has expired, because it is refused without it from then on.
    module RevokedTokens
      # Nobody knows whether a token was revoked, so it must not be accepted.
      class Unavailable < StandardError; end

      TABLE = ENV['REVOKED_TOKENS_TABLE'].presence || "store_api_#{Rails.env}_revoked_tokens"
      # Every request of somebody who is signed in waits for the answer.
      LIMITS = { http_open_timeout: 1, http_read_timeout: 1, max_attempts: 2 }.freeze

      class << self
        # @return [Boolean] Whether it was still valid. Of several requests with the same token, one gets true
        def add(payload)
          call(:put_item, item: { jti: payload.fetch('jti'), expires_at: payload.fetch('exp') },
                          condition_expression: 'attribute_not_exists(jti)')
          true
        rescue Aws::DynamoDB::Errors::ConditionalCheckFailedException
          false
        end

        # Without consistent_read, DynamoDB may not know yet what was revoked a moment ago.
        def include?(jti)
          call(:get_item, key: { jti: jti }, consistent_read: true).item.present?
        end

        # Can be called again. When the table is there, made by Terraform for example, it only looks at it.
        def create_table
          unless table?
            client.create_table(table_name: TABLE, billing_mode: 'PAY_PER_REQUEST',
                                attribute_definitions: [{ attribute_name: 'jti', attribute_type: 'S' }],
                                key_schema: [{ attribute_name: 'jti', key_type: 'HASH' }])
          end
          client.wait_until(:table_exists, { table_name: TABLE }, delay: 1)
          delete_expired_rows
        end

        private

        def table?
          client.describe_table(table_name: TABLE).present?
        rescue Aws::DynamoDB::Errors::ResourceNotFoundException
          false
        end

        def delete_expired_rows
          status = client.describe_time_to_live(table_name: TABLE).time_to_live_description&.time_to_live_status
          return if %w[ENABLED ENABLING].include?(status)

          client.update_time_to_live(table_name: TABLE,
                                     time_to_live_specification: { enabled: true, attribute_name: 'expires_at' })
        end

        def call(operation, **)
          client.public_send(operation, table_name: TABLE, **)
        rescue Aws::DynamoDB::Errors::ConditionalCheckFailedException
          raise
        rescue StandardError => e
          raise Unavailable, "#{e.class}: #{e.message}"
        end

        def client
          @client ||= Aws::DynamoDB::Client.new(**LIMITS, **(Rails.env.production? ? {} : local))
        end

        # DynamoDB Local takes any credentials. They are given so that development never uses those of a real
        # account that the machine may have. In production the SDK finds the region and the credentials itself.
        def local
          { endpoint: ENV['AWS_ENDPOINT_URL_DYNAMODB'].presence || 'http://localhost:8001', region: 'us-east-1',
            credentials: Aws::Credentials.new('local', 'local') }
        end
      end
    end
  end
end
