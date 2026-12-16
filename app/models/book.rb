# frozen_string_literal: true

class Book < ApplicationRecord
  COVER_HOSTS = %w[books.google.com books.googleusercontent.com].freeze
  MAX_FIELD_LENGTH = 500
  MAX_DESCRIPTION_LENGTH = 20_000

  has_many :users, through: :user_books
  has_many :user_books, dependent: :destroy
  has_many :reviews

  validates :title, :author, presence: true, length: { maximum: MAX_FIELD_LENGTH }
  validates :description, length: { maximum: MAX_DESCRIPTION_LENGTH }
  validate :check_isbn
  validate :check_cover_url

  scope :ordered, -> { order(id: :desc) }

  # Google Books exposes ISBN-13 for catalogue entries. Search still accepts
  # ISBN-10, including a final X, and resolves it to the provider's ISBN-13.
  def self.valid_isbn?(value)
    digits = value.to_s
    return false unless digits.match?(/\A97[89][0-9]{10}\z/)

    digits.chars.each_with_index.sum { |digit, index| digit.to_i * (index.even? ? 1 : 3) }.multiple_of?(10)
  end

  def self.from_google(result)
    return unless valid_isbn?(result.isbn)

    title = result.title.to_s.strip
    author = Array(result.authors).join(', ').strip
    return if title.length > MAX_FIELD_LENGTH || author.length > MAX_FIELD_LENGTH

    new(isbn: result.isbn, title:, author:,
        description: result.description.to_s.truncate(MAX_DESCRIPTION_LENGTH).presence,
        image_link: approved_cover(result.image_link(zoom: 5, curl: true)))
  end

  def self.approved_cover(value)
    return unless value.is_a?(String) && value.present? && value.bytesize <= 2048

    uri = URI.parse(value.sub(/\Ahttp:/i, 'https:'))
    return unless uri.is_a?(URI::HTTPS) && COVER_HOSTS.include?(uri.host) && uri.port == 443 && !uri.userinfo

    uri.to_s
  rescue URI::InvalidURIError
    nil
  end

  # Existing rows predate the cover policy.
  def cover_url
    self.class.approved_cover(image_link)
  end

  def missing_metadata?
    title.blank? || author.blank?
  end

  def average_review_score
    reviews.average(:rating)
  end

  private

  def check_isbn
    errors.add(:isbn, 'must be a valid ISBN-13') unless self.class.valid_isbn?(isbn_before_type_cast)
  end

  def check_cover_url
    errors.add(:image_link, 'must be an approved HTTPS cover') if image_link.present? && image_link != cover_url
  end
end
