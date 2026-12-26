# == Schema Information
#
# Table name: categories
#
#  id          :integer          not null, primary key
#  name        :string(255)
#  description :text(65535)
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#

class Category < ApplicationRecord
  include ReindexesProductsOnRename
  include ProductsCount
  include Sluggable

  has_many :products, dependent: :restrict_with_error
  has_many :tax_rates, dependent: :restrict_with_error

  validates :name, presence: true, uniqueness: true, length: { minimum: 2, maximum: 50 }
  validates :description, presence: true, length: { minimum: 10, maximum: 500 }

  scope :with_products, -> { joins(:products).distinct }
end
