require 'rails_helper'

RSpec.describe Category do
  let(:clothing) { create(:category, name: 'Clothing') }
  let(:shirts) { create(:category, name: 'Shirts', parent: clothing) }
  let(:tees) { create(:category, name: 'Tees', parent: shirts) }
  let(:shoes) { create(:category, name: 'Shoes') }

  def move(category, parent)
    category.update(parent_id: parent.is_a?(Category) ? parent.id : parent)
    category.errors.full_messages
  end

  describe 'its place in the tree' do
    it 'can change, to the top too' do
      expect(move(tees, shoes)).to be_empty
      expect(move(shirts, nil)).to be_empty
      expect(shirts.ancestors).to be_empty
    end

    it 'must be under a category that exists' do
      expect(move(shoes, 0)).to eq(['Parent must exist'])
    end

    it 'cannot be under itself or one below it' do
      tees

      [clothing, shirts, tees].each do |parent|
        expect(move(clothing, parent)).to eq(['Parent cannot be the category itself or one below it'])
      end
    end

    it 'cannot make the tree deeper than 3 levels, counting what is below the category' do
      too_deep = ['Parent would make the tree deeper than 3 levels']
      boots = create(:category, name: 'Boots', parent: shoes)

      expect(move(create(:category), tees)).to eq(too_deep)
      expect(move(shoes, shirts)).to eq(too_deep)
      expect(move(shoes, clothing)).to be_empty
      expect(boots.reload.ancestors).to eq([clothing, shoes])
      expect(move(clothing, create(:category))).to eq(too_deep)
    end
  end

  it 'knows what is above and below it' do
    expect(tees.ancestors).to eq([clothing, shirts])
    expect(described_class.path_ids(tees.id)).to eq([tees.id, shirts.id, clothing.id])
    expect(described_class.branch(clothing.id)).to contain_exactly(clothing, shirts, tees)
    expect(described_class.branch([shirts.id.to_s, shoes.id])).to contain_exactly(shirts, tees, shoes)
  end

  it 'finds nothing below ids that are not there' do
    [nil, [], 'abc', '9' * 30].each { |ids| expect(described_class.branch(ids)).to be_empty }
  end

  it 'counts the active products in it and below it' do
    create(:product, category: clothing)
    create_list(:product, 2, category: tees)
    create(:product, category: tees, status: 'draft')
    shoes

    counts = { 'Clothing' => 3, 'Shirts' => 2, 'Shoes' => 0, 'Tees' => 2 }
    [described_class.with_products_count, described_class.all].each do |categories|
      expect(categories.to_h { |category| [category.name, category.products_count] }).to eq(counts)
    end
  end

  describe 'at the same moment', :concurrency do
    it 'does not let two moves form a loop' do
      ids = [clothing.id, shoes.id]
      barrier = Concurrent::CyclicBarrier.new(2)

      moved = [ids, ids.reverse].map do |id, parent_id|
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            category = described_class.find(id)
            barrier.wait
            category.update(parent_id: parent_id)
          end
        end
      end.map(&:value)

      expect(moved).to contain_exactly(true, false)
    end
  end
end
