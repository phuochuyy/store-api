# frozen_string_literal: true

module Users
  # Reads user addresses: list (with filters), default address, set default.
  class AddressDataService
    class << self
      # @param user [User] User to get addresses for
      # @param filters [Hash] Filter parameters
      # @return [Hash] Result with addresses
      def get_user_addresses(user:, **filters)
        return { success: false, error: 'User not found' } unless user

        addresses = build_addresses_query(user, filters)
        {
          success: true,
          addresses: addresses.map { |address| address_data(address) },
          total_count: addresses.count
        }
      rescue StandardError => e
        Rails.logger.error "Get user addresses error: #{e.message}"
        {
          success: false,
          error: 'Failed to retrieve addresses',
          details: e.message
        }
      end

      # @param user [User] User to get default address for
      # @param address_type [String] Type of address (shipping/billing)
      # @return [Hash] Result with default address
      def get_default_address(user, address_type = 'shipping')
        return { success: false, error: 'User not found' } unless user

        default_address = user.user_addresses.find_by(
          address_type: address_type,
          is_default: true
        )

        if default_address
          {
            success: true,
            address: address_data(default_address)
          }
        else
          {
            success: false,
            error: "No default #{address_type} address found"
          }
        end
      end

      # @param address [UserAddress] Address to set as default
      # @return [Hash] Result with success status
      def update_default_address(address)
        return { success: false, error: 'Address not found' } unless address

        address.set_as_default!
        {
          success: true,
          message: 'Default address updated successfully'
        }
      rescue StandardError => e
        Rails.logger.error "Set default address error: #{e.message}"
        {
          success: false,
          error: 'Failed to set default address',
          details: e.message
        }
      end

      # Serialize address data
      # @param address [UserAddress] Address to serialize
      # @return [Hash] Serialized address data
      def address_data(address)
        return {} unless address

        {
          id: address.id,
          full_name: address.full_name,
          address_line1: address.address_line1,
          address_line2: address.address_line2,
          city: address.city,
          state: address.state,
          postal_code: address.postal_code,
          country: address.country,
          phone: address.phone,
          address_type: address.address_type,
          is_default: address.is_default,
          created_at: address.created_at,
          updated_at: address.updated_at
        }
      end

      private

      def build_addresses_query(user, filters)
        addresses = user.user_addresses

        addresses = addresses.where(address_type: filters[:address_type]) if filters[:address_type].present?
        addresses = addresses.where(is_default: filters[:is_default]) if filters[:is_default].present?
        addresses = addresses.where(city: filters[:city]) if filters[:city].present?
        addresses = addresses.where(country: filters[:country]) if filters[:country].present?

        addresses.order(:created_at)
      end
    end
  end
end
