require 'rails_helper'

RSpec.describe Sluggable do
  def slug_of(name, **) = create(:product, name: name, **).slug

  describe 'the slug a new record gets' do
    it 'comes from the name' do
      expect(slug_of('iPhone SE (3rd Gen)')).to eq('iphone-se-3rd-gen')
      expect(create(:brand, name: 'Black_Shark  & Co.').slug).to eq('black-shark-co')
      expect(create(:category, name: 'Foldable').slug).to eq('foldable')
    end

    it 'keeps the letters under the accents' do
      expect(slug_of('Áo thun Đỏ cỡ lớn')).to eq('ao-thun-do-co-lon')
      expect(slug_of('Crème Brûlée Ø 9')).to eq('creme-brulee-o-9')
    end

    it 'names the model when the name has no Latin letter, so that it never looks like an id' do
      expect(slug_of('2024')).to eq('product-2024')
      expect(slug_of('日本')).to eq('product')
      expect(create(:brand, name: '日本').slug).to eq('brand')
    end

    it 'numbers equal names, whatever numbers are taken' do
      expect(Array.new(3) { slug_of('Phone Case') }).to eq(%w[phone-case phone-case-2 phone-case-3])
      expect(slug_of('Phone Case 4')).to eq('phone-case-4')
      expect(slug_of('Phone Case')).to eq('phone-case-5')
    end

    it 'cuts a slug that would be too long' do
      expect(slug_of("#{'ß' * 98} x")).to eq('s' * 100)
    end

    it 'stays out of the way of the routes under /products' do
      expect(slug_of('Search')).to eq('search-2')

      segments = Rails.application.routes.routes.filter_map do |route|
        route.path.spec.to_s[%r{\A/api/v1/products/(\w+)}, 1]
      end
      expect(Product.reserved_slugs).to match_array(segments.uniq)
    end
  end

  describe 'changing it' do
    let(:product) { create(:product, name: 'Pixel 9') }

    it 'survives a new name, so that links keep working' do
      product.update!(name: 'Google Pixel 9')

      expect(product.slug).to eq('pixel-9')
    end

    it 'is made again from the name when cleared' do
      product.update!(name: 'Google Pixel 9', slug: '')

      expect(product.slug).to eq('google-pixel-9')
    end

    it 'keeps its own slug when it is cleared and the name is the same' do
      product.update!(slug: nil)

      expect(product.slug).to eq('pixel-9')
    end

    it 'accepts lowercase words joined by hyphens, with a letter' do
      expect(product.update(slug: '9-pro')).to be true

      ['Pixel', 'pixel 9', 'pixel--9', '-pixel', 'pixel_9', '123', '1-2', "pixel\n", 'điện', 'a' * 121].each do |slug|
        expect(product.update(slug: slug)).to be(false), "accepted #{slug.inspect}"
      end
    end

    it 'refuses a slug in use or reserved' do
      create(:product, name: 'Pixel 10')

      expect(product.update(slug: 'pixel-10')).to be false
      expect(product.update(slug: 'search')).to be false
      expect(product.errors.full_messages).to eq(['Slug is reserved'])
    end
  end

  describe '.lookup' do
    let!(:product) { create(:product, name: 'Pixel 9') }

    it 'finds by id or by slug, within the scope it is called on' do
      expect(Product.lookup(product.id.to_s)).to eq(product)
      expect(Product.lookup('pixel-9')).to eq(product)
      expect(Product.draft.lookup('pixel-9')).to be_nil
    end

    it 'does not take a slug that starts with a number for an id' do
      expect(Product.lookup("#{product.id}-pro")).to be_nil
    end

    it 'finds nothing for keys that are neither' do
      [nil, '', '0', '9' * 30, "pixel-9\0", 'PIXEL 9', '%'].each { |key| expect(Product.lookup(key)).to be_nil }
    end
  end

  describe 'at the same moment', :concurrency do
    it 'gives products created with the same name different slugs' do
      brand = create(:brand)
      category = create(:category)
      barrier = Concurrent::CyclicBarrier.new(4)

      slugs = Array.new(4) do
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            product = build(:product, name: 'Twin', brand: brand, category: category)
            barrier.wait
            product.save!
            product.slug
          end
        end
      end.map(&:value)

      expect(slugs).to match_array(%w[twin twin-2 twin-3 twin-4])
    end
  end
end
