# One "helpful" vote per user and review (KI-043). product_reviews.helpful_count becomes the counter
# cache of these votes.
class CreateProductReviewVotes < ActiveRecord::Migration[8.1]
  def change
    create_table :product_review_votes do |t|
      t.references :product_review, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      t.timestamps
    end
    add_index :product_review_votes, %i[product_review_id user_id], unique: true
  end
end
