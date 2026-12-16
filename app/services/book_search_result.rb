# frozen_string_literal: true

# A short-lived signed snapshot lets the reader save a search result without
# a second Google Books request. An existing catalogue entry always wins.
class BookSearchResult
  def self.token_for(book)
    return if book.persisted? || !book.valid?

    verifier.generate(book.attributes.slice('title', 'author', 'description', 'image_link'),
                      purpose: "edition:#{book.isbn}", expires_in: 30.minutes)
  end

  def self.resolve(isbn, token)
    return unless Book.valid_isbn?(isbn)

    return Book.find_by(isbn:) if token.nil?
    return unless token.is_a?(String)

    metadata = verifier.verified(token, purpose: "edition:#{isbn}")
    return unless metadata

    Book.find_by(isbn:) || Book.new(metadata.merge('isbn' => isbn))
  end

  def self.verifier
    Rails.application.message_verifier(:book_search_result)
  end
  private_class_method :verifier
end
