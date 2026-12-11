require 'rails_helper'

# ReviewsController authorizes update and destroy through ProductReviewPolicy.
RSpec.describe 'Review authorization', type: :request do
  let(:author) { create(:user) }
  let(:stranger) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let!(:review) { create(:product_review, user: author, content: 'Battery lasts all day') }

  def update_review(as:)
    patch "/api/v1/products/reviews/#{review.id}",
          params: { review: { content: 'Battery lasts two days' } }, headers: auth_headers(as), as: :json
  end

  def delete_review(as:)
    delete "/api/v1/products/reviews/#{review.id}", headers: auth_headers(as)
  end

  describe 'PATCH /api/v1/products/reviews/:id' do
    it 'lets the author update the review and sends it back for approval' do
      update_review(as: author)

      expect(response).to have_http_status(:ok)
      expect(review.reload).to have_attributes(content: 'Battery lasts two days', status: 'pending')
    end

    it 'refuses anyone else, admins included' do
      [stranger, admin].each do |user|
        update_review(as: user)

        expect(response).to have_http_status(:forbidden)
        expect(response.parsed_body['message']).to eq('You can only update your own reviews')
      end
      expect(review.reload.content).to eq('Battery lasts all day')
    end
  end

  describe 'DELETE /api/v1/products/reviews/:id' do
    it 'refuses another customer' do
      delete_review(as: stranger)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['message']).to eq('You can only delete your own reviews')
      expect(ProductReview.exists?(review.id)).to be true
    end

    it 'lets an admin delete the review' do
      delete_review(as: admin)

      expect(response).to have_http_status(:ok)
      expect(ProductReview.exists?(review.id)).to be false
    end

    it 'lets the author delete the review' do
      delete_review(as: author)

      expect(response).to have_http_status(:ok)
      expect(ProductReview.exists?(review.id)).to be false
    end
  end
end
