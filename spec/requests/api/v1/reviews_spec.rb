require 'swagger_helper'

RSpec.describe 'Product reviews API', type: :request do
  extend ContractSchemas

  let(:author) { create(:user, name: 'Ann Lee') }
  let(:reader) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:current_user) { reader }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  let(:phone) { create(:product, name: 'Phone') }
  let!(:approved) { create(:product_review, user: author, product: phone, content: 'Battery lasts all day') }
  let!(:pending) { create(:product_review, :pending, product: phone, content: 'Not yet moderated') }

  list = envelope({ reviews: { type: :array, items: ref('ProductReview') }, pagination: ref('Pagination') })

  path '/api/v1/products/reviews' do
    get 'List reviews' do
      tags 'Product Reviews'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :status, in: :query, type: :string, required: false

      response '200', 'approved reviews, with the author by name only' do
        schema(list)
        run_test! do |response|
          reviews = response.parsed_body.dig('data', 'reviews')
          expect(reviews.pluck('id')).to eq([approved.id])
          expect(reviews.first['user']).to eq('id' => author.id, 'name' => 'Ann Lee')
          expect(response.body).not_to include(author.email)
        end
      end

      response '200', 'a customer asking for pending reviews still gets approved ones' do
        let(:status) { 'pending' }

        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'reviews').pluck('id')).to eq([approved.id])
        end
      end

      response '200', 'the moderation queue for admins' do
        let(:current_user) { admin }
        let(:status) { 'pending' }

        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'reviews').pluck('id')).to eq([pending.id])
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/products/{product_id}/reviews' do
    parameter name: :product_id, in: :path, type: :integer
    let(:product_id) { phone.id }

    get 'List reviews of a product' do
      tags 'Product Reviews'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'approved reviews of the product' do
        before { create(:product_review) }

        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'reviews').pluck('id')).to eq([approved.id])
        end
      end

      response '404', 'unknown product' do
        let(:product_id) { 0 }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    post 'Review a product' do
      tags 'Product Reviews'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: ref('ProductReviewRequest')

      let(:body) { { review: { rating: 4, title: 'Solid', content: 'Does the job', verified_purchase: true } } }

      response '201', 'pending; verified_purchase comes from orders, not the request' do
        schema envelope({ review: ref('ProductReview') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'review')).to include('status' => 'pending',
                                                                        'verified_purchase' => false)
        end
      end

      response '201', 'a verified purchase after a delivered order' do
        before do
          order = create(:order, :delivered, user: reader)
          create(:order_item, order: order, product: phone)
        end

        schema envelope({ review: ref('ProductReview') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'review', 'verified_purchase')).to be true
        end
      end

      response '422', 'already reviewed' do
        let(:current_user) { author }

        schema ref('ErrorResponse')
        run_test!
      end

      response '422', 'rating out of range' do
        let(:body) { { review: { rating: 6 } } }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/products/reviews/{id}' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { approved.id }

    get 'Get a review' do
      tags 'Product Reviews'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'an approved review' do
        schema envelope({ review: ref('ProductReview') })
        run_test!
      end

      response '200', 'my own pending review' do
        let(:id) { pending.id }
        let(:current_user) { pending.user }

        schema envelope({ review: ref('ProductReview') })
        run_test!
      end

      response '404', "someone else's pending review" do
        let(:id) { pending.id }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Edit my review' do
      tags 'Product Reviews'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: ref('ProductReviewRequest')

      let(:current_user) { author }
      let(:body) { { review: { rating: 3 } } }

      response '200', 'back to pending' do
        schema envelope({ review: ref('ProductReview') })
        run_test! do
          expect(approved.reload).to have_attributes(rating: 3, status: 'pending')
        end
      end

      response '403', 'not the author' do
        let(:current_user) { reader }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Delete a review' do
      tags 'Product Reviews'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'by an admin' do
        let(:current_user) { admin }

        run_test! do
          expect(ProductReview.exists?(approved.id)).to be false
        end
      end

      response '403', 'neither the author nor an admin' do
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/products/reviews/{id}/helpful' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { approved.id }

    post 'Mark a review as helpful' do
      tags 'Product Reviews'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'counted once' do
        schema envelope({ review: ref('ProductReview') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'review', 'helpful_count')).to eq(1)
        end
      end

      response '422', 'a second vote' do
        before { approved.votes.create!(user: reader) }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('You already marked this review as helpful')
          expect(approved.reload.helpful_count).to eq(1)
        end
      end

      response '422', 'my own review' do
        let(:current_user) { author }

        schema ref('ErrorResponse')
        run_test!
      end

      response '422', 'a review that is not approved' do
        let(:current_user) { admin }
        let(:id) { pending.id }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Take back my helpful vote' do
      tags 'Product Reviews'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'removed' do
        before { approved.votes.create!(user: reader) }

        schema envelope({ review: ref('ProductReview') })
        run_test! do
          expect(approved.reload.helpful_count).to eq(0)
        end
      end

      response '404', 'no vote to remove' do
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/products/reviews/{id}/moderate' do
    parameter name: :id, in: :path, type: :integer
    parameter name: :body, in: :body, schema: { type: :object, properties: { status: { type: :string } } }
    let(:id) { pending.id }
    let(:body) { { status: 'approved' } }

    patch 'Approve or reject a review (admin)' do
      tags 'Product Reviews'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'

      response '200', 'approved, and the author is told' do
        let(:current_user) { admin }

        schema envelope({ review: ref('ProductReview') })
        run_test! do
          expect(pending.reload.status).to eq('approved')
          expect(pending.user.notifications.pluck(:notification_type)).to eq(['review_approved'])
        end
      end

      response '422', 'unknown status' do
        let(:current_user) { admin }
        let(:body) { { status: 'pending' } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '403', 'customers cannot moderate' do
        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Admin access required')
          expect(pending.reload.status).to eq('pending')
        end
      end
    end
  end
end
