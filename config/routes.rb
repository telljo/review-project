# frozen_string_literal: true

Rails.application.routes.draw do
  root to: 'google_books#index'

  devise_scope :user do
    # Redirests signing out users back to sign-in
    get 'users', to: 'devise/sessions#new'
  end

  devise_for :users, controllers: { sessions: 'users/sessions', registrations: 'users/registrations' }
  resource :book_selection, path: 'books/selection', only: %i[create show update destroy]
  resources :reviews
  resources :google_books do
    collection do
      get :search
    end
  end
  resources :books do
    member do
      patch :move
      patch :select
      patch :shelve, to: 'book_shelves#update'
    end
    collection do
      get :search
    end
    resources :reviews, only: %i[index]
  end
  constraints username: %r{[^/]+} do
    get ':username', to: 'users#show', as: 'user', format: false
    get ':username/books', to: 'books#index', as: 'user_books'
    get ':username/reviews', to: 'reviews#index', as: 'user_reviews'
  end
end
