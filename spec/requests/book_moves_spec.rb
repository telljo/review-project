# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Moving books on paginated shelves' do
  let(:user) { create_user(email: 'mover@example.com', username: 'mover') }
  let(:path) { user_books_path(username: user.username) }

  before { sign_in_as(user) }

  def move_from_form(book, destination)
    action = move_book_path(book, slug: destination)
    form = parsed_body.at_css("form[action='#{action}']")
    fields = form.css('input[type="hidden"]').to_h { |input| [input['name'], input['value']] }
    patch action, params: fields.except('_method'), as: :turbo_stream
    expect(response).to have_http_status(:ok)
  end

  it 'fills the gap and links to a collection GET rather than the move endpoint' do
    books = create_user_books(user:, slug: 'read', prefix: 'Page', count: 34)
    get path, params: { read_page: 2, bookshelf_slug: 'read' }, as: :turbo_stream
    move_from_form(books[17], 'reading')

    expect(css_texts('#readList .books__title')).to include('Page 17', 'Page 2')
    expect(css_texts('#currentlyReadingList .books__title')).to eq(['Page 18'])
    next_page = parsed_body.css('#books-shelf-section-read .pagy a').find { |link| link.text == '3' }['href']
    uri = URI.parse(next_page)
    expect(uri.path).to eq(path)
    query = Rack::Utils.parse_nested_query(uri.query)
    expect(query).to include('bookshelf_slug' => 'read', 'read_page' => '3')
    expect(query.keys).not_to include('slug', 'view_slug', '_method', 'authenticity_token')
    get next_page, as: :turbo_stream
    expect(css_texts('.books__title')).to eq(['Page 1'])
  end

  it 'returns to the preceding filtered page when its last book moves away' do
    books = create_user_books(user:, slug: 'read', prefix: 'Filtered', count: 33)
    get path, params: { slug: 'read', page: 3 }
    move_from_form(books.first, 'reading')
    expect(css_texts('.books__title')).to include('Filtered 17', 'Filtered 2')
    expect(css_texts('.books__section_count')).to eq(['32 books'])
    expect(parsed_body.css('form input[name="page"]').map { |field| field['value'] }.uniq).to eq(['2'])
    previous = URI.parse(parsed_body.at_css('.pagy a[href]')['href'])
    expect(previous.path).to eq(path)
    expect(Rack::Utils.parse_nested_query(previous.query)).to include('slug' => 'read', 'page' => '1')
  end

  it 'keeps the other shelves on their displayed pages after a drag' do
    books = create_user_books(user:, slug: 'reading', prefix: 'Reading', count: 17)
    create_user_books(user:, slug: 'read', prefix: 'Read', count: 18)
    create_user_books(user:, slug: 'want_to_read', prefix: 'Later', count: 17)
    patch move_book_path(books.first), params: { slug: 'read', reading_page: 2, read_page: 2, want_to_read_page: 2 }, as: :turbo_stream
    expect(parsed_body.at_css('#currentlyReadingList')['data-shelf-page']).to eq('1')
    expect(parsed_body.at_css('#readList')['data-shelf-page']).to eq('2')
    expect(css_texts('#toReadList .books__title')).to eq(['Later 1'])
    expect(parsed_body.css('.pagy a[href]').map { |link| URI.parse(link['href']).path }.uniq).to eq([path])
  end
end
