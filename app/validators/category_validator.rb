class CategoryValidator
  include ParamsValidator

  attribute :name, :string
  attribute :description, :string

  validates :name, presence: true, length: { minimum: 2, maximum: 100 }
  validates :description, presence: true, length: { minimum: 10, maximum: 500 }
end
