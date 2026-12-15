# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Books' do
  describe 'GET /books' do
    it 'paginates the library at 18 books' do
      create_books(prefix: 'Library', count: 21)

      get books_path

      expect(response).to have_http_status(:ok)
      expect(parsed_body.css('.books__item').size).to eq(18)
      expect(parsed_body.css('.books__pagination .pagy')).to be_present
      expect(css_texts('.books__pagination_meta')).to include('21 books in the library')
      expect(css_texts('.books__title')).to include('Library 21')
      expect(css_texts('.books__title')).not_to include('Library 1')
    end
  end

  describe 'GET /:username/books' do
    it 'paginates each shelf independently at 16 books' do
      user = create_user(email: 'sectioned@example.com', username: 'sectioned')
      create_user_books(user:, prefix: 'Read', slug: UserBook::READ, count: 17)
      create_user_books(user:, prefix: 'Reading', slug: UserBook::READING, count: 17)
      create_user_books(user:, prefix: 'To Read', slug: UserBook::WANT_TO_READ, count: 17)

      get user_books_path(username: user.username)

      expect(response).to have_http_status(:ok)
      expect(parsed_body.css('.books__item').size).to eq(48)
      expect(parsed_body.css('.books__pagination .pagy').size).to eq(3)
      expect(parsed_body.css('#books-shelf-section-read .books__pagination a[data-turbo-stream="true"]')).to be_present
      expect(
        parsed_body.css('#books-shelf-section-reading .books__pagination a[data-turbo-stream="true"]')
      ).to be_present
      expect(
        parsed_body.css('#books-shelf-section-want_to_read .books__pagination a[data-turbo-stream="true"]')
      ).to be_present
      expect(css_texts('.books__section_count')).to eq(['17 books', '17 books', '17 books'])
      expect(css_texts('.books__section_subtitle')).to include(
        'Finished books saved to this collection.',
        'Books currently in progress.',
        'Books queued up for later.'
      )
      expect(response.body).to include('read_page=2', 'reading_page=2', 'want_to_read_page=2')
      expect(response.body).to include('bookshelf_slug=read', 'bookshelf_slug=reading', 'bookshelf_slug=want_to_read')

      get user_books_path(username: user.username, read_page: 2)

      expect(response).to have_http_status(:ok)
      expect(parsed_body.css('.books__item').size).to eq(33)
      expect(css_texts('#readList .books__title')).to include('Read 1')
      expect(css_texts('#readList .books__title')).not_to include('Read 17')
      expect(css_texts('#currentlyReadingList .books__title')).to include('Reading 17')
      expect(css_texts('#toReadList .books__title')).to include('To Read 17')
    end

    it 'can replace only the requested shelf as turbo stream' do
      user = create_user(email: 'streamed-pages@example.com', username: 'streamed-pages')
      create_user_books(user:, prefix: 'Streamed Read', slug: UserBook::READ, count: 17)
      create_user_books(user:, prefix: 'Streamed Reading', slug: UserBook::READING, count: 17)

      get user_books_path(username: user.username, read_page: 2, bookshelf_slug: UserBook::READ),
          as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('target="books-shelf-section-read"', 'Streamed Read 1')
      expect(response.body).not_to include('Streamed Read 17', 'books-shelf-section-reading', 'Streamed Reading 17')
    end

    it 'paginates a filtered bookshelf at 16 books' do
      user = create_user(email: 'filtered@example.com', username: 'filtered')
      create_user_books(user:, prefix: 'Filtered Read', slug: UserBook::READ, count: 17)
      create_user_books(user:, prefix: 'Filtered Want', slug: UserBook::WANT_TO_READ, count: 2)

      get user_books_path(username: user.username, slug: UserBook::READ, page: 2)

      expect(response).to have_http_status(:ok)
      expect(parsed_body.css('.books__item').size).to eq(1)
      expect(css_texts('.books__section_count')).to include('17 books')
      expect(css_texts('.books__section_subtitle')).to include('Finished books saved to this collection.')
      expect(response.body).to include('Filtered Read 1')
      expect(response.body).not_to include('Filtered Read 17', 'Filtered Want 1')
    end

    it 'shows an empty state for an empty filtered bookshelf' do
      user = create_user(email: 'empty-filtered@example.com', username: 'empty-filtered')

      get user_books_path(username: user.username, slug: UserBook::READ)

      expect(response).to have_http_status(:ok)
      expect(parsed_body.css('.books__grid_layout--empty .empty-state')).to be_present
      expect(css_texts('.empty-state__text')).to include('No books on this shelf yet')
      expect(css_texts('.empty-state__actions a')).to be_empty
    end
  end

  describe 'PATCH /books/:id/move' do
    it 'moves a signed-in user book to a different shelf' do
      user = create_user(email: 'reader@example.com', username: 'reader')
      book = Book.create!(isbn: 9780141182803, title: 'The Trial', author: 'Franz Kafka')
      user_book = UserBook.create!(user:, book:, slug: UserBook::WANT_TO_READ)

      sign_in_as(user)

      patch move_book_path(book), params: { slug: UserBook::READ }

      expect(response).to redirect_to(user_books_path(username: user.username, slug: UserBook::READ))
      expect(user_book.reload.slug).to eq(UserBook::READ)
    end

    it 'responds with turbo stream without reloading the page' do
      user = create_user(email: 'streamer@example.com', username: 'streamer')
      book = Book.create!(isbn: 9780140449198, title: 'Meditations', author: 'Marcus Aurelius')
      user_book = UserBook.create!(user:, book:, slug: UserBook::WANT_TO_READ)

      sign_in_as(user)

      patch move_book_path(book),
            params: { slug: UserBook::READ, view_slug: '' },
            as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(user_book.reload.slug).to eq(UserBook::READ)
      expect(response.body).to include('target="books-sections"')
    end

    it 'requires authentication' do
      user = create_user(email: 'owner@example.com', username: 'owner')
      book = Book.create!(isbn: 9780140449136, title: 'The Odyssey', author: 'Homer')
      UserBook.create!(user:, book:, slug: UserBook::READING)

      patch move_book_path(book), params: { slug: UserBook::READ }

      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'POST /books' do
    it 'adds a searched book without refetching Google Books' do
      user = create_user(email: 'collector@example.com', username: 'collector')
      sign_in_as(user)
      result = GoogleBooks::Item.new('volumeInfo' => {
                                       'title' => 'The Brothers Karamazov', 'authors' => ['Fyodor Dostoevsky'],
                                       'industryIdentifiers' => [{ 'type' => 'ISBN_13', 'identifier' => '9780140449266' }]
                                     })
      expect(GoogleBooksSearch).to receive(:call).once.and_return([result])
      get search_google_books_path(query: 'Karamazov')
      form = parsed_body.css('.search-results__actions form').find { |node| node.text.include?('Want to read') }
      expect(form.at_css('input[name="book[title]"]')).to be_nil
      fields = form.css('input').to_h { |input| [input['name'], input['value']] }
      params = Rack::Utils.parse_nested_query(URI.encode_www_form(fields))
      params['book']['title'] = 'Unverified title'

      expect do
        post form['action'], params:
      end.to change(Book, :count).by(1).and change(UserBook, :count).by(1)

      book = Book.find_by!(isbn: 9780140449266)
      user_book = UserBook.find_by!(user:, book:)
      expect(book.title).to eq('The Brothers Karamazov')
      expect(book.author).to eq('Fyodor Dostoevsky')
      expect(user_book.slug).to eq(UserBook::WANT_TO_READ)
      expect(response).to redirect_to(books_path)
    end

    it 'updates the shelf for a book already in the collection instead of duplicating it' do
      user = create_user(email: 'rereader@example.com', username: 'rereader')
      book = Book.create!(isbn: 9780140449181, title: 'The Iliad', author: 'Homer')
      user_book = UserBook.create!(user:, book:, slug: UserBook::WANT_TO_READ)

      sign_in_as(user)

      expect do
        post books_path, params: {
          book: {
            isbn: book.isbn.to_s,
            title: book.title,
            author: book.author,
            description: book.description,
            image_link: book.image_link,
            slug: UserBook::READ
          }
        }
      end.not_to change(Book, :count)
      expect(UserBook.count).to eq(1)
      expect(user_book.reload.slug).to eq(UserBook::READ)
      expect(response).to redirect_to(books_path)
    end
  end
end
