RSpec.describe 'Notifications', type: :request do
  def notify(user_id, title, **attributes)
    Notification.create!(user_id: user_id, notification_type: 'order_shipped', title: title, message: 'Details',
                         **attributes)
  end

  let!(:shipped) { notify(3, 'Shipped', created_at: 2.days.ago, read_at: Time.current, metadata: { order_id: 7 }) }
  let!(:delivered) { notify(3, 'Delivered', notification_type: 'order_delivered') }
  let!(:others) { notify(4, 'Not yours') }

  def call(verb, path = '', **)
    public_send(verb, "/users/3/notifications#{path}", headers: auth, **)
    response.parsed_body
  end

  def titles(**params) = call(:get, params: params).dig('data', 'notifications').pluck('title')

  # The store relies on these answers.
  def like(example)
    satisfy { |body| Shape.differences(body, Contract::ANSWERS.fetch(example)) == [] && body['message'].present? }
  end

  it 'only answers the store' do
    get '/users/3/notifications'
    expect(response).to have_http_status(:unauthorized)

    get '/up'
    expect(response).to have_http_status(:ok)
  end

  it 'lists those of one user, newest first' do
    expect(call(:get)).to like('index').and include('data' => a_hash_including('unread_count' => 2))
    expect(titles).to eq(%w[Delivered Shipped])
  end

  it 'filters and pages the list' do
    shipped.update!(read: true)

    expect(titles(read: false)).to eq(['Delivered'])
    expect(titles(notification_type: 'order_shipped')).to eq(['Shipped'])
    expect(titles(start_date: Date.current.iso8601, end_date: Date.current.iso8601)).to eq(['Delivered'])
    expect(titles(per_page: 1, page: 2)).to eq(['Shipped'])
    expect(call(:get, params: { per_page: 1 }).dig('data', 'pagination'))
      .to eq('current_page' => 1, 'total_pages' => 2, 'total_count' => 2, 'per_page' => 1, 'has_next_page' => true,
             'has_prev_page' => false)
  end

  it 'refuses a date that is not one' do
    call(:get, params: { start_date: 'yesterday', end_date: '2026-12-01' })
    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'shows, edits, reads and deletes one' do
    expect(call(:get, "/#{shipped.id}")).to like('show')

    call(:patch, "/#{shipped.id}", params: { notification: { title: 'Shipped today', read: true } }, as: :json)
    expect(shipped.reload).to have_attributes(title: 'Shipped today', read: false)

    expect(call(:post, "/#{shipped.id}/mark_read").dig('data', 'notification')).to include('read' => true)
    expect(call(:delete, "/#{shipped.id}")).to like('destroy')
    expect(Notification.exists?(shipped.id)).to be(false)
  end

  it 'refuses an edit that makes no sense' do
    [{ title: '' }, { notification_type: 'nonsense' }].each do |change|
      expect(call(:patch, "/#{shipped.id}", params: { notification: change }, as: :json)).to like('invalid')
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it "does not find another user's" do
    [[:get, ''], [:patch, ''], [:delete, ''], [:post, '/mark_read']].each do |verb, action|
      expect(call(verb, "/#{others.id}#{action}")).to like('not_found')
      expect(response).to have_http_status(:not_found)
    end
    expect(others.reload).to have_attributes(title: 'Not yours', read: false)
  end

  it 'marks all of one user as read' do
    expect(call(:post, '/mark_all_read')).to like('mark_all_read').and include('data' => { 'count' => 2 })
    expect([delivered, others].map { |one| one.reload.read }).to eq([true, false])
  end
end
