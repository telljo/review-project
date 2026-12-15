# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Request limits' do
  include ActiveSupport::Testing::TimeHelpers

  let(:reader) { create_user(email: 'reader@example.com', username: 'reader') }
  let(:book) { Book.create!(isbn: 9780141182803, title: 'The Trial', author: 'Franz Kafka') }

  it 'limits sign-in attempts by address and allows a retry after the window' do
    10.times { post user_session_path, params: { user: { email: reader.email, password: 'invalid' } } }
    sign_in_as(reader)
    expect(response).to have_http_status(:too_many_requests)
    expect(response.headers['Retry-After']).to eq('60')
    expect(response.body).to include('Too many requests')
    travel 61.seconds
    sign_in_as(reader)
    expect(response).to redirect_to(root_path)
  end

  it 'limits registration separately from login and other clients' do
    5.times { post user_registration_path, params: { user: { username: 'Test' } } }
    params = { user: { username: 'new-reader', email: 'new@example.com', password: RequestSpecHelpers::TEST_PASSWORD, password_confirmation: RequestSpecHelpers::TEST_PASSWORD } }
    expect { post user_registration_path, params: }.not_to change(User, :count)
    expect(response).to have_http_status(:too_many_requests)
    expect(response.headers['Retry-After']).to eq('3600')
    post user_registration_path, params:, headers: { 'REMOTE_ADDR' => '192.0.2.10' }
    expect(response).to redirect_to(root_path)
  end

  it 'stops excess searches before contacting the provider' do
    allow(GoogleBooksSearch).to receive(:call).and_return([])
    30.times { get search_google_books_path, params: { query: 'Example' }, headers: { 'Turbo-Frame' => 'book-list' } }
    get search_google_books_path, params: { query: 'Next' }, headers: { 'Turbo-Frame' => 'book-list' }
    expect(response).to have_http_status(:too_many_requests)
    expect(GoogleBooksSearch).to have_received(:call).exactly(30).times
    get root_path
    expect(response).to have_http_status(:ok)
  end

  it 'shares the collection counter across controllers for each reader' do
    sign_in_as(reader)
    membership = reader.user_books.create!(book:, slug: 'read')
    RequestLimits::STORE.increment("rate-limit:collection:#{reader.id}", 59, expires_in: 60)
    patch shelve_book_path(book), params: { intent: 'move', slug: 'reading' }
    expect(response).to have_http_status(:see_other)
    delete book_path(book), as: :turbo_stream
    expect(response).to have_http_status(:too_many_requests)
    expect(response.body).to include('Too many requests', 'target="flash"')
    expect(membership.reload.slug).to eq('reading')
  end

  it 'limits review writes without blocking other readers on the same address' do
    sign_in_as(reader)
    RequestLimits::STORE.increment("rate-limit:reviews:#{reader.id}", 20, expires_in: 60)
    params = { book_id: book.id, review: { rating: 5, content: 'New review' } }
    expect { post reviews_path, params: }.not_to change(Review, :count)
    expect(response).to have_http_status(:too_many_requests)
    delete destroy_user_session_path
    sign_in_as(create_user(email: 'other@example.com', username: 'other'))
    expect { post reviews_path, params: }.to change(Review, :count).by(1)
  end
end
