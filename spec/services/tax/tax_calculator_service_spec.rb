require 'rails_helper'

RSpec.describe Tax::TaxCalculatorService do
  let(:book) { create(:product, price: 100) }
  let(:phone) { create(:product, price: 100) }

  def item(product)
    build(:order_item, product: product, quantity: 1, unit_price: product.price)
  end

  def tax(items, region: nil)
    described_class.calculate(items, country_code: 'US', region: region)
  end

  def rate(percent, **)
    create(:tax_rate, country_code: 'US', tax_rate: percent, **)
  end

  it 'falls back to the country-wide rate for a region without its own' do
    rate(5)
    rate(9, region: 'CA')

    expect(tax([item(book)], region: 'TX')).to include(success: true, tax_amount: 5)
  end

  it "prefers the region's rate" do
    rate(5)
    rate(9, region: 'CA')

    expect(tax([item(book)], region: 'CA')).to include(tax_amount: 9)
  end

  it "never applies a region's rate to an address without a region" do
    rate(9, region: 'CA')

    expect(tax([item(book)])).to include(success: false, reason: :no_rate)
  end

  it "taxes each item at its category's rate, and not at another category's" do
    books = rate(2, category: book.category)

    expect(tax([item(phone), item(book)])).to include(tax_amount: 2, tax_rate: books)

    rate(10)
    expect(tax([item(phone), item(book)])).to include(tax_amount: 12, tax_rate: books)
  end
end
