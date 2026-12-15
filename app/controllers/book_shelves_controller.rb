# frozen_string_literal: true

class BookShelvesController < ApplicationController
  rescue_from ActionController::InvalidAuthenticityToken, with: :recover_expired_form

  before_action :set_book
  before_action :remember_selection, unless: :user_signed_in?
  before_action :authenticate_user!
  limit_requests :collection, only: :update, by: :reader_id

  def update
    @selected_slug = params[:slug]
    unless UserBook::USER_BOOK_STATUSES.include?(@selected_slug)
      @shelf_error = 'Choose a shelf, then try again.'
      render 'books/show', locals: { book: @book }, status: :unprocessable_content
      return
    end

    current_user.shelve!(@book, slug: @selected_slug, move: params[:intent] == 'move')
    session.delete(:book_selection) if session.dig(:book_selection, 'book_id') == @book.id
    redirect_to book_path(@book, anchor: 'save-to-shelf'), status: :see_other
  rescue ActiveRecord::RecordInvalid
    @shelf_error = "We couldn't save this book. Your shelf choice is still selected. Try again."
    render 'books/show', locals: { book: @book }, status: :unprocessable_content
  end

  private

  # The session may have expired since this form was rendered. Keep the
  # choice in the URL until the reader confirms it with a fresh form token.
  def recover_expired_form
    slug = params[:slug].presence_in(UserBook::USER_BOOK_STATUSES)
    raise if user_signed_in? || slug.blank?

    redirect_to book_path(params[:id], resume_shelf: slug, anchor: 'save-to-shelf'), status: :see_other
  end

  def set_book
    @book = Book.find(params[:id])
  end

  def remember_selection
    remember_book_selection(
      'book_id' => @book.id,
      'title' => @book.title.truncate(200),
      'slug' => params[:slug].presence_in(UserBook::USER_BOOK_STATUSES)
    )
  end
end
