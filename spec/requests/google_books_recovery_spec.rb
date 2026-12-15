# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Google Books recovery' do
  it 'restores full-page searches and home from their URLs instead of caching the outgoing loading frame' do
    allow(GoogleBooksSearch).to receive(:call).and_return([])
    [root_path, search_google_books_path(query: 'Dune')].each do |path|
      get path
      expect(parsed_body.at_css('head meta[name="turbo-cache-control"]')['content']).to eq('no-cache')
      expect(parsed_body.at_css('#query')['value']).to eq(parsed_body.at_css('[data-search-response]')['data-query'])
    end
    get books_path
    expect(parsed_body.at_css('meta[name="turbo-cache-control"]')).to be_nil
  end

  it 'explains incomplete results before offering a guest or a signed-in reader a save action' do
    isbn = '9780261103344'
    result = GoogleBooks::Item.new('volumeInfo' => {
                                     'title' => 'The Hobbit',
                                     'industryIdentifiers' => [{ 'type' => 'ISBN_13', 'identifier' => isbn }]
                                   })
    allow(GoogleBooksSearch).to receive(:call).and_return([result])
    get search_google_books_path(query: 'Hobbit')
    expect(response.body).to include('The Hobbit', 'missing a title or author')
    expect(parsed_body.css('.search-result form')).to be_empty

    post book_selection_path, params: { isbn:, title: result.title }
    sign_in_as(create_user(email: 'metadata@example.com', username: 'metadata'))
    follow_redirect!
    expect(response.body).to include('missing a title or author', 'Back to search')
    expect(parsed_body.css('.book-selection__form')).to be_empty
    patch book_selection_path, params: { isbn:, slug: 'reading' }
    expect(response).to have_http_status(:unprocessable_content)
    expect(Book.exists?(isbn:)).to be(false)
    expect(response.body).not_to include('Choose a shelf and try again.')

    get search_google_books_path(query: 'Hobbit')
    expect(parsed_body.css('.search-result form')).to be_empty
  end

  it 'keeps a previously saved shelf when submitting a stale signed-in result' do
    reader = create_user(email: 'old-result@example.com', username: 'old-result')
    book = create_user_books(user: reader, prefix: 'Old result', slug: 'read', count: 1).first
    sign_in_as(reader)
    post books_path, params: {
      book: { isbn: book.isbn, slug: 'want_to_read' }, source: 'search_results',
      search_result_footer_id: ApplicationController.helpers.search_result_actions_dom_id(book.isbn)
    }, as: :turbo_stream
    expect(response.body).to include('In collection', 'on your Read shelf')
    expect(reader.user_books.pluck(:slug)).to eq(['read'])
  end

  it 'shows a retry state for provider failures while preserving the query' do
    allow(GoogleBooksSearch).to receive(:call).and_raise(GoogleBooksSearch::Unavailable)
    get search_google_books_path, params: { query: 'Dune', scope: 'title' }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Google Books is temporarily unavailable.', 'Retry search')
    expect(response.body).not_to include('No matching books found')
    expect(parsed_body.at_css('input[name="query"]')['value']).to eq('Dune')
  end

  it 'keeps local matches visible when the provider is unavailable' do
    Book.create!(isbn: 9780261103344, title: 'The Hobbit', author: 'J.R.R. Tolkien')
    allow(GoogleBooksSearch).to receive(:call).and_raise(GoogleBooksSearch::Unavailable)
    get search_google_books_path, params: { query: 'Hobbit', scope: 'title' },
                                  headers: { 'Turbo-Frame' => 'book-list' }
    expect(css_texts('.search-result__title')).to eq(['The Hobbit'])
    expect(response.body).to include('Books already in Bookshelf are shown below.', 'Retry search')
  end

  it 'returns timeout guidance and keeps the query, scope, and local book available' do
    Book.create!(isbn: 9780261103344, title: 'The Hobbit', author: 'J.R.R. Tolkien')
    allow(GoogleBooksSearch).to receive(:call).and_raise(GoogleBooksSearch::Unavailable.new(reason: :timeout))
    get search_google_books_path, params: { query: 'Tolkien', scope: 'author' }
    expect(response).to have_http_status(:ok)
    expect(parsed_body.at_css('[data-search-response]')['data-query']).to eq('Tolkien')
    expect(parsed_body.at_css('[data-search-response]')['data-scope']).to eq('author')
    expect(css_texts('.search-results__notice-title')).to eq(['Google Books took too long to respond.'])
    expect(css_texts('.search-result__title')).to eq(['The Hobbit'])
    expect(parsed_body.at_css('[data-recovery-retry]')['form']).to eq('google-books-search-form')
  end

  it 'returns a rate-limit deadline for both full-page and Turbo searches' do
    retry_at = Time.current + 30.seconds
    error = GoogleBooksSearch::Unavailable.new(reason: :rate_limited, retry_at: retry_at)
    allow(GoogleBooksSearch).to receive(:call).and_raise(error)
    [{}, { 'Turbo-Frame' => 'book-list' }].each do |headers|
      get search_google_books_path, params: { query: 'Dune', scope: 'title' }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(parsed_body.at_css('[data-search-response]')['data-retry-at']).to eq(retry_at.iso8601(3))
      expect(parsed_body.at_css('[data-recovery-countdown]')['aria-live']).to eq('off')
      expect(response.body).not_to include('No matching books found')
    end
  end

  it 'recovers on retry without losing the original search' do
    allow(GoogleBooksSearch).to receive(:call).and_raise(GoogleBooksSearch::Unavailable)
    get search_google_books_path, params: { query: 'Dune', scope: 'title' }
    allow(GoogleBooksSearch).to receive(:call).and_return([])
    get search_google_books_path, params: { query: 'Dune', scope: 'title' }, headers: { 'Turbo-Frame' => 'book-list' }
    expect(parsed_body.css('.search-results__notice')).to be_empty
    expect(parsed_body.at_css('[data-search-response]')['data-query']).to eq('Dune')
    expect(response.body).to include('No matching books found')
  end
end
