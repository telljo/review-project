# frozen_string_literal: true

class GoogleBooksController < ApplicationController
  limit_requests :search, only: :search

  RECENTLY_ADDED_LIMIT = 9
  QUERY_LIMIT = 500
  SEARCH_SCOPES = {
    "title" => "Title",
    "author" => "Author",
    "isbn" => "ISBN"
  }.freeze
  SEARCH_HINTS = {
    'title' => ['Book title', 'Enter a book title.'],
    'author' => ['Author name', "Enter an author's name."],
    'isbn' => ['ISBN', 'Enter an ISBN. Spaces and hyphens are fine.']
  }.freeze

  def index
    @query = ""
    @search_scope = "title"
    @search_results = []
    set_home_page_metrics

    @recently_added_books = Book.order(created_at: :desc).limit(RECENTLY_ADDED_LIMIT)
  end

  def search
    @recently_added_books = Book.order(created_at: :desc).limit(RECENTLY_ADDED_LIMIT)
    @query = search_query_param.to_s.strip
    @search_scope = search_scope_param.presence_in(SEARCH_SCOPES.keys) || "title"
    @search_results = []
    set_home_page_metrics

    return unless @query.present?

    if @query.length > QUERY_LIMIT
      @query_error = "Keep your search to #{QUERY_LIMIT} characters or fewer."
      return
    end
    if @search_scope == 'isbn' && (!@query.match?(/\A[0-9Xx\s-]+\z/) || !@query.match?(/\d/))
      @query_error = 'Enter an ISBN using numbers, spaces, hyphens, and X when needed.'
      return
    end

    load_search_results
  end

  private

  def load_search_results
    normalized = @query.strip.downcase.gsub(/\s+/, " ")

    existing_book = existing_book_match(normalized)
    @search_results << existing_book if existing_book.present?

    remaining = 10 - @search_results.length
    return if remaining <= 0

    google_book_results = GoogleBooksSearch.call(google_books_query, count: remaining, raise_on_error: true)

    google_book_results.each do |gbook|
      book = Book.from_google(gbook)
      next unless book
      next if @search_results.any? { |result| result.isbn == book.isbn }

      @search_results << book
    end
  rescue GoogleBooksSearch::Unavailable => e
    @search_error = e
  end

  def existing_book_match(normalized_query)
    case @search_scope
    when "author"
      Book.where("LOWER(author) LIKE ?", "%#{normalized_query}%").first
    when "isbn"
      normalized_isbn = normalized_isbn_query
      return if normalized_isbn.blank?

      Book.where("CAST(isbn AS text) LIKE ?", "%#{normalized_isbn}%").first
    else
      Book.where("LOWER(title) LIKE ?", "%#{normalized_query}%").first
    end
  end

  def google_books_query
    prefix = case @search_scope
             when "author"
               "inauthor:"
             when "isbn"
               "isbn:"
             else
               "intitle:"
             end

    query_value = @search_scope == "isbn" ? normalized_isbn_query.presence || @query : @query

    "#{prefix}#{query_value}"
  end

  def normalized_isbn_query
    @query.to_s.gsub(/[^0-9Xx]/, "")
  end

  def search_query_param
    params[:query].presence || params.dig(:google_books, :query)
  end

  def search_scope_param
    params[:scope].presence || params.dig(:google_books, :scope)
  end

  def set_home_page_metrics
    @books_count = Book.count
    @reviews_count = Review.count
  end
end
