require 'swagger_helper'

# What is said of a category holds for those below it.
RSpec.describe 'Category tree', type: :request do
  extend ContractSchemas

  let(:admin) { create(:user, :admin) }
  let(:customer) { create(:user) }
  let(:Authorization) { auth_headers(customer)['Authorization'] }

  let!(:clothing) { create(:category, name: 'Clothing') }
  let!(:shirts) { create(:category, name: 'Shirts', parent: clothing) }
  let!(:tees) { create(:category, name: 'Tees', parent: shirts) }
  let!(:shoes) { create(:category, name: 'Shoes') }
  let!(:coat) { create(:product, name: 'Coat', category: clothing, price: 100) }
  let!(:tee) { create(:product, name: 'Tee', category: tees, price: 100) }
  let!(:boot) { create(:product, name: 'Boot', category: shoes, price: 100) }

  def api(verb, path, as: customer, body: nil)
    public_send(verb, "/api/v1#{path}", params: body&.to_json, headers: auth_headers(as))
    response.parsed_body['data']
  end

  path '/api/v1/categories/tree' do
    get 'The category tree' do
      tags 'Categories'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'every category, each with the ones below it' do
        schema envelope({ categories: { type: :array, items: ref('CategoryTree') } })
        run_test! do |response|
          outline = lambda do |nodes|
            nodes.map { |node| [node['name'], node['products_count'], outline.call(node['children'])] }
          end
          expect(outline.call(response.parsed_body.dig('data', 'categories')))
            .to eq([['Clothing', 2, [['Shirts', 1, [['Tees', 1, []]]]]], ['Shoes', 1, []]])
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  it 'keeps its route free of slugs' do
    segments = Rails.application.routes.routes.filter_map do |route|
      route.path.spec.to_s[%r{\A/api/v1/categories/(\w+)}, 1]
    end

    expect(Category.reserved_slugs).to match_array(segments.uniq)
  end

  it 'filters products by a category and those below it' do
    ['', '/search'].each do |path|
      found = ->(id) { api(:get, "/products#{path}?category_id=#{id}")['products'].pluck('name') }

      expect(found.call(clothing.id)).to match_array(%w[Coat Tee])
      expect(found.call(shirts.id)).to eq(['Tee'])
      expect(found.call(shoes.id)).to eq(['Boot'])
      expect(found.call('abc')).to eq([])
    end
  end

  it 'shows a category with those above and below it, and their products' do
    shown = api(:get, '/categories/shirts')

    expect(shown['ancestors']).to eq([{ 'id' => clothing.id, 'name' => 'Clothing', 'slug' => 'clothing' }])
    expect(shown['children'].pluck('name', 'parent_id', 'products_count')).to eq([['Tees', shirts.id, 1]])
    expect(shown['products'].pluck('name')).to eq(['Tee'])
    expect(api(:get, '/categories/clothing')['products'].pluck('name')).to match_array(%w[Coat Tee])
  end

  describe 'as an admin' do
    it 'places a category when it is created, moves it, and puts it back at the top' do
      body = { name: 'Boots', description: 'Long enough to be valid', parent_id: shoes.id }
      created = api(:post, '/categories', as: admin, body: { category: body })
      expect(created['category']).to include('slug' => 'boots', 'parent_id' => shoes.id)

      [clothing.id, nil].each do |parent_id|
        moved = api(:patch, '/categories/boots', as: admin, body: { category: { parent_id: parent_id } })
        expect(moved['category']['parent_id']).to eq(parent_id)
      end
    end

    it 'explains why a category cannot go somewhere' do
      { clothing => [tees.id, 'Parent cannot be the category itself or one below it'],
        shoes => [tees.id, 'Parent would make the tree deeper than 3 levels'],
        tees => ['abc', 'Parent must exist'] }.each do |category, (parent_id, error)|
        api(:patch, "/categories/#{category.id}", as: admin, body: { category: { parent_id: parent_id } })
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body['errors']).to eq([error])
      end
    end

    it 'cannot delete a category with others below it' do
      tee.destroy!
      api(:delete, '/categories/shirts', as: admin)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['errors']).to eq(['Cannot delete record because dependent children exist'])
      expect(Category.exists?(shirts.id)).to be true
    end
  end

  describe 'rules about a category' do
    def order_of(product) = create(:order).tap { |order| create(:order_item, order: order, product: product) }

    it 'applies its discounts to those below it' do
      discount = build(:discount, applies_to: 'categories', applies_to_ids: clothing.id.to_s)

      expect(discount.applies_to_items?(order_of(tee).order_items)).to be true
      expect(discount.applies_to_items?(order_of(boot).order_items)).to be false
      discount.applies_to_ids = tees.id.to_s
      expect(discount.applies_to_items?(order_of(coat).order_items)).to be false
    end

    it 'applies its promotions to those below it' do
      promotion = Promotion.new(name: 'Buy one', promotion_type: 'buy_x_get_y', is_active: true,
                                conditions: { category_ids: [clothing.id] },
                                benefits: { buy_quantity: 1, get_quantity: 1, category_ids: [clothing.id] })
      benefit = Discounts::PromotionBenefitService
      orders = [order_of(tee), order_of(boot)]
      picked = orders.map { |order| benefit.send(:get_applicable_items, order, promotion).map(&:product) }

      expect(orders.map { |order| promotion.send(:meets_conditions?, order) }).to eq([true, false])
      expect(orders.map { |order| promotion.send(:applies_buy_x_get_y?, order) }).to eq([true, false])
      expect(picked).to eq([[tee], []])
    end

    it 'taxes an item at the rate of the nearest category that has one' do
      rate = ->(percent, category) { create(:tax_rate, country_code: 'US', tax_rate: percent, category: category) }
      tax = lambda do
        items = [tee, boot].map { |product| build(:order_item, product: product, quantity: 1, unit_price: 100) }
        Tax::TaxCalculatorService.calculate(items, country_code: 'US')[:tax_breakdown].pluck(:tax_amount)
      end

      rate.call(10, nil)
      rate.call(5, clothing)
      expect(tax.call).to eq([5, 10])
      rate.call(3, shirts)
      expect(tax.call).to eq([3, 10])
    end
  end
end
