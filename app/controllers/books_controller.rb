# frozen_string_literal: true

# Controller for Books
class BooksController < ApplicationController
  BOOKS_PER_PAGE = 18
  USER_BOOKS_PER_SECTION = 16

  before_action :authenticate_user!, only: %i[create destroy move]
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
        load_bookshelf_state(user: current_user, slug: params[:view_slug])
        @moved_from_slug = previous_slug
        @moved_to_slug = @user_book.slug
      end
      format.html do
        redirect_back fallback_location: current_user_collection_path,
                      notice: message
      end
      format.any { head :ok }
    end
  end

  def select
    id = params[:id]
    if id.present?
      @book = Book.find_by(id:)
    else
      isbn = params[:isbn].strip
      query_string = "isbn:#{isbn}"
      gbook = GoogleBooksSearch.call(query_string, count: 1).first

      @book = Book.new(
        isbn:,
        title: gbook.title,
        author: gbook.authors,
        description: gbook.description
      )
      @book.image_link = gbook.image_link(zoom: 5, curl: true) if gbook.image_link(zoom: 5, curl: true).present?
    end

    respond_to do |format|
      format.turbo_stream { flash.now[:notice] = "#{@book.title} selected" }
    end
  end

  def new
    @book = Book.new
  end

  def create
    attrs = normalized_create_book_params
    slug = attrs.delete(:slug)
    @search_result_footer_id = params[:search_result_footer_id]

    ActiveRecord::Base.transaction do
      @book = Book.find_or_initialize_by(isbn: attrs[:isbn])
      @book.assign_attributes(attrs) if @book.new_record?
      @book.save!

      user_book = current_user.user_books.find_or_initialize_by(book: @book)
      user_book.slug = slug
      user_book.save!
    end

    respond_to do |format|
      format.html { redirect_to books_path, notice: "#{@book.title} was added to your collection." }
      format.turbo_stream { flash.now[:notice] = "#{@book.title} was added to your collection." }
    end
  rescue ActiveRecord::RecordInvalid
    @book ||= Book.new(attrs.except(:isbn, :slug))

    respond_to do |format|
      format.html { render :new, status: :unprocessable_entity }
      format.turbo_stream do
        flash.now[:alert] = "We couldn't add that book to your collection."
        render :create, status: :unprocessable_entity
      end
    end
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
        if params[:source] == 'bookshelf'
          load_bookshelf_state(user: current_user, slug: params[:view_slug],
                               pagination_request: bookshelf_removal_pagination_request)
        end
      end
    end
  end

  private

  def set_user_book
    @book = Book.find(params[:id])
    @user_book = current_user.user_books.find_by_book_id!(params[:id])
  end

  def create_book_params
    params.require(:book).permit(:isbn, :slug, :title, :author, :description, :image_link)
  end

  def normalized_create_book_params
    create_book_params.to_h.transform_values do |value|
      value.is_a?(String) ? value.strip : value
    end.symbolize_keys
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

  def bookshelf_removal_pagination_request
    pagination_params = params.permit(:page, :read_page, :reading_page, :want_to_read_page).to_h
    slug = params[:view_slug].presence
    page_key = slug ? 'page' : "#{@removed_from_slug}_page"
    count = user_books_for(slug || @removed_from_slug, user: current_user).count
    last_page = [(count.to_f / USER_BOOKS_PER_SECTION).ceil, 1].max
    pagination_params[page_key] = pagination_params[page_key].to_i.clamp(1, last_page)
    pagination_params['slug'] = slug if slug

    { base_url: request.base_url, path: user_books_path(username: current_user.username), params: pagination_params }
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
