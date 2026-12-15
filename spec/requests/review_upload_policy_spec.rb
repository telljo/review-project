# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Text-only reviews' do
  let(:reader) { create_user(email: 'text@example.com', username: 'text-reader') }
  let(:book) { Book.create!(isbn: 9780141182803, title: 'The Trial', author: 'Franz Kafka') }

  before { sign_in_as(reader) }

  it 'does not mount Active Storage or give the editor upload URLs' do
    expect(ActiveStorage.draw_routes).to be(false)
    expect(Rails.application.routes.url_helpers).not_to respond_to(:rails_direct_uploads_path)
    get new_review_path(book_id: book.id)
    editor = parsed_body.at_css('trix-editor')
    expect(editor.keys).not_to include('data-direct-upload-url', 'data-blob-url-template')
    expect(parsed_body.at_css("input##{editor['input']}")['name']).to eq('review[content]')
  end

  it 'preserves formatting and links when editing a review' do
    text = '<div><strong>Excellent</strong> <a href="https://example.org/">notes</a></div>'
    post reviews_path, params: { book_id: book.id, review: { rating: 5, content: text } }
    get edit_review_path(reader.reviews.first)
    expect(parsed_body.at_css('input[name="review[content]"]')['value']).to include('<strong>Excellent</strong>', 'https://example.org/')
  end

  it 'rejects media on creation while keeping the written draft' do
    ['<action-text-attachment filename="test.txt"></action-text-attachment>',
     '<figure data-trix-attachment=\'{"filename":"test.txt"}\'></figure>',
     '<img src="https://example.org/cover.jpg">'].each do |media|
      post reviews_path, params: { book_id: book.id, review: { rating: 5, content: "<div>Keep this</div>#{media}" } }
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('cannot include attachments')
      expect(parsed_body.at_css('input[name="review[content]"]')['value']).to eq('<div>Keep this</div>')
    end
    expect(reader.reviews).to be_empty
  end

  it 'leaves the saved review intact after a rejected edit' do
    review = reader.reviews.create!(book:, rating: 4, content: 'Original')
    patch review_path(review), params: { review: { rating: 1, content: '<div>Draft</div><video></video>' } }, as: :turbo_stream
    expect(response).to have_http_status(:unprocessable_content)
    expect(review.reload.content.to_plain_text).to eq('Original')
    expect(review.rating).to eq(4)
  end
end
