# frozen_string_literal: true

# Controller for Books
class BooksController < ApplicationController
  BOOKS_PER_PAGE = 18
  USER_BOOKS_PER_SECTION = 16

  before_action :authenticate_user!, only: %i[create destroy move]
  limit_requests :collection, only: %i[create destroy move], by: :reader_id
  limit_requests :search, only: :select
  before_action :set_user_book, only: %i[move destroy]

  def index
    @user = User.find_by(username: params[:username]) if params[:username].present?
    @slug = params[:slug]
    if @user.present?
      load_bookshelf_state(user: @user, slug: @slug)
    else
      @owner_view = false
      @pagy, @books = pagy(:offset, Book.all.ordered, limit: BOOKS_PER_PAGE)
    end
  end

  def show
    render :show, locals: { book: Book.find(params[:id]) }
  end

  def move
    previous_slug = @user_book.slug
    @user_book.update!(slug: params[:slug])
    message = "#{@book.title} moved to #{UserBook::SLUGS_READABLE.fetch(@user_book.slug)}."

    respond_to do |format|
      format.turbo_stream do
        flash.now[:notice] = message
        reload_bookshelf(previous_slug)
      end
      format.html do
        redirect_back fallback_location: current_user_collection_path,
                      notice: message
      end
      format.any { head :ok }
    end
  end

  def select
    @book = Book.find(params[:id])

    respond_to do |format|
      format.turbo_stream { flash.now[:notice] = "#{@book.title} selected" }
    end
  end

  def new
    @book = Book.new
  end

  def create
    selection = params.require(:book).permit(:isbn, :slug, :result_token)
    slug = selection[:slug]
    @book = BookSearchResult.resolve(selection[:isbn], selection[:result_token])
    return save_failed('Please search again to refresh this book.') unless @book

    @search_result_footer_id = helpers.search_result_actions_dom_id(@book.isbn) if params[:source] == 'search_results'
    membership = current_user.shelve!(@book, slug:, move: params[:source] != 'search_results')
    @book = membership.book
    message = if membership.previously_new_record?
                "#{@book.title} was added to your collection."
              else
                "#{@book.title} is on your #{UserBook::SLUGS_READABLE.fetch(membership.slug)} shelf."
              end

    respond_to do |format|
      format.html { redirect_to books_path, notice: message }
      format.turbo_stream { flash.now[:notice] = message }
    end
  rescue ActiveRecord::RecordInvalid
    save_failed("We couldn't save this book. Choose a shelf and try again.")
  end

  def edit; end

  def destroy
    @book = @user_book.book
    @removed_from_slug = @user_book.slug
    @user_book.destroy!

    respond_to do |format|
      format.html { redirect_to books_path, notice: "#{@book.title} was removed from your collection." }
      format.turbo_stream do
        flash.now[:notice] = "#{@book.title} was removed from your collection."
        reload_bookshelf(@removed_from_slug) if params[:source] == 'bookshelf'
      end
    end
  end

  private

  def set_user_book
    @book = Book.find(params[:id])
    @user_book = current_user.user_books.find_by_book_id!(params[:id])
  end

  def save_failed(message)
    flash.now[:alert] = message
    respond_to do |format|
      format.html { render :new, status: :unprocessable_content }
      format.turbo_stream do
        render turbo_stream: turbo_stream.prepend('flash', partial: 'layouts/flash'), status: :unprocessable_content
      end
    end
  end

  def load_bookshelf_state(user:, slug: nil, pagination_request: request)
    @user = user
    @slug = slug.presence
    @owner_view = @user.present? && user_signed_in? && @user == current_user

    if @slug.present?
      @pagy, @books = pagy(:offset, user_books_for(@slug), limit: USER_BOOKS_PER_SECTION, request: pagination_request)
    else
      load_paginated_bookshelf_sections(@user, pagination_request:)
    end
  end

  # Pagy must build links to the collection GET, never the PATCH or DELETE.
  def reload_bookshelf(previous_slug)
    pagination_params = params.permit(:page, :read_page, :reading_page, :want_to_read_page).to_h
    slug = params[:view_slug].presence
    page_key = slug ? 'page' : "#{previous_slug}_page"
    count = user_books_for(slug || previous_slug, user: current_user).count
    last_page = [(count.to_f / USER_BOOKS_PER_SECTION).ceil, 1].max
    pagination_params[page_key] = pagination_params[page_key].to_i.clamp(1, last_page)
    pagination_params['slug'] = slug if slug

    pagination_request = { base_url: request.base_url, path: user_books_path(username: current_user.username), params: pagination_params }
    load_bookshelf_state(user: current_user, slug:, pagination_request:)
  end

  def load_paginated_bookshelf_sections(user, pagination_request: request)
    pagination_options = { limit: USER_BOOKS_PER_SECTION, request: pagination_request }
    @read_pagy, @read_books = pagy(:offset, user_books_for(UserBook::READ, user:), page_key: 'read_page', **pagination_options)
    @books_in_progress_pagy, @books_in_progress = pagy(:offset, user_books_for(UserBook::READING, user:), page_key: 'reading_page', **pagination_options)
    @to_read_pagy, @to_read_books = pagy(:offset, user_books_for(UserBook::WANT_TO_READ, user:), page_key: 'want_to_read_page', **pagination_options)
  end

  def user_books_for(slug, user: @user)
    user.books.where(user_books: { slug: }).ordered.distinct
  end

  def current_user_collection_path
    return books_path unless current_user&.username.present?

    user_books_path(username: current_user.username, slug: @user_book.slug)
  end
end
