require 'swagger_helper'

# The notification service answers these. Here it is played by the examples of its contract, and its own specs check
# that it answers like them.
RSpec.describe 'Notifications API', type: :request do
  extend ContractSchemas
  include NotificationServiceHelper

  let(:customer) { create(:user) }
  let(:Authorization) { auth_headers(customer)['Authorization'] }
  let(:base) { "#{NotificationServiceHelper::URL}/users/#{customer.id}/notifications" }
  let(:id) { 1 }

  # What the service is asked, and what it answers.
  def self.service(verb, path, answer, status: 200, **with)
    before do
      stub_request(verb, "#{base}#{path}").with(headers: { 'Authorization' => 'Bearer development' }, **with)
                                          .to_return(status: status, body: answer(answer).to_json)
    end
  end

  path '/api/v1/notifications' do
    get 'List my notifications' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :read, in: :query, type: :boolean, required: false
      parameter name: :start_date, in: :query, type: :string, required: false
      parameter name: :end_date, in: :query, type: :string, required: false

      response '200', 'my own, with my name' do
        service :get, '', 'index'

        schema envelope({ notifications: { type: :array, items: ref('Notification') }, pagination: ref('Pagination'),
                          unread_count: { type: :integer } })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'notifications').sole['user'])
            .to eq('id' => customer.id, 'name' => customer.name, 'email' => customer.email)
        end
      end

      response '200', 'the filters are passed on' do
        let(:read) { false }
        let(:start_date) { '2026-12-01' }
        let(:end_date) { '2026-12-02' }

        service :get, '', 'index', query: { read: false, start_date: '2026-12-01', end_date: '2026-12-02' }

        run_test!
      end

      response '422', 'a date that is not a date' do
        let(:start_date) { 'yesterday' }
        let(:end_date) { '2026-12-01' }

        service :get, '', 'invalid', status: 422, query: { start_date: 'yesterday', end_date: '2026-12-01' }

        schema ref('ErrorResponse')
        run_test!
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end

      response '503', 'the notification service is off' do
        before { stub_request(:get, base).to_raise(Errno::ECONNREFUSED) }

        schema ref('ErrorResponse')
        run_test!
      end

      response '503', 'the notification service refuses the store' do
        before { stub_request(:get, base).to_return(status: 401) }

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

      response '200', 'marked' do
        service :post, '/mark_all_read', 'mark_all_read'

        schema envelope({ count: { type: :integer } })
        run_test!
      end
    end
  end

  path '/api/v1/notifications/{id}' do
    parameter name: :id, in: :path, type: :integer

    get 'Get one of my notifications' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'found' do
        service :get, '/1', 'show'

        schema envelope({ notification: ref('Notification') })
        run_test!
      end

      response '404', "another user's notification" do
        service :get, '/1', 'not_found', status: 404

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
        service :patch, '/1', 'show', body: { notification: { title: 'Shipped today' } }

        schema envelope({ notification: ref('Notification') })
        run_test!
      end

      response '422', 'invalid' do
        let(:body) { { notification: { title: '' } } }

        service :patch, '/1', 'invalid', status: 422

        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Delete one of my notifications' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'deleted' do
        service :delete, '/1', 'destroy'

        run_test!
      end
    end
  end

  path '/api/v1/notifications/{id}/mark_read' do
    parameter name: :id, in: :path, type: :integer

    post 'Mark one of my notifications as read' do
      tags 'Notifications'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'marked' do
        service :post, '/1/mark_read', 'show'

        schema envelope({ notification: ref('Notification') })
        run_test!
      end
    end
  end

  # The service trusts the user in the path, so an id must not be able to change it.
  it 'passes only the number of an id on' do
    stub_request(:get, "#{base}/1").to_return(body: answer('show').to_json)

    ['1%3Fx=y', '1%2Fmark_read', '1%23'].each do |id|
      get "/api/v1/notifications/#{id}", headers: auth_headers(customer)
      expect(response).to have_http_status(:ok), id
    end
  end
end
