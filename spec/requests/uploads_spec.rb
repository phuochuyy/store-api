require 'rails_helper'

RSpec.describe 'Uploads', type: :request do
  # KI-069
  %w[/rails/active_storage/direct_uploads /rails/active_storage/direct_uploads.json].each do |path|
    it "does not let strangers store files at #{path}" do
      blob = { filename: 'a.html', byte_size: 5, checksum: Digest::MD5.base64digest('hello'), content_type: 'text/html' }

      expect { post path, params: { blob: }, as: :json }.not_to change(ActiveStorage::Blob, :count)
      expect(response).to have_http_status(:not_found)
    end
  end
end
