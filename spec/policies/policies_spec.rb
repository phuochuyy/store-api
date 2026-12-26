require 'rails_helper'

# Every policy, checked the way controllers use it: through Auth::TokenValidationService.authorize
# (what authorize! calls) and through each policy's Scope (what policy_scope calls).
RSpec.describe 'Policies' do
  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }

  def allowed?(user, resource, action)
    Auth::TokenValidationService.authorize(user, resource, action)[:success]
  end

  def denial(user, resource, action)
    Auth::TokenValidationService.authorize(user, resource, action)[:error]
  end

  admin_only = {
    Order => %i[create update destroy confirm cancel ship deliver],
    OrderItem => %i[create update destroy],
    Payment => %i[index update destroy refund confirm record_manual_refund],
    PaymentMethod => %i[create update destroy stats validate_config],
    StockAlert => %i[index show update destroy],
    Product => %i[create update destroy upload_image remove_image],
    ProductVariant => %i[create update destroy],
    Brand => %i[create update destroy],
    Category => %i[create update destroy],
    Discount => %i[index show create update destroy stats generate_codes],
    Promotion => %i[create update destroy stats],
    ProductReview => %i[moderate],
    ReturnRequest => %i[update],
    User => %i[index create destroy revoke_all_tokens],
    statistics: %i[dashboard inventory sales],
    shipping: %i[zones],
    tax: %i[rates]
  }

  admin_only.each do |resource, actions|
    describe "#{resource.is_a?(Symbol) ? resource.to_s.camelize : resource.name}Policy" do
      actions.each do |action|
        it "lets only admins #{action}" do
          expect(allowed?(admin, resource, action)).to be true
          expect(allowed?(customer, resource, action)).to be false
          expect(denial(customer, resource, action)).to eq('Admin access required')
        end
      end
    end
  end

  describe 'actions open to any signed-in user' do
    {
      Product => %i[index show], ProductVariant => %i[index show], Brand => %i[index show],
      Category => %i[index show], Discount => %i[validate],
      Promotion => %i[index show apply applicable]
    }.each do |resource, actions|
      actions.each do |action|
        it "lets a customer #{action} #{resource.name.pluralize.underscore.humanize(capitalize: false)}" do
          expect(allowed?(customer, resource, action)).to be true
        end
      end
    end
  end

  describe ProductReviewPolicy do
    let(:review) { create(:product_review, user: customer) }
    let(:stranger) { create(:user) }

    it 'lets only the author update a review' do
      expect(allowed?(customer, review, :update)).to be true
      expect(allowed?(admin, review, :update)).to be false
      expect(denial(stranger, review, :update)).to eq('You can only update your own reviews')
    end

    it 'lets the author or an admin delete a review' do
      expect(allowed?(customer, review, :destroy)).to be true
      expect(allowed?(admin, review, :destroy)).to be true
      expect(denial(stranger, review, :destroy)).to eq('You can only delete your own reviews')
    end

    it 'shows customers approved reviews and their own, and admins every review' do
      approved = create(:product_review)
      pending_mine = create(:product_review, :pending, user: customer)
      pending_other = create(:product_review, :pending)

      expect(ProductReviewPolicy::Scope.new(customer, ProductReview).resolve)
        .to contain_exactly(approved, pending_mine)
      expect(ProductReviewPolicy::Scope.new(admin, ProductReview).resolve)
        .to contain_exactly(approved, pending_mine, pending_other)
    end
  end

  describe UserPolicy do
    it 'lets users read and update only themselves' do
      other = create(:user)

      expect(allowed?(customer, customer, :show)).to be true
      expect(allowed?(customer, customer, :update)).to be true
      expect(allowed?(customer, other, :show)).to be false
      expect(denial(customer, other, :update)).to eq('Access denied')
      expect(allowed?(admin, other, :update)).to be true
    end
  end

  describe 'scopes' do
    def scope(model, user)
      "#{model.name}Policy::Scope".constantize.new(user, model).resolve
    end

    let(:own_order) { create(:order, user: customer) }
    let(:other_order) { create(:order) }

    it 'limits orders to the customer’s own' do
      expect(scope(Order, customer)).to contain_exactly(own_order)
      expect(scope(Order, admin)).to contain_exactly(own_order, other_order)
    end

    it 'limits order items and payments to those of the customer’s orders' do
      own_item = create(:order_item, order: own_order)
      other_item = create(:order_item, order: other_order)
      own_payment = create(:payment, order: own_order)
      other_payment = create(:payment, order: other_order)

      expect(scope(OrderItem, customer)).to contain_exactly(own_item)
      expect(scope(OrderItem, admin)).to contain_exactly(own_item, other_item)
      expect(scope(Payment, customer)).to contain_exactly(own_payment)
      expect(scope(Payment, admin)).to contain_exactly(own_payment, other_payment)
    end

    it 'limits return requests to the customer’s own' do
      own = ReturnRequest.create!(user: customer, order: own_order, reason: 'Arrived broken')
      other = ReturnRequest.create!(user: other_order.user, order: other_order, reason: 'Arrived broken')

      expect(scope(ReturnRequest, customer)).to contain_exactly(own)
      expect(scope(ReturnRequest, admin)).to contain_exactly(own, other)
    end

    it 'gives nothing to a policy without its own scope unless the user is an admin' do
      create(:payment_method)

      expect(scope(PaymentMethod, customer)).to be_empty
      expect(scope(PaymentMethod, admin).count).to eq(1)
    end
  end
end
