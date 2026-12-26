Rails.application.routes.draw do
  get 'up' => 'rails/health#show'

  direct(:track_order) { |number| "#{Rails.configuration.x.store_url}/track/#{ERB::Util.url_encode(number)}" }

  resources :events, only: :create

  scope 'users/:user_id' do
    resources :notifications, only: %i[index show update destroy] do
      post :mark_read, on: :member
      post :mark_all_read, on: :collection
    end
  end
end
