# frozen_string_literal: true

module Api
  module V1
    module Products
      # Everybody reads approved reviews. Customers also read their own, write one review per product, and mark
      # other people's reviews as helpful. A new or edited review waits for an admin to approve it.
      class ReviewsController < Api::V1::BaseController
        allow_guests only: %i[index show]
        before_action :set_product, only: %i[index create]
        before_action -> { authorize!(:moderate, ProductReview) }, only: %i[moderate]
        before_action :set_review, only: %i[show update destroy helpful remove_helpful moderate]
        before_action -> { authorize!(action_name, @review) }, only: %i[update destroy]

        def index
          reviews = paginate(reviews_query, page: params[:page], per_page: params[:per_page] || 10)

          data = {
            reviews: reviews.map { |review| review_serializer(review) },
            pagination: pagination_meta(reviews)
          }
          render_success(data, 'Reviews retrieved successfully')
        end

        def show
          render_success({ review: review_serializer(@review) }, 'Review retrieved successfully')
        end

        def create
          if @product.product_reviews.exists?(user: current_user)
            return render_error('You have already reviewed this product', :unprocessable_content)
          end

          @review = @product.product_reviews.build(review_params.merge(user: current_user, status: 'pending'))

          if @review.save
            render_success({ review: review_serializer(@review) },
                           'Review created successfully. Pending admin approval.', :created)
          else
            render_error('Review could not be created', :unprocessable_content, @review.errors.full_messages)
          end
        end

        # An edited review goes back to pending until an admin approves it again.
        def update
          if @review.update(review_params.merge(status: 'pending'))
            render_success({ review: review_serializer(@review) },
                           'Review updated successfully. Pending admin approval.')
          else
            render_error('Review could not be updated', :unprocessable_content, @review.errors.full_messages)
          end
        end

        def destroy
          @review.destroy
          render_success(nil, 'Review deleted successfully')
        end

        # POST /products/reviews/:id/helpful: one vote per user, never on one's own review.
        def helpful
          return render_error('Only approved reviews can be voted on', :unprocessable_content) unless approved?

          vote = @review.votes.build(user: current_user)
          if vote.save
            render_success({ review: review_serializer(@review.reload) }, 'Marked as helpful')
          else
            render_error(vote.errors.full_messages.to_sentence, :unprocessable_content)
          end
        end

        # DELETE /products/reviews/:id/helpful: takes the user's vote back.
        def remove_helpful
          vote = @review.votes.find_by(user: current_user)
          return render_error('You have not marked this review as helpful', :not_found) unless vote

          vote.destroy
          render_success({ review: review_serializer(@review.reload) }, 'Helpful mark removed')
        end

        # PATCH /products/reviews/:id/moderate (admin): approve or reject, and tell the author.
        def moderate
          status = params[:status].to_s
          unless %w[approved rejected].include?(status)
            return render_error('status must be approved or rejected', :unprocessable_content)
          end

          ProductReview.transaction do
            @review.update!(status: status)
            notify_author(@review)
          end
          render_success({ review: review_serializer(@review) }, "Review #{status}")
        end

        private

        # Customers see approved reviews only; admins can list another status, such as pending.
        def reviews_query
          reviews = ProductReview.where(product: @product || policy_scope(Product))
          reviews = reviews.includes(:user, :product).recent
          return reviews.where(status: params[:status]) if current_user&.admin? && params[:status].present?

          reviews.approved
        end

        def set_product
          return if params[:product_id].blank? && action_name == 'index'

          @product = policy_scope(Product).lookup(params[:product_id])
          render_error('Product not found', :not_found) unless @product
        end

        # A review the user may not see (someone else's pending or rejected review) answers 404.
        def set_review
          @review = policy_scope(ProductReview).find_by(id: params[:id])
          render_error('Review not found', :not_found) unless @review
        end

        def approved?
          @review.status == 'approved'
        end

        def notify_author(review)
          Notification.create!(
            user: review.user,
            notification_type: "review_#{review.status}",
            title: "Your review was #{review.status}",
            message: "Your review of #{review.product.name} was #{review.status}."
          )
        end

        # verified_purchase is set from the author's delivered orders, never from the request.
        def review_params
          params.expect(review: %i[rating title content])
        end

        # Reviews are shown to other customers: the author appears by name only.
        def review_serializer(review)
          {
            id: review.id,
            user: { id: review.user.id, name: review.user.name },
            product: { id: review.product.id, name: review.product.name },
            rating: review.rating,
            title: review.title,
            content: review.content,
            status: review.status,
            verified_purchase: review.verified_purchase || false,
            helpful_count: review.helpful_count || 0,
            created_at: review.created_at,
            updated_at: review.updated_at
          }
        end
      end
    end
  end
end
