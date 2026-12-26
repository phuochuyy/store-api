class CategoryValidator
  include ParamsValidator

  attribute :name, :string
  attribute :description, :string
  # Checked by the model.
  attribute :parent_id, :integer
  attribute :slug, :string
  attribute :meta_title, :string
  attribute :meta_description, :string

  validates :name, presence: true, length: { minimum: 2, maximum: 100 }
  validates :description, presence: true, length: { minimum: 10, maximum: 500 }
end
