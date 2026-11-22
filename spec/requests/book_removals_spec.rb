# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Removing books from a collection' do
  describe 'DELETE /books/:id' do
    let(:user) { create_user(email: 'remover@example.com', username: 'remover') }

    it 'updates only the affected shelf and collection total after removing its last book' do
      book = create_user_books(user:, prefix: 'Removed', slug: UserBook::READ, count: 1).first
      create_user_books(user:, prefix: 'Still Reading', slug: UserBook::READING, count: 1)
      sign_in_as(user)

      get user_books_path(username: user.username)
      form = parsed_body.at_css(".books__item[data-id='#{book.id}'] form[action='#{book_path(book)}']")
      expect(form.at_css('input[name="source"]')['value']).to eq('bookshelf')

      expect do
        delete book_path(book), params: { source: 'bookshelf' }, as: :turbo_stream
      end.to change(user.user_books, :count).by(-1).and change(Book, :count).by(0)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(parsed_body.css('turbo-stream[action="replace"]').map { |stream| stream['target'] })
        .to include('books-shelf-section-read', 'collection-summary')
      expect(parsed_body.css('.books__item')).to be_empty
      expect(css_texts('.books__section_count')).to eq(['0 books'])
      expect(css_texts('.empty-state__text')).to eq(['Drop a book here'])
      expect(css_texts('#collection-summary .books__stat_value')).to eq(%w[1 0])
      expect(response.body).not_to include('target="books-shelf-section-reading"', 'target="books-sections"')
      expect(response.body).to include('Removed 1 was removed from your collection.')
    end

    it 'keeps the current shelf page, fills the gap, and generates working pagination links' do
      books = create_user_books(user:, prefix: 'Paged', slug: UserBook::READ, count: 34)
      sign_in_as(user)
      get user_books_path(username: user.username, read_page: 2, bookshelf_slug: UserBook::READ), as: :turbo_stream
      form = parsed_body.at_css(".books__item[data-id='#{books[17].id}'] form[action='#{book_path(books[17])}']")
      expect(form.at_css('input[name="read_page"]')['value']).to eq('2')

      delete book_path(books[17]), params: { source: 'bookshelf', read_page: 2, reading_page: 2 }, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(parsed_body.css('.books__item').size).to eq(16)
      expect(css_texts('.books__title')).to include('Paged 2', 'Paged 17')
      expect(css_texts('.books__title')).not_to include('Paged 18', 'Paged 34')
      expect(css_texts('.books__section_count')).to eq(['33 books'])
      next_page = parsed_body.css('.books__pagination a').find { |link| link.text == '3' }['href']
      uri = URI.parse(next_page)
      expect(uri.path).to eq(user_books_path(username: user.username))
      expect(Rack::Utils.parse_nested_query(uri.query)).to include('read_page' => '3', 'bookshelf_slug' => 'read')
      expect(uri.query).not_to include('_method', 'source', 'authenticity_token')

      get next_page, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(css_texts('.books__title')).to eq(['Paged 1'])
    end

    it 'returns to the previous page when the last book on a shelf page is removed' do
      books = create_user_books(user:, prefix: 'Last Page', slug: UserBook::READING, count: 17)
      sign_in_as(user)

      delete book_path(books.first), params: { source: 'bookshelf', reading_page: 2 }, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(parsed_body.css('.books__item').size).to eq(16)
      expect(css_texts('.books__title')).to include('Last Page 17')
      expect(css_texts('.books__section_count')).to eq(['16 books'])
      expect(parsed_body.css('.books__pagination')).to be_empty
    end

    it 'preserves a filtered shelf and recovers its previous page after removal' do
      books = create_user_books(user:, prefix: 'Filtered Removal', slug: UserBook::WANT_TO_READ, count: 33)
      create_user_books(user:, prefix: 'Other Shelf', slug: UserBook::READING, count: 1)
      sign_in_as(user)
      get user_books_path(username: user.username, slug: UserBook::WANT_TO_READ, page: 3)
      form = parsed_body.at_css(".books__item[data-id='#{books.first.id}'] form[action='#{book_path(books.first)}']")
      expect(form.at_css('input[name="view_slug"]')['value']).to eq(UserBook::WANT_TO_READ)
      expect(form.at_css('input[name="page"]')['value']).to eq('3')

      delete book_path(books.first), params: { source: 'bookshelf', view_slug: UserBook::WANT_TO_READ, page: 3 }, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('target="books-shelf-section-want_to_read"')
      expect(parsed_body.css('.books__item').size).to eq(16)
      expect(css_texts('.books__title')).to include('Filtered Removal 17', 'Filtered Removal 2')
      expect(css_texts('.books__title')).not_to include('Other Shelf 1')
      expect(css_texts('#collection-summary .books__stat_value')).to eq(%w[33 0])
      expect(parsed_body.css('input[name="view_slug"]').map { |input| input['value'] }.uniq)
        .to eq([UserBook::WANT_TO_READ])
      previous_page = parsed_body.at_css('.books__pagination a')['href']
      uri = URI.parse(previous_page)
      expect(uri.path).to eq(user_books_path(username: user.username))
      expect(Rack::Utils.parse_nested_query(uri.query)).to include('slug' => UserBook::WANT_TO_READ, 'page' => '1')
    end

    it 'shows the empty state when the last book in a filtered shelf is removed' do
      book = create_user_books(user:, prefix: 'Filtered Empty', slug: UserBook::READ, count: 1).first
      sign_in_as(user)

      delete book_path(book), params: { source: 'bookshelf', view_slug: UserBook::READ }, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(parsed_body.css('.books__grid_layout--empty .empty-state')).to be_present
      expect(parsed_body.css('.books__item')).to be_empty
      expect(css_texts('.books__section_count')).to eq(['0 books'])
      expect(css_texts('#collection-summary .books__stat_value')).to eq(%w[0 0])
    end

    it 'requires authentication' do
      book = create_user_books(user:, prefix: 'Protected', slug: UserBook::READ, count: 1).first

      expect do
        delete book_path(book), params: { source: 'bookshelf' }
      end.not_to change(UserBook, :count)

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'does not remove a book from another reader’s collection' do
      owner = create_user(email: 'other-owner@example.com', username: 'other-owner')
      book = create_user_books(user: owner, prefix: 'Protected', slug: UserBook::READ, count: 1).first
      sign_in_as(user)

      expect do
        delete book_path(book), params: { source: 'bookshelf' }, as: :turbo_stream
      end.not_to change(UserBook, :count)

      expect(response).to have_http_status(:not_found)
    end
  end
end
