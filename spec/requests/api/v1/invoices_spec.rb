require 'swagger_helper'

RSpec.describe 'Invoices API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:current_user) { customer }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }
  let(:product) { create(:product, name: 'Áo thun', price: 50) }
  # 2 x 50 - 10 + 5 + 9.99 = 104.99
  let(:order) do
    create(:order, user: customer, customer_name: 'Nguyễn Văn Ước', discount_amount: 10, shipping_cost: 5,
                   tax_amount: 9.99, tax_rate_value: 10,
                   shipping_address_snapshot: { full_name: 'Nguyễn Văn Ước', address_line1: '12 Lê Lợi',
                                                city: 'Huế', country: 'VN' }).tap do |order|
      create(:order_item, order: order, product: product, quantity: 2, unit_price: 50)
      order.reload
    end
  end
  let(:order_id) { order.id }

  def pay(gateway_type = 'stripe')
    method = create(:payment_method, gateway_type: gateway_type, name: 'Card')
    Payments::PaymentProcessingCoreService.process_payment(order: order.reload, payment_method: method).fetch(:payment)
  end

  def refund(payment, amount)
    refund = Payments::RefundService.record(payment: payment, amount: amount, key: SecureRandom.uuid)
    Payments::RefundService.deliver(refund)
    refund
  end

  # The words of a PDF are glyph numbers in the file, so they are taken as they are drawn.
  def drawn_text
    drawn = []
    allow_any_instance_of(Prawn::Document).to receive(:draw_text!).and_wrap_original do |original, text, options|
      drawn << text
      original.call(text, options)
    end
    yield
    drawn.join("\n")
  end

  path '/api/v1/orders/{order_id}/invoice' do
    parameter name: :order_id, in: :path, type: :integer

    get 'Download the invoice of an order' do
      tags 'Orders'
      security [{ bearerAuth: [] }]
      produces 'application/pdf'

      response '200', 'the invoice as PDF' do
        before { pay }

        run_test! do |response|
          expect(response.media_type).to eq('application/pdf')
          expect(response.headers['Content-Disposition']).to include("#{order.reload.invoice.number}.pdf")
          expect(response.body).to start_with('%PDF')
        end
      end

      response '404', 'an order that is not paid' do
        run_test! { |response| expect(response.parsed_body['message']).to eq('This order has no invoice') }
      end

      response '404', "another customer's order" do
        let(:current_user) { create(:user) }

        before { pay }

        run_test! { |response| expect(response.parsed_body['message']).to eq('Order not found') }
      end
    end
  end

  path '/api/v1/orders/{order_id}/credit_notes' do
    parameter name: :order_id, in: :path, type: :integer

    get 'List the credit notes of an order' do
      tags 'Orders'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'one for each refund' do
        before { pay.then { |payment| [50, 54.99].each { |amount| refund(payment, amount) } } }

        schema envelope({ credit_notes: { type: :array, items: ref('CreditNote') } })
        run_test! do |response|
          credit_notes = response.parsed_body.dig('data', 'credit_notes')
          expect(credit_notes.pluck('amount')).to eq(%w[50.0 54.99])
          expect(credit_notes.sum { |credit_note| credit_note['tax_amount'].to_d }).to eq(9.99.to_d)
          expect(credit_notes.pluck('invoice_number').uniq).to eq([order.reload.invoice.number])
        end
      end

      response '200', 'none for an order that is not paid' do
        schema envelope({ credit_notes: { type: :array, items: ref('CreditNote') } })
        run_test! { |response| expect(response.parsed_body.dig('data', 'credit_notes')).to eq([]) }
      end
    end
  end

  path '/api/v1/orders/{order_id}/credit_notes/{id}' do
    parameter name: :order_id, in: :path, type: :integer
    parameter name: :id, in: :path, type: :integer

    get 'Download a credit note' do
      tags 'Orders'
      security [{ bearerAuth: [] }]
      produces 'application/pdf'

      let(:id) { refund(pay, 50).credit_note.id }

      response('200', 'the credit note as PDF') do
        run_test! { |response| expect(response.body).to start_with('%PDF') }
      end

      response '404', 'the credit note of another order' do
        let(:order_id) { create(:order, user: customer).id }

        run_test! { |response| expect(response.parsed_body['message']).to eq('Credit note not found') }
      end
    end
  end

  it 'shows what was sold, even after the order and the product changed' do
    pay
    order.update!(customer_name: 'Somebody Else')
    product.update!(name: 'New name')
    text = drawn_text { Invoices::Pdf.invoice(order.reload.invoice) }

    expect(text).to include(order.invoice.number, 'Áo thun', 'Nguyễn Văn Ước', '12 Lê Lợi', 'Huế', '100.00 USD',
                            '-10.00 USD', '5.00 USD', 'Tax (10%)', '9.99 USD', '104.99 USD', 'Paid by Card.')
    expect(text).not_to match(/Somebody Else|New name/)
    expect(text.scan('Nguyễn Văn Ước').size).to eq(1)
  end

  it 'names the shop as it is set up' do
    stub_const('ENV', ENV.to_h.merge('SHOP_NAME' => 'My Shop', 'SHOP_ADDRESS' => '1 Main St', 'SHOP_TAX_ID' => 'T-1'))
    pay

    expect(drawn_text { Invoices::Pdf.invoice(order.reload.invoice) }).to include('My Shop', '1 Main St', 'Tax ID: T-1')
  end

  it 'voids the credit note of a refund that fails after it went through, and credits the next one in full' do
    payment = pay
    failed = refund(payment, 104.99)
    Payments::RefundService.settle(failed, { status: 'failed', error: 'Account closed' })

    expect(failed.credit_note.reload).to be_void
    expect(drawn_text { Invoices::Pdf.credit_note(failed.credit_note) }).to include('VOID since')
    expect(refund(payment.reload, 104.99).credit_note).to have_attributes(voided_at: nil, tax_amount: 9.99.to_d)
  end

  it 'covers cash: the invoice comes with the money, the credit note when it is given back' do
    payment = pay('cash_on_delivery')
    expect(order.reload.invoice).to be_nil

    Payments::OfflinePaymentService.confirm(payment: payment, confirmed_by: admin)
    Payments::OfflinePaymentService.record_refund(payment: payment, admin: admin)
    expect(order.reload.invoice.credit_notes.sole.amount).to eq(104.99.to_d)
  end

  it 'issues nothing for money that comes after the order was cancelled' do
    late = create(:payment, order: order, amount: order.total_amount, status: 'processing', transaction_id: 'pi_1',
                            payment_method: create(:payment_method, gateway_type: 'stripe'))
    order.update!(status: 'cancelled', cancelled_at: Time.current)
    late.update!(status: 'completed')
    refund(late, order.total_amount)

    expect(late.refunds.sole).to be_succeeded
    expect([Invoice.count, CreditNote.count]).to eq([0, 0])
  end

  it 'keeps an order that has an invoice' do
    pay
    delete "/api/v1/orders/#{order.id}", headers: auth_headers(admin)

    expect(response).to have_http_status(:unprocessable_content)
    expect(order.reload.order_items.count).to eq(1)
    expect(order.payments.count).to eq(1)
  end
end
