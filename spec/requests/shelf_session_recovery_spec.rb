# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Shelf session recovery with CSRF protection' do
  let(:book) { Book.create!(isbn: 9780261103344, title: 'The Selected Edition', author: 'A Reader') }
  let(:user) { create_user(email: 'reader@example.com', username: 'reader') }

  around do |example|
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  def submit_login
    post user_session_path, params: { authenticity_token: parsed_body.at_css('meta[name="csrf-token"]')['content'],
                                      user: { email: user.email, password: RequestSpecHelpers::TEST_PASSWORD } }
  end

  before do
    get new_user_session_path
    submit_login
  end

  it 'recovers an expired form through a fresh confirmation before restoring the choice at login' do
    get book_path(book)
    token = parsed_body.at_css('meta[name="csrf-token"]')['content']
    reset!
    patch shelve_book_path(book), params: { slug: UserBook::READING, intent: 'save' },
                                  headers: { 'X-CSRF-Token' => token, 'ACCEPT' => 'text/vnd.turbo-stream.html, text/html' }
    expect(response).to redirect_to(book_path(book, resume_shelf: UserBook::READING, anchor: 'save-to-shelf'))
    expect(request.session[:book_selection]).to be_nil
    follow_redirect!
    expect(response.body).to include('Your session expired', 'Reading')
    confirmation = parsed_body.at_css("#save-to-shelf form[action='#{book_selection_path}']")
    fields = confirmation.css('input').to_h { |input| [input['name'], input['value']] }
    post confirmation['action'], params: fields
    expect(response).to redirect_to(new_user_session_path)
    follow_redirect!
    submit_login
    expect(response).to redirect_to(book_selection_path)
    follow_redirect!
    expect(response).to redirect_to(book_path(book, anchor: 'save-to-shelf'))
    follow_redirect!
    expect(parsed_body.at_css('input[name="slug"][checked]')['value']).to eq(UserBook::READING)
    expect(user.books).to be_empty
  end

  it 'rejects an invalid token while signed in without changing the shelf' do
    patch shelve_book_path(book), params: { slug: UserBook::READING, intent: 'save' }
    expect(response).to have_http_status(:unprocessable_content)
    expect(user.books).to be_empty
  end
end
