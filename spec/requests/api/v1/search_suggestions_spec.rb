require 'swagger_helper'

RSpec.describe 'Search suggestions', type: :request do
  extend ContractSchemas

  let(:samsung) { create(:brand, name: 'Samsung') }
  let(:phones) { create(:category, name: 'Phones') }

  before do
    ['Galaxy S24', 'Fold Galaxy', 'Áo thun Đỏ (3rd)', 'Bigalaxy', '100% Cotton_x'].each do |name|
      create(:product, name: name, brand: samsung, category: phones)
    end
  end

  def suggestions(text, headers: {})
    get '/api/v1/products/suggestions', params: { search: text }, headers: headers
    expect(response).to have_http_status(:ok)
    response.parsed_body['data'].transform_values { |options| options.pluck('name') }
  end

  def products(text) = suggestions(text)['products']

  path '/api/v1/products/suggestions' do
    get 'Complete a search' do
      tags 'Products'
      produces 'application/json'
      parameter name: :search, in: :query, type: :string, required: false

      let(:search) { 'gal' }

      response '200', 'public, and the same for everybody' do
        schema envelope({ products: { type: :array, items: ref('ProductRef') },
                          brands: { type: :array, items: ref('SluggedRef') },
                          categories: { type: :array, items: ref('SluggedRef') } })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'products').first).to include('name' => 'Galaxy S24',
                                                                                'slug' => 'galaxy-s24')
          expect(response.headers['Cache-Control']).to eq('max-age=60, public')
        end
      end
    end
  end

  it 'finds words that start with the text, names that start with it first' do
    expect(products('gal')).to eq(['Galaxy S24', 'Fold Galaxy'])
    expect(products('  GALAXY  s')).to eq(['Galaxy S24'])
  end

  it 'suggests brands and categories too' do
    expect(suggestions('sam')).to eq('products' => [], 'brands' => ['Samsung'], 'categories' => [])
    expect(suggestions('pho')['categories']).to eq(['Phones'])
  end

  it 'reads letters with accents, and signs, as they are' do
    expect(products('đỏ')).to eq(['Áo thun Đỏ (3rd)'])
    expect(products('áo thun đỏ (3')).to eq(['Áo thun Đỏ (3rd)'])
    expect(products('(3rd')).to eq(['Áo thun Đỏ (3rd)'])
    expect(products('áo'.unicode_normalize(:nfd))).to eq(['Áo thun Đỏ (3rd)'])
    expect(products('100% cotton_')).to eq(['100% Cotton_x'])
    ['c.tt', 'zz(', 'zz[', 'zz\\', "zz'; --"].each { |text| expect(products(text)).to eq([]), text }
  end

  it 'forgives a typo when nothing starts with the text' do
    expect(products('galxy')).to include('Galaxy S24')
    expect(suggestions('samsng')['brands']).to eq(['Samsung'])
    expect(suggestions('qwerty').values).to all(be_empty)
  end

  it 'suggests nothing for less than two characters, or for what is not text' do
    [nil, '', 'g', ' g ', '%', "\0", '(('].each { |text| expect(suggestions(text).values).to all(be_empty) }
    get '/api/v1/products/suggestions?search[a]=ga&search[b]=x'
    expect(response).to have_http_status(:ok)
    expect(products('nothing ' * 100)).to eq([])
  end

  it 'only suggests what customers can open, even to an admin' do
    create(:product, name: 'Hidden Galaxy', brand: create(:brand, name: 'Hidden brand'),
                     category: create(:category, name: 'Hidden things'), status: 'draft')
    create(:brand, name: 'Hidden and empty')

    expect(suggestions('hidden', headers: auth_headers(create(:user, :admin))).values).to all(be_empty)
  end

  it 'suggests a category whose products are all below it' do
    phones.update!(parent: create(:category, name: 'Electronics'))

    expect(suggestions('elec')['categories']).to eq(['Electronics'])
  end

  it 'suggests a few of each' do
    create_list(:product, 6, brand: samsung, category: phones) # Product 1, Product 2, ...
    4.times { |i| create(:product, name: "Thing #{i}", brand: create(:brand, name: "Prod #{i}"), category: phones) }

    expect(suggestions('prod').transform_values(&:size)).to eq('products' => 5, 'brands' => 3, 'categories' => 0)
  end
end
