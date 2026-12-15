# frozen_string_literal: true

class BookSelectionsController < ApplicationController
  before_action :authenticate_user!, only: %i[show update]
  limit_requests :search, only: %i[show update]
  limit_requests :collection, only: :update, by: :reader_id
  before_action :load_selection, only: %i[show update]

  def create
    return select_existing_book if params[:book_id].present?

    isbn = params[:isbn].to_s.strip
    unless isbn.match?(/\A\d{1,13}\z/)
      redirect_to root_path, alert: 'Choose a book with an ISBN to save it.'
      return
    end

    remember_book_selection(
      'isbn' => isbn,
      'title' => params[:title].to_s.truncate(200),
      'query' => params[:query].to_s.truncate(200),
      'scope' => params[:scope].presence_in(GoogleBooksController::SEARCH_SCOPES.keys) || 'title'
    )
    destination = user_signed_in? ? book_selection_path : new_user_registration_path
    redirect_to destination, status: :see_other
  end

  def show
    return unless @book&.persisted?

    if detail_selection?
      redirect_to book_path(@book, anchor: 'save-to-shelf')
    elsif current_user.user_books.exists?(book: @book)
      open_saved_book
    end
  end

  def update
    @selected_slug = params[:slug]
    if @book.nil? || @book.missing_metadata?
      session[:book_selection]['slug'] = @selected_slug.presence_in(UserBook::USER_BOOK_STATUSES)
      render :show, status: :unprocessable_content
      return
    end

    membership = current_user.shelve!(@book, slug: @selected_slug)
    @book = membership.book
    return open_saved_book unless membership.previously_new_record?

    session.delete(:book_selection)
    redirect_to user_books_path(username: current_user.username, slug: @selected_slug),
                notice: "#{@book.title} was added to #{UserBook::SLUGS_READABLE.fetch(@selected_slug)}.",
                status: :see_other
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = "We couldn't save that book. Choose a shelf and try again."
    render :show, status: :unprocessable_content
  end

  def destroy
    pending_id = session.dig(:book_selection, 'selection_id')
    return redirect_to root_path, status: :see_other unless pending_id

    if params[:selection_id] != pending_id
      destination = user_signed_in? ? book_selection_path : new_user_session_path
      redirect_to destination, alert: 'Your selection changed. Check the book before cancelling.', status: :see_other
      return
    end

    selection = session.delete(:book_selection)
    if selection['book_id'].present?
      book = Book.find_by(id: selection['book_id'])
      redirect_to book ? book_path(book) : books_path, status: :see_other
      return
    end

    search_path = search_google_books_path(query: selection['query'], scope: selection['scope'])
    redirect_to search_path, status: :see_other
  end

  private

  def open_saved_book
    session.delete(:book_selection)
    redirect_to book_path(@book, anchor: 'save-to-shelf'), status: :see_other
  end

  def select_existing_book
    book = Book.find_by(id: params[:book_id])
    unless book
      redirect_to books_path, alert: 'That book is no longer available. Choose another book.'
      return
    end

    slug = params[:slug].presence_in(UserBook::USER_BOOK_STATUSES)
    remember_book_selection('book_id' => book.id, 'title' => book.title.truncate(200), 'slug' => slug)
    destination = if user_signed_in?
                    book_path(book, anchor: 'save-to-shelf')
                  elsif slug
                    new_user_session_path
                  else
                    new_user_registration_path
                  end
    redirect_to destination, status: :see_other
  end

  def load_selection
    selection = session[:book_selection]
    return redirect_to root_path unless selection

    # A second tab can replace the session selection while this form is open.
    if action_name == 'update' && (detail_selection? || params[:isbn] != selection['isbn'])
      redirect_to book_selection_path, alert: 'Your selection changed. Check the book before saving.', status: :see_other
      return
    end

    @selected_slug = selection['slug']
    @book = if detail_selection?
              Book.find_by(id: selection['book_id'])
            else
              Book.find_by(isbn: selection['isbn']) || selected_google_book(selection['isbn'])
            end
  end

  def detail_selection?
    session.dig(:book_selection, 'book_id').present?
  end

  def selected_google_book(isbn)
    result = GoogleBooksSearch.call("isbn:#{isbn}", count: 1).find { |book| book.isbn.to_s == isbn }
    return unless result

    Book.new(isbn: isbn, title: result.title, author: Array(result.authors).join(', '),
             description: result.description, image_link: result.image_link(zoom: 5, curl: true))
  end
end
