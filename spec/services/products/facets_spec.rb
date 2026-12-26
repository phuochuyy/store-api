require 'rails_helper'

# Both search engines give the same facets for the same search.
RSpec.describe Products::Facets do
  let(:apple) { create(:brand, name: 'Apple') }
  let(:samsung) { create(:brand, name: 'Samsung') }
  let(:phones) { create(:category, name: 'Phones') }
  let(:foldables) { create(:category, name: 'Foldables', parent: phones) }
  let(:cases) { create(:category, name: 'Cases') }

  before do
    create(:product, name: 'iPhone', brand: apple, category: phones, price: 999.99, stock_quantity: 5)
    create(:product, name: 'Flip', brand: samsung, category: foldables, price: 1000, stock_quantity: 0)
    create(:product, name: 'Galaxy', brand: samsung, category: phones, price: 249.99, stock_quantity: 5)
    create(:product, name: 'Phone case', brand: samsung, category: cases, price: 19.5, stock_quantity: 5)
    create(:product, name: 'Draft', brand: apple, category: cases, price: 5, status: 'draft')
  end

  def search(viewer: nil, **filters)
    Products::ProductService.search_products(filters: filters, viewer: viewer, facets: true)
  end

  def facets(**) = search(**)[:facets]

  def counts(options) = options.to_h { |option| [option[:name], option[:count]] }

  shared_examples 'facets' do
    it 'counts everything found, by brand, category and price' do
      found = facets

      expect(found[:brands]).to eq([{ id: samsung.id, name: 'Samsung', slug: 'samsung', count: 3 },
                                    { id: apple.id, name: 'Apple', slug: 'apple', count: 1 }])
      expect(found[:categories].map(&:values)).to eq([[phones.id, 'Phones', 'phones', 3, nil],
                                                      [cases.id, 'Cases', 'cases', 1, nil],
                                                      [foldables.id, 'Foldables', 'foldables', 1, phones.id]])
      expect(found[:price]).to include(min: 19.5, max: 1000)
      expect(found[:price][:ranges].map(&:values))
        .to eq([[0, 99.99, 1], [100, 249.99, 1], [250, 499.99, 0], [500, 999.99, 1], [1000, nil, 1]])
      expect(found[:in_stock]).to eq(3)
    end

    it 'counts what the other filters leave, but keeps the choices of its own' do
      found = facets(brand_id: [samsung.id.to_s], max_price: '500')

      expect(counts(found[:brands])).to eq('Samsung' => 2) # the iPhone is above 500
      expect(counts(found[:categories])).to eq('Phones' => 1, 'Cases' => 1)
      expect(found[:price]).to include(min: 19.5, max: 1000)
      expect(found[:price][:ranges].pluck(:count)).to eq([1, 1, 0, 0, 1])

      expect(counts(facets(brand_id: [samsung.id.to_s])[:brands])).to eq('Samsung' => 3, 'Apple' => 1)
      expect(counts(facets(category_id: [cases.id.to_s])[:categories]).keys).to match_array(%w[Phones Foldables Cases])
      expect(facets(in_stock: 'true', brand_id: [samsung.id.to_s])[:in_stock]).to eq(2)
    end

    it 'counts what the filter then finds' do
      found = facets(search: 'phone')
      total = ->(**filters) { search(search: 'phone', **filters)[:pagination][:total_count] }

      found[:brands].each { |brand| expect(total.call(brand_id: [brand[:id].to_s])).to eq(brand[:count]) }
      found[:categories].each { |option| expect(total.call(category_id: [option[:id].to_s])).to eq(option[:count]) }
      found[:price][:ranges].each do |range|
        prices = range.slice(:min_price, :max_price).compact.transform_values(&:to_s)
        expect(total.call(**prices)).to eq(range[:count])
      end
      expect(total.call(in_stock: 'true')).to eq(found[:in_stock])
    end

    it 'takes several brands and categories' do
      expect(search(brand_id: [apple.id.to_s, samsung.id.to_s])[:pagination][:total_count]).to eq(4)
      expect(search(category_id: [foldables.id.to_s, cases.id.to_s])[:pagination][:total_count]).to eq(2)
    end

    it 'is empty when nothing is found' do
      found = facets(search: 'nothing-like-this')

      expect(found).to include(brands: [], categories: [], in_stock: 0)
      expect(found[:price]).to include(min: nil, max: nil)
      expect(found[:price][:ranges].pluck(:count)).to eq([0] * 5)
    end
  end

  context 'with SQL' do
    it_behaves_like 'facets'

    it 'counts drafts for admins only' do
      expect(counts(facets(viewer: create(:user, :admin))[:brands])).to include('Apple' => 2)
      expect(counts(facets(viewer: create(:user), status: 'draft')[:brands])).to be_empty
    end

    it 'leaves them out unless they are asked for' do
      expect(Products::ProductService.search_products).not_to have_key(:facets)
    end
  end

  context 'with Elasticsearch', :elasticsearch do
    before do
      skip 'Elasticsearch not configured (set ELASTICSEARCH_URL)' if ENV['ELASTICSEARCH_URL'].blank?
      allow(Search::Backend).to receive(:elasticsearch?).and_return(true)
      Product.reindex
      Product.search_index.refresh
      expect(described_class).not_to receive(:from_sql)
    end

    it_behaves_like 'facets'
  end

  context 'when Elasticsearch is down' do
    before do
      allow(Search::Backend).to receive(:elasticsearch?).and_return(true)
      allow(Product).to receive(:search).and_raise(Faraday::ConnectionFailed, 'connection refused')
    end

    it_behaves_like 'facets'
  end
end
