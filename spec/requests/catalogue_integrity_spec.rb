# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Catalogue integrity' do
  include ActiveSupport::Testing::TimeHelpers

  let(:reader) { create_user(email: 'collector@example.com', username: 'collector') }
  let(:book) { Book.new(isbn: 9780261103344, title: 'The Hobbit', author: 'J.R.R. Tolkien') }
  let(:token) { BookSearchResult.token_for(book) }
  let(:selection) { { isbn: book.isbn, result_token: token, slug: 'reading' } }

  before { sign_in_as(reader) }

  it 'requires signed provider metadata to create an edition from a search result' do
    post books_path, params: { book: { isbn: book.isbn, title: 'Unverified', author: 'Unverified', slug: 'read' } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include('Please search again')
    expect(Book.count).to eq(0)
    expect(reader.books).to be_empty
  end

  it 'rejects a changed signature, mismatched edition or expired selection without changing the catalogue' do
    [selection.merge(result_token: "#{token}broken"), selection.merge(isbn: 9780141182803)].each do |invalid|
      post books_path, params: { book: invalid }, as: :turbo_stream
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('Please search again')
    end
    travel 31.minutes
    sign_in_as(reader)
    post books_path, params: { book: selection }, as: :turbo_stream
    expect(response).to have_http_status(:unprocessable_content)
    expect(Book.count).to eq(0)
    expect(reader.books).to be_empty
  end

  it 'leaves an existing catalogue entry intact and derives the Turbo target from the saved ISBN' do
    book.save!
    post books_path, params: { book: { isbn: book.isbn, title: 'Other', author: 'Other', slug: 'reading' },
                               source: 'search_results', search_result_footer_id: 'other-target' }, as: :turbo_stream
    expect(response.body).to include('target="search-result-actions-9780261103344"')
    expect(response.body).not_to include('other-target')
    expect(reader.books.first.title).to eq('The Hobbit')
  end

  it 'rejects an invalid ISBN before type coercion on direct records and guest selections' do
    %w[1 9780261103345 9780261103344extra 1234567890128].each do |invalid|
      book.isbn = invalid
      expect(book).not_to be_valid
      expect(book.errors[:isbn]).to be_present
      post book_selection_path, params: { isbn: invalid }
      expect(response).to redirect_to(root_path)
    end
  end

  it 'uses approved HTTPS covers and omits unapproved covers on legacy records' do
    expect(Book.approved_cover('http://books.google.com/books?id=test')).to eq('https://books.google.com/books?id=test')
    book.image_link = 'https://example.org/cover.jpg'
    expect(book).not_to be_valid
    book.image_link = nil
    book.save!
    book.update_column(:image_link, 'https://example.org/old.jpg')
    get book_path(book)
    expect(response.body).not_to include('example.org/old.jpg')
    expect(parsed_body.at_css('.book__cover-image')['src']).to include('no_cover')
  end

  it 'limits catalogue fields and the size of formatted reviews' do
    book.assign_attributes(title: 'a' * 501, author: 'b' * 501, description: 'c' * 20_001)
    expect(book).not_to be_valid
    expect(book.errors.attribute_names).to include(:title, :author, :description)
    review = Review.new(book:, user: reader, content: 'x' * 50_001, rating: 3)
    expect(review).not_to be_valid
    expect(review.errors[:content]).to include(a_string_including('50,000'))
  end
end
