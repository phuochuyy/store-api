# An invoice is issued when an order is paid, and a credit note for each refund of that payment. Their numbers
# come from the ids. Orders paid before this migration have no invoice.
class CreateInvoices < ActiveRecord::Migration[8.1]
  def change
    create_table :invoices do |t|
      t.references :order, null: false, foreign_key: true, index: { unique: true }
      t.references :payment, null: false, foreign_key: true, index: { unique: true }
      t.decimal :total_amount, precision: 10, scale: 2, null: false
      t.decimal :tax_amount, precision: 10, scale: 2, null: false
      t.string :currency, limit: 3, null: false
      t.jsonb :content, null: false
      t.datetime :created_at, null: false
    end

    create_table :credit_notes do |t|
      t.references :invoice, null: false, foreign_key: true
      t.references :refund, null: false, foreign_key: true, index: { unique: true }
      t.decimal :amount, precision: 10, scale: 2, null: false
      t.decimal :tax_amount, precision: 10, scale: 2, null: false
      t.datetime :voided_at
      t.datetime :created_at, null: false
    end
  end
end
