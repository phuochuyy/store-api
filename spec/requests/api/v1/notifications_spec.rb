require 'swagger_helper'

RSpec.describe 'Notifications API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:other) { create(:user) }
  let(:Authorization) { auth_headers(customer)['Authorization'] }

  def notify(user, title, **attrs)
    Notification.create!(user: user, notification_type: 'order_update', title: title, message: 'Details', **attrs)
  end

  let!(:shipped) { notify(customer, 'Shipped', created_at: 2.days.ago) }
  let!(:delivered) { notify(customer, 'Delivered') }
  let!(:others) { notify(other, 'Not yours') }

  path '/api/v1/notifications' do
    get 'List my notifications' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :read, in: :query, type: :boolean, required: false
      parameter name: :start_date, in: :query, type: :string, required: false
      parameter name: :end_date, in: :query, type: :string, required: false

      list = envelope({ notifications: { type: :array, items: ref('Notification') }, pagination: ref('Pagination'),
                        unread_count: { type: :integer } })

      response '200', 'newest first, my own only' do
        schema(list)
        run_test! do |response|
          data = response.parsed_body['data']
          expect(data['notifications'].pluck('title')).to eq(%w[Delivered Shipped])
          expect(data['unread_count']).to eq(2)
        end
      end

      response '200', 'within a date range' do
        let(:start_date) { Date.current.iso8601 }
        let(:end_date) { Date.current.iso8601 }

        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'notifications').pluck('title')).to eq(['Delivered'])
        end
      end

      response '422', 'a date that is not a date' do
        let(:start_date) { 'yesterday' }
        let(:end_date) { '2026-12-01' }

        schema ref('ErrorResponse')
        run_test!
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/notifications/mark_all_read' do
    post 'Mark all my notifications as read' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'marks mine and leaves other users alone' do
        schema envelope({ count: { type: :integer } })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'count')).to eq(2)
          expect(customer.notifications.unread).to be_empty
          expect(others.reload.read).to be false
        end
      end
    end
  end

  path '/api/v1/notifications/{id}' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { shipped.id }

    get 'Get one of my notifications' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'found' do
        schema envelope({ notification: ref('Notification') })
        run_test!
      end

      response '404', "another user's notification" do
        let(:id) { others.id }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Edit one of my notifications' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { notification: { title: 'Shipped today', read: true } } }

      response '200', 'the read state does not change here' do
        schema envelope({ notification: ref('Notification') })
        run_test! do
          expect(shipped.reload).to have_attributes(title: 'Shipped today', read: false)
        end
      end

      response '422', 'invalid' do
        let(:body) { { notification: { title: '' } } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '404', "another user's notification" do
        let(:id) { others.id }

        schema ref('ErrorResponse')
        run_test! do
          expect(others.reload.title).to eq('Not yours')
        end
      end
    end

    delete 'Delete one of my notifications' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'deleted' do
        run_test! do
          expect(Notification.exists?(shipped.id)).to be false
        end
      end

      response '404', "another user's notification" do
        let(:id) { others.id }

        schema ref('ErrorResponse')
        run_test! do
          expect(Notification.exists?(others.id)).to be true
        end
      end
    end
  end

  path '/api/v1/notifications/{id}/mark_read' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { shipped.id }

    post 'Mark one of my notifications as read' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'marked' do
        schema envelope({ notification: ref('Notification') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'notification')).to include('read' => true)
          expect(shipped.reload.read_at).to be_present
        end
      end

      response '404', "another user's notification" do
        let(:id) { others.id }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end
end
