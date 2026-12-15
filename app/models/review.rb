# frozen_string_literal: true

class Review < ApplicationRecord
  belongs_to :user
  belongs_to :book
  has_rich_text :content

  EMBED_SELECTOR = 'action-text-attachment, [data-trix-attachment], img, picture, video, audio, iframe, object, embed, svg'

  validates_presence_of :content
  validate :content_length, if: -> { content.body.present? }
  validate :no_embedded_media

  MAX_RATING = 5

  validates :rating, numericality: { only_integer: true, in: 0..MAX_RATING }

  scope :ordered, -> { order(id: :desc) }

  broadcasts_to ->(review) { [review.user, 'reviews'] }, inserts_by: :prepend

  # Keep the text of a rejected draft without redisplaying the attachment.
  def editor_content
    content.body&.fragment&.replace(EMBED_SELECTOR) { '' }&.to_html
  end

  private

  def content_length
    errors.add(:content, 'cannot exceed 50,000 characters including formatting.') if content.body.to_html.length > 50_000
  end

  def no_embedded_media
    return if content.body.nil? || content.body.fragment.find_all(EMBED_SELECTOR).empty?

    errors.add(:content, 'cannot include attachments or embedded media')
  end
end
