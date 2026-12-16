# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Account security and privacy' do
  include ActiveSupport::Testing::TimeHelpers

  let(:reader) { create_user(email: 'member@example.com', username: 'member') }
  let(:credentials) { { email: reader.email, password: RequestSpecHelpers::TEST_PASSWORD } }
  let(:book) { Book.create!(isbn: 9780261103344, title: 'The Hobbit', author: 'J.R.R. Tolkien') }

  it 'discloses public reading activity before registration' do
    get new_user_registration_path
    expect(response.body).to include('Anyone can see your username, shelves, reading status and reviews')
    expect(parsed_body.at_css('#user_password')['minlength']).to eq('15')
  end

  it 'rejects short, common and oversized passwords without saving the account' do
    { 'a short phrase' => 'too short', '123456789012345' => 'too common', '🌳' * 19 => '72 bytes' }.each do |password, reason|
      post user_registration_path, params: { user: { email: 'new@example.com', username: 'new', password:, password_confirmation: password } }
      expect(User.exists?(email: 'new@example.com')).to be(false)
      expect(response.body).to include('Password', reason)
    end
  end

  it 'allows an existing short password to authenticate and requires stronger replacements' do
    reader.update_column(:encrypted_password, Devise::Encryptor.digest(User, 'legacy'))
    post user_session_path, params: { user: { email: reader.email, password: 'legacy' } }
    get edit_user_registration_path
    expect(response).to have_http_status(:ok)
    patch user_registration_path, params: { user: { current_password: 'legacy', password: 'new', password_confirmation: 'new' } }
    expect(reader.reload.valid_password?('legacy')).to be(true)
  end

  it 'revokes other sessions and remembered logins when the password changes' do
    other = ActionDispatch::Integration::Session.new(Rails.application)
    other.post user_session_path, params: { user: credentials.merge(remember_me: '1') }
    other.get edit_user_registration_path
    expect(other.response).to have_http_status(:ok)
    sign_in_as(reader)
    replacement = 'Six lanterns under the oak'
    patch user_registration_path, params: { user: { current_password: credentials[:password], password: replacement, password_confirmation: replacement } }
    expect(reader.reload.valid_password?(replacement)).to be(true)
    get edit_user_registration_path
    expect(response).to have_http_status(:ok)
    other.get edit_user_registration_path
    expect(other.response).to be_redirect
    expect(URI(other.response.location).path).to eq(new_user_session_path)
  end

  it 'times out after inactivity and does not apply the pending shelf write' do
    sign_in_as(reader)
    get book_path(book)
    travel 31.minutes
    patch shelve_book_path(book), params: { slug: 'reading', intent: 'save' }
    expect(reader.books).to be_empty
    expect(response).to redirect_to(book_path(book, resume_shelf: 'reading', anchor: 'save-to-shelf'))
    follow_redirect!
    expect(response.body).to include('Log in to continue')
  end

  it 'keeps explicitly remembered sessions for a bounded period' do
    post user_session_path, params: { user: credentials.merge(remember_me: '1') }
    travel 1.day
    get edit_user_registration_path
    expect(response).to have_http_status(:ok)
    travel 14.days
    get edit_user_registration_path
    expect(response).to be_redirect
    follow_redirect!
    expect(response).to redirect_to(new_user_session_path)
  end

  it 'redacts search terms, review drafts and signed results from Rails request logs' do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    fields = { query: 'reading list', review: { content: 'draft' }, book: { title: 'title', result_token: 'signed data' } }
    expect(filter.filter(fields)).to eq(query: '[FILTERED]', review: { content: '[FILTERED]' },
                                        book: { title: '[FILTERED]', result_token: '[FILTERED]' })
  end
end
